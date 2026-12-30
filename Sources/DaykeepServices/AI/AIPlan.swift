import DaykeepDomain
import Foundation

/// One change AI suggests. Nothing happens until you say yes.
public struct AIStep: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case add(ParsedInput), move(UUID, LocalDate), finish(UUID), label(UUID, String), remind(UUID, LocalDate, TimeOfDay), priority(UUID, Priority), rename(UUID, String), delete(UUID)
    }
    public let id = UUID(), kind: Kind
    public init(_ kind: Kind) { self.kind = kind }
    public static func == (a: AIStep, b: AIStep) -> Bool { a.kind == b.kind }

    var task: UUID? {
        switch kind { case .add: nil; case .move(let t, _), .finish(let t), .label(let t, _), .remind(let t, _, _), .priority(let t, _), .rename(let t, _), .delete(let t): t }
    }
}

public struct AIPlan: Equatable, Sendable { public var reply: String, steps: [AIStep] }

extension AIAssistant {
    /// A task as AI sees it. Tasks are numbered, so an answer can only point at ones that exist.
    public struct Listed: Sendable { let id: UUID, text: String, day: LocalDate?, priority: Priority, labels: [String], waiting: Bool }
    static let mostTasks = 150

    private struct Raw: Decodable {
        struct Action: Decodable { var action: String, tasks: [Int]?, text: String?, date: String?, time: String?, label: String?, priority: String? }
        var reply: String?, actions: [Action]?
    }

    /// Turns a wish in plain words into steps to approve.
    public func plan(_ request: String, tasks: [Listed], labels: [TaskLabel], earlier: String = "") async throws -> AIPlan {
        let shown = tasks.prefix(Self.mostTasks)
        let list = shown.enumerated().map { i, t in "\(i + 1). \(t.text) [\(t.day.map { "\($0.weekday.short) \($0)" } ?? "no day"), \(t.priority.name)\(t.labels.isEmpty ? "" : ", " + t.labels.joined(separator: " "))\(t.waiting ? ", blocked" : "")]" }.joined(separator: "\n")
        let raw = try await ask(Raw.self, """
        You help someone manage a daily task board. Work out what they want and answer with JSON: {"reply": string, "actions": [{"action": string, "tasks": [number], "text": string or null, "date": string or null, "time": string or null, "label": string or null, "priority": "high", "mid", "low" or null}]}.
        Actions: "add" (text; date, time, label and priority if given; one action for each new task), "move" (tasks, date), "finish" (tasks), "label" (tasks, label), "remind" (tasks, date, time), "priority" (tasks, priority), "rename" (one task, text), "delete" (tasks, only when they clearly ask to delete or drop).
        "tasks" are numbers from the list. Do everything they ask and nothing more. Go through the whole list before you answer. If they ask a question, or nothing fits, leave "actions" empty and answer in "reply".
        If they paste messy notes, add one task for each thing to do.
        "reply" is one or two short sentences in their language, unless they ask for more, about the plan and not as if it were done. \(when)
        Labels: \(Self.describe(labels)). You may also use "work" for tasks that are work.
        """, "Open tasks:\n\(list.isEmpty ? "(none)" : list)\n\n\(earlier.isEmpty ? "" : "Earlier in this chat:\n\(earlier)\n\n")They say: \(request)", limit: 24_000)
        var steps: [AIStep] = []
        for a in (raw.actions ?? []).prefix(100) {
            let ids = (a.tasks ?? []).filter { shown.indices.contains($0 - 1) }.map { shown[$0 - 1].id }, label = a.label.map(TaskLabel.clean).flatMap { n in n == "work" || labels.contains { $0.name == n } ? n : nil }
            let day = day(a.date), time = time(a.time), priority = Self.priority(a.priority)
            switch a.action {
            case "add":
                guard let text = Self.line(a.text) else { continue }
                var p = ParsedInput(); p.text = text; p.due = day; p.time = time; p.priority = priority; p.labels = label.map { [$0] } ?? []
                steps.append(AIStep(.add(p)))
            case "move": if let day { steps += ids.map { AIStep(.move($0, day)) } }
            case "finish": steps += ids.map { AIStep(.finish($0)) }
            case "label": if let label { steps += ids.map { AIStep(.label($0, label)) } }
            case "remind": if let time { steps += ids.map { AIStep(.remind($0, day ?? today, time)) } }
            case "priority": if let priority { steps += ids.map { AIStep(.priority($0, priority)) } }
            case "rename": if ids.count == 1, let text = Self.line(a.text) { steps.append(AIStep(.rename(ids[0], text))) }
            case "delete": steps += ids.map { AIStep(.delete($0)) }
            default: continue
            }
        }
        let once = steps.reduce(into: [AIStep]()) { if !$0.contains($1) { $0.append($1) } }
        guard let reply = Self.line(raw.reply, most: 1200) ?? (once.isEmpty ? nil : "Here’s what I’d change.") else { throw AIError.badAnswer }
        return AIPlan(reply: reply, steps: once)
    }
}

