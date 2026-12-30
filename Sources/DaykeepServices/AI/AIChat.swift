import DaykeepDomain
import Foundation
import Observation

/// The conversation in the AI panel. It is kept until the app quits, and never saved.
/// Nothing is sent until you send it, and nothing changes until you agree.
@MainActor @Observable public final class AIChat {
    public enum Kind: Sendable { case ask, brainDump, planDay, standup, reword }
    /// One suggestion, with a tick you can take away.
    public struct Row: Identifiable, Sendable {
        public let id = UUID()
        public let words: String
        public var kind: AIStep.Kind, keep = true
        public var deletes: Bool { if case .delete = kind { true } else { false } }
        /// A new task, whose name can still be changed.
        public var adding: ParsedInput? {
            get { if case .add(let p) = kind { p } else { nil } }
            set { if let newValue { kind = .add(newValue) } }
        }
    }
    public struct Message: Identifiable, Sendable {
        public enum Sender: Sendable { case you, ai, problem }
        public let id = UUID()
        public let from: Sender
        public let text: String
        public var rows: [Row] = []
        /// Text to use somewhere else, such as a standup or a message. It gets a box and buttons.
        public var copies = false
        /// What AI says before that text.
        public var intro: String?
        /// Only a remark, such as "This is already short." What came before is still what "shorter" is about.
        var isAside = false
        /// Said under an answer that suggests nothing, so its words can't be taken for something that was done.
        public var note: String?
        /// What AI could see for this message of yours, shown above it.
        public var tags: [AITag] = []
        /// AI has to see this to answer. You decide.
        public var needs: AITag?
        /// A standup in words, so "shorter" is about it.
        public internal(set) var isStandup = false
        /// What came of the suggestions, once you agreed.
        public var outcome: String?
    }

    public private(set) var messages: [Message] = []
    public private(set) var waiting = false
    /// What it is doing, in a few words. Only what is true.
    public private(set) var doing = ""
    public var draft = ""
    /// What is typed next is a brain dump.
    public var dumping = false
    /// What AI may see. Today at first; you add and remove.
    public private(set) var tags: [AITag] = [.today]
    /// Found by name and taken away again, for what is typed now.
    private var refused: Set<AITag> = []
    @ObservationIgnored private var last: (text: String, kind: Kind, tags: [AITag])?
    @ObservationIgnored private(set) var task: Task<Void, Never>?
    public init() {}

    public func startOver() { task?.cancel(); task = nil; waiting = false; messages = []; dumping = false; last = nil; tags = [.today]; refused = [] }

    // MARK: What AI can see

    /// The last text it wrote to use somewhere, if nothing else was said since.
    private var latest: Message? { messages.last { $0.from == .ai && !$0.isAside }.flatMap { $0.copies ? $0 : nil } }

    /// What this message would really send. The field shows the same.
    private func resolved(_ text: String, _ kind: Kind, _ allowed: [AITag]) -> (Kind, [AITag]) {
        guard kind == .ask else { return (kind, kind == .brainDump ? [] : allowed) }
        if StandupBrief.isPasted(text) { return (.ask, []) }
        if let latest, DaykeepStore.isFollowUp(text) { if !latest.isStandup { return (.reword, []) }; if allowed.contains(.standup) { return (.standup, [.standup]) } }
        if allowed.contains(.standup), DaykeepStore.wantsStandupWords(text) { return (.standup, [.standup]) }
        return (.ask, allowed)
    }
    /// The tags in the field: exactly what goes with what is typed now.
    public func showing(_ store: DaykeepStore) -> [AITag] {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? (dumping ? [] : tags) : resolved(text, dumping ? .brainDump : .ask, tags + named(store)).1
    }

    /// Cards and tasks you name while typing. They show in the field, so you can take them away before sending.
    public func named(_ store: DaykeepStore) -> [AITag] { dumping ? [] : found(draft, store).filter { !refused.contains($0) } }
    private func found(_ text: String, _ store: DaykeepStore) -> [AITag] {
        var out = StandupBrief.isPasted(text) ? [] : store.tagsNamed(in: text, beyond: tags)
        // "Move it to Friday": what the message before was about.
        if text.count <= 120, text.range(of: #"(?i)\b(it|that|them|those|this one|both|yes|yep|yeah|do it|instead|same|haan|usko|isko)\b"#, options: .regularExpression) != nil, let before = messages.last(where: { $0.from == .you }) {
            for t in before.tags where !tags.contains(t) && !out.contains(t) && t != .standup { out.append(t) }
        }
        if DaykeepStore.isFollowUp(text), latest?.isStandup == true, !tags.contains(.standup), !out.contains(.standup) { out.append(.standup) }
        return out
    }
    public func add(_ tag: AITag) {
        guard !tags.contains(tag) else { return }
        // All open tasks has the others in it, except the standup.
        tags = tag == .everything ? tags.filter { $0 == .standup } + [tag] : tags.filter { $0 != .everything || tag == .standup } + [tag]
    }
    public func remove(_ tag: AITag) { if tags.contains(tag) { tags.removeAll { $0 == tag } } else { refused.insert(tag) } }
    /// You let AI see what it asked for, and it answers again.
    public func allow(_ message: UUID, _ store: DaykeepStore) {
        guard !waiting, let i = messages.firstIndex(where: { $0.id == message }), i == messages.count - 1, let need = messages[i].needs, let last, i > 0, messages[i - 1].from == .you else { return }
        add(need); messages.removeLast()
        let seen = last.tags.filter { need != .everything || $0 == .standup } + [need]
        messages[i - 1].tags = seen; begin(last.text, last.kind, seen, Self.told(messages.dropLast()), store)
    }

