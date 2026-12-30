import DaykeepDomain
import Foundation
import Observation

/// The conversation in the AI panel. It is kept until the app quits, and never saved.
/// Nothing is sent until you send it, and nothing changes until you agree.
@MainActor @Observable public final class AIChat {
    public enum Kind: Sendable { case ask, brainDump, planDay, standup }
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
        /// Text worth copying, such as a standup.
        public var copies = false
        /// What came of the suggestions, once you agreed.
        public var outcome: String?
    }

    public private(set) var messages: [Message] = []
    public private(set) var waiting = false
    public var draft = ""
    /// What is typed next is a brain dump.
    public var dumping = false
    @ObservationIgnored private var last: (text: String, kind: Kind)?
    @ObservationIgnored private(set) var task: Task<Void, Never>?
    public init() {}

    public func startOver() { task?.cancel(); task = nil; waiting = false; messages = []; dumping = false; last = nil }

    /// Sends what is in the field.
    public func send(_ store: DaykeepStore) {
        let text = draft.replacingOccurrences(of: "\u{2028}", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !waiting else { return }
        draft = ""; ask(text, dumping ? .brainDump : .ask, in: store)
    }

    public func ask(_ text: String, _ kind: Kind = .ask, in store: DaykeepStore) {
        guard !waiting else { return }
        let earlier = history
        messages.append(Message(from: .you, text: text))
        begin(text, kind, earlier, store)
    }

    public func tryAgain(_ store: DaykeepStore) {
        guard let last, !waiting else { return }
        if messages.last?.from == .problem { messages.removeLast() }
        begin(last.text, last.kind, Self.told(messages.dropLast()), store)
    }

    /// Stops waiting. What you typed goes back in the field, unless you are already writing something else.
    public func stop() {
        guard waiting else { return }
        task?.cancel(); task = nil; waiting = false
        guard let last, messages.last?.from == .you else { return }
        messages.removeLast()
        if draft.isEmpty, last.kind == .ask || last.kind == .brainDump { draft = last.text; dumping = last.kind == .brainDump }
    }

    private func begin(_ text: String, _ kind: Kind, _ earlier: String, _ store: DaykeepStore) {
        last = (text, kind); waiting = true
        task = Task { [weak self] in
            let answer = await Self.answer(text, kind, earlier, store)
            guard let self, !Task.isCancelled else { return }
            self.waiting = false; self.task = nil; self.messages.append(answer)
            if answer.from == .ai { self.dumping = false }
        }
    }

    private static func answer(_ text: String, _ kind: Kind, _ earlier: String, _ store: DaykeepStore) async -> Message {
        guard let ai = store.ai else { return Message(from: .problem, text: "AI is off. Turn it on in Settings → AI.") }
        do {
            switch kind {
            case .ask, .planDay:
                let plan = try await store.plan(kind == .planDay ? "Plan my day. Say in which order to do today’s open tasks and why, in two to five short sentences. Think of times, priority and what is blocked. Suggest no changes." : text, earlier: earlier)
                return Message(from: .ai, text: plan.reply, rows: plan.steps.map { Row(words: store.describe($0), kind: $0.kind) })
            case .brainDump:
                let labels = store.labels, found = try await ai.ask { try await $0.tasks(from: text, labels: labels) }
                guard !found.isEmpty else { return Message(from: .ai, text: "I found no tasks in there.") }
                return Message(from: .ai, text: found.count == 1 ? "I found 1 task." : "I found \(found.count) tasks. Untick any you don’t want.", rows: found.map { Row(words: store.describe(AIStep(.add($0))), kind: .add($0)) })
            case .standup:
                let now = await store.standup(), notes = store.standupEdit ?? now.text
                guard store.standupEdit != nil || !now.isEmpty else { return Message(from: .ai, text: "There is nothing in your standup yet. It fills in as you add and tick tasks.") }
                return Message(from: .ai, text: try await ai.ask { try await $0.rewrite(standup: notes) }, copies: true)
            }
        } catch { return Message(from: .problem, text: (error as? AIError)?.message(ai.name) ?? error.localizedDescription) }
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
        let kept = rows.filter(\.keep), deletes = kept.filter(\.deletes).count, others = kept.count - deletes
        if deletes > 0 { return others == 0 ? "Delete \(n(deletes, "task"))" : "Make \(n(others, "change")), \(n(deletes, "delete"))" }
        return rows.allSatisfy { $0.adding != nil } ? "Add \(n(others, "task"))" : "Make \(n(others, "change"))"
    }

    // MARK: What was said before

    private var history: String { Self.told(messages[...]) }
    /// The last few messages, so "and the other one too" makes sense.
    private static func told(_ messages: ArraySlice<Message>) -> String {
        messages.filter { $0.from != .problem }.suffix(6).map { m in
            "\(m.from == .you ? "They" : "You"): \(m.text.prefix(600))" + (m.rows.isEmpty ? "" : " [suggested: \(m.rows.prefix(20).map(\.words).joined(separator: "; ")). \(m.outcome == nil ? "Not done." : "They agreed.")]")
        }.joined(separator: "\n")
    }
}