extension DaykeepStore {
    /// Asks AI what to change.
    /// - Parameter earlier: what was said before in the same chat.
    public func plan(_ request: String, earlier: String = "") async throws -> AIPlan {
        guard let ai else { throw AIError.badKey }
        let open = (backlog.flatMap(\.tasks).map { ($0.originDay, $0) } as [(LocalDate?, TaskItem)]) + board.filter { $0.card.day.map { $0 >= today } ?? true }.flatMap { c in c.open.map { (c.card.day, $0) } }
        let list = open.map { day, t in AIAssistant.Listed(id: t.id, text: t.text, day: day, priority: t.priority, labels: labels.filter { t.labelIDs.contains($0.id) }.map(\.name), waiting: t.blocker) }
        return try await ai.ask { [labels] in try await $0.plan(request, tasks: list, labels: labels, earlier: earlier) }
    }

    /// "Move “Call Sam” to Mon 28 Dec", for the list you approve.
    public func describe(_ s: AIStep) -> String {
        func name(_ id: UUID) -> String { "“\((board.flatMap(\.tasks) + backlog.flatMap(\.tasks)).first { $0.id == id }?.text ?? "a task")”" }
        func day(_ d: LocalDate) -> String { DayFormat.relative(d, today: today) }
        switch s.kind {
        case .add(let p):
            let more = [p.due.map(day), p.time?.clock, p.labels.first.map { "@\($0)" }, p.priority.map { "\($0.name) priority" }].compactMap { $0 }
            return "Add “\(p.text)”" + (more.isEmpty ? "" : ", " + more.joined(separator: ", "))
        case .move(let t, let d): return "Move \(name(t)) to \(day(d))"
        case .finish(let t): return "Finish \(name(t))"
        case .label(let t, let l): return "Put \(name(t)) under \(labels.first { $0.name == l }?.title ?? TaskLabel(name: l, color: .fog).title)"
        case .remind(let t, let d, let at): return "Remind you about \(name(t)): \(day(d)), \(at.clock)"
        case .priority(let t, let p): return "Set \(name(t)) to \(p.name) priority"
        case .rename(let t, let new): return "Rename \(name(t)) to “\(new)”"
        case .delete(let t): return "Delete \(name(t))"
        }
    }

    /// Carries out what you approved, as one step to undo. A task that is gone or done by now is left alone.
    public func run(_ steps: [AIStep]) {
        // Deleting comes last, so it can't pull a task out from under another step.
        let order = steps.filter { if case .delete = $0.kind { false } else { true } } + steps.filter { if case .delete = $0.kind { true } else { false } }
        justMoved = Set(steps.compactMap(\.task))
        together("AI Changes", notice: { "\($0) change\($0 == 1 ? "" : "s") made" }, order.map { s in { [self] in try await changes(for: s) } })
    }

    private func changes(for s: AIStep) async throws -> [Change] {
        if case .add(let p) = s.kind { return try await adding(p, on: nil, to: nil, labelIDs: []) }
        guard let id = s.task, var t = try await repository.task(id), !t.done else { return [] }
        switch s.kind {
        case .add: return []
        case .move(_, let d): return try await moving([id], to: d)
        case .finish: return try await completing(t)
        case .label(_, let name):
            let (label, made) = try await ensureLabel(name), new: [Change] = made.map { [.saveLabel($0)] } ?? []
            guard (try await repository.labels() + [made].compactMap { $0 }).first(where: { $0.id == label })?.hasLane == true, try await repository.card(t.cardID)?.card.day != nil else {
                guard !t.labelIDs.contains(label) else { return [] }
                t.setLabels(t.labelIDs + [label]); return new + [.saveTask(t)]
            }
            return new + (try await movingToLane(id, label))
        case .remind(_, let d, let at): t.remind(at: d.at(at, calendar: clock.calendar), now: now); return [.saveTask(t)]
        case .priority(_, let p): t.setPriority(p, at: now); return [.saveTask(t)]
        case .rename(_, let text): t.rename(text, at: now); return [.saveTask(t)]
        case .delete: return try await deleting(id)
        }
    }
}