    /// Sends what is in the field.
    public func send(_ store: DaykeepStore) {
        let text = draft.replacingOccurrences(of: "\u{2028}", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !waiting else { return }
        let extra = named(store)
        draft = ""; refused = []; send(text, dumping ? .brainDump : .ask, tags + extra, store)
    }
    /// From the command palette. If you name something AI can't see yet, it waits in the field, so you can decide.
    public func typed(_ text: String, in store: DaykeepStore) {
        draft = text; refused = []
        if named(store).isEmpty { send(store) }
    }

    /// One of the starters, or a question with the tags as they are.
    public func ask(_ text: String, _ kind: Kind = .ask, in store: DaykeepStore) {
        send(text, kind, kind == .planDay ? [.today] : kind == .standup ? [.standup] : tags, store)
    }

    /// "Shorter" and "More casual" under a text.
    public func follow(_ text: String, _ store: DaykeepStore) { send(text, .ask, tags + (latest?.isStandup == true && !tags.contains(.standup) ? [.standup] : []), store) }

    private func send(_ text: String, _ kind: Kind, _ allowed: [AITag], _ store: DaykeepStore) {
        guard !waiting else { return }
        let (kind, seen) = resolved(text, kind, allowed)
        let earlier = history
        messages.append(Message(from: .you, text: text, tags: seen))
        begin(text, kind, seen, earlier, store)
    }

    public func tryAgain(_ store: DaykeepStore) {
        guard let last, !waiting else { return }
        if messages.last?.from == .problem { messages.removeLast() }
        begin(last.text, last.kind, last.tags, Self.told(messages.dropLast()), store)
    }

    /// Stops waiting. What you typed goes back in the field, unless you are already writing something else.
    public func stop() {
        guard waiting else { return }
        task?.cancel(); task = nil; waiting = false
        guard let last, messages.last?.from == .you else { return }
        messages.removeLast()
        if draft.isEmpty, !Self.starters.contains(last.text) { draft = last.text; dumping = last.kind == .brainDump }
    }

    static let starters: Set<String> = ["Plan my day", "Write my standup"]
    private func begin(_ text: String, _ kind: Kind, _ seen: [AITag], _ earlier: String, _ store: DaykeepStore) {
        last = (text, kind, seen); waiting = true; doing = Self.doing(kind, text, seen, store)
        let before = latest?.text
        slow?.cancel()
        slow = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8)); guard !Task.isCancelled, let self, self.waiting else { return }
            self.doing = "Still waiting for \(store.ai?.name ?? "AI")"
        }
        task = Task { [weak self] in
            let answer = await Self.answer(text, kind, seen, earlier, before, store)
            guard let self, !Task.isCancelled else { return }
            self.waiting = false; self.task = nil; self.messages.append(answer)
            if answer.from == .ai { self.dumping = false }
        }
    }

    @ObservationIgnored private var slow: Task<Void, Never>?
    private static func doing(_ kind: Kind, _ text: String, _ seen: [AITag], _ store: DaykeepStore) -> String {
        switch kind {
        case .standup: return "Reading your standup"
        case .brainDump: return "Reading your notes"
        case .reword: return "Writing another version"
        case .planDay, .ask:
            if StandupBrief.isPasted(text) { return "Reading your standup" }
            let n = Set(seen.flatMap(store.taskIDs)).count
            if n == 0 { return "Thinking" }
            return seen == [.today] ? "Looking at today’s \(n == 1 ? "task" : "\(n) tasks")" : "Looking at \(n) task\(n == 1 ? "" : "s")"
        }
    }

    private static func answer(_ text: String, _ kind: Kind, _ seen: [AITag], _ earlier: String, _ before: String?, _ store: DaykeepStore) async -> Message {
        guard let ai = store.ai else { return Message(from: .problem, text: "AI is off. Turn it on in Settings → AI.") }
        do {
            switch kind {
            // Pasted standup notes are for wording, never for changing tasks.
            case .ask where StandupBrief.isPasted(text): let brief = await store.standupBrief(text); return spoken(try await ai.ask { try await $0.standup(brief) })
            case .ask, .planDay:
                let plan = try await store.plan(kind == .planDay ? "Plan my day. Say in which order to do today’s open tasks and why, in two to five short sentences. Think of times, priority and what is blocked. Suggest no changes." : text, earlier: earlier, seeing: seen)
                if let draft = plan.draft { return Message(from: .ai, text: draft, copies: true, intro: plan.reply) }
                var rows = plan.steps.map { Row(words: store.describe($0), kind: $0.kind) }, reply = plan.reply
                // AI can misread you, or take pasted words for an order. So a lot to delete starts unticked.
                let gone = rows.indices.filter { if case .stopRepeat = rows[$0].kind { true } else { rows[$0].deletes } }
                if gone.count > 3 { for i in gone { rows[i].keep = false }; reply = "This would delete or stop \(gone.count) things, so nothing of that is ticked. Tick what you really want gone." }
                return Message(from: .ai, text: reply, rows: rows, note: kind == .ask && plan.steps.isEmpty && plan.needs == nil ? "Nothing was added or changed." : nil, needs: plan.needs)
            case .brainDump:
                let labels = store.labels, found = try await ai.ask { try await $0.tasks(from: text, labels: labels) }
                guard !found.isEmpty else { return Message(from: .ai, text: "I found no tasks in there.") }
                return Message(from: .ai, text: found.count == 1 ? "I found 1 task." : "I found \(found.count) tasks. Untick any you don’t want.", rows: found.map { Row(words: store.describe(AIStep(.add($0))), kind: .add($0)) })
            case .standup:
                let isEmpty = await store.standup().isEmpty
                guard store.standupEdit != nil || !isEmpty else { return Message(from: .ai, text: "There is nothing in your standup yet. It fills in as you add and tick tasks.") }
                // A wish such as "shorter" is about the words it gave before.
                let wish = starters.contains(text) ? nil : text, brief = await store.standupBrief(await store.standupNotes(), wish: wish, before: wish.map(DaykeepStore.isFollowUp) == true ? before : nil)
                return spoken(try await ai.ask { try await $0.standup(brief) })
            case .reword:
                guard let before, let new = try await ai.ask({ try await $0.reword(before, text) }) else { return aside }
                return Message(from: .ai, text: new, copies: true, intro: "Here’s another version:")
            }
        } catch { return Message(from: .problem, text: (error as? AIError)?.message(ai.name) ?? error.localizedDescription) }
    }

    private static let aside = Message(from: .ai, text: "This is already short.", isAside: true)
    private static func spoken(_ text: String?) -> Message {
        guard let text else { return aside }
        // Two and a half words a second is an ordinary pace. Rounded, and never less than five.
        let seconds = max(5, Int((Double(StandupBrief.words(text)) / 2.5 / 5).rounded()) * 5)
        return Message(from: .ai, text: text, copies: true, intro: "Here’s a short version, about \(seconds) seconds:", isStandup: true)
    }

    // MARK: Suggestions

    public func change(_ message: UUID, _ row: UUID, _ body: (inout Row) -> Void) {
        guard let m = messages.firstIndex(where: { $0.id == message }), messages[m].outcome == nil, let r = messages[m].rows.firstIndex(where: { $0.id == row }) else { return }
        body(&messages[m].rows[r])
    }

    /// Does what is ticked, as one step to undo.
    public func agree(_ message: UUID, _ store: DaykeepStore) {
        guard let m = messages.firstIndex(where: { $0.id == message }), messages[m].outcome == nil else { return }
        let kept = messages[m].rows.filter { $0.keep && $0.adding?.text.trimmingCharacters(in: .whitespaces).isEmpty != true }
        guard !kept.isEmpty else { return }
        let added = kept.compactMap(\.adding)
        if added.count == kept.count { store.addAll(added) } else { store.run(kept.map { AIStep($0.kind) }) }
        messages[m].outcome = added.count == kept.count ? "Added \(added.count) task\(added.count == 1 ? "" : "s")." : "Done."
    }

    /// "Add 3 tasks", "Make 3 changes, 1 delete".
    public static func title(_ rows: [Row]) -> String {
        func n(_ count: Int, _ word: String) -> String { "\(count) \(word)\(count == 1 ? "" : "s")" }
        if !rows.contains(where: \.keep) { return "Nothing ticked" }
        let kept = rows.filter(\.keep), deletes = kept.filter(\.deletes).count, others = kept.count - deletes
        if deletes > 0 { return others == 0 ? "Delete \(n(deletes, "task"))" : "Make \(n(others, "change")), \(n(deletes, "delete"))" }
        return rows.allSatisfy { $0.adding != nil } ? "Add \(n(others, "task"))" : "Make \(n(others, "change"))"
    }

    // MARK: What was said before

    private var history: String { Self.told(messages[...]) }
    /// The last few messages, so "and the other one too" makes sense.
    private static func told(_ messages: ArraySlice<Message>) -> String {
        messages.filter { $0.from != .problem }.suffix(6).map { m in
            "\(m.from == .you ? "They" : "You"): \(m.text.prefix(600))" + (m.rows.isEmpty ? (m.note == nil ? "" : " [suggested nothing, so nothing was added or changed]") : " [suggested: \(m.rows.prefix(20).map(\.words).joined(separator: "; ")). \(m.outcome == nil ? "Not done." : "They agreed.")]")
        }.joined(separator: "\n")
    }
}
