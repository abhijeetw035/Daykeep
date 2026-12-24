import DaykeepDomain
import Foundation

public struct RepeatSuggestion: Equatable, Sendable {
    public let taskID: UUID, text: String, frequency: Rule.Frequency
}

extension DaykeepStore {
    // MARK: Reminders

    public func setReminder(_ id: UUID, at date: Date?) { edit(id, date == nil ? "Remove Reminder" : "Set Reminder") { [now] in $0.remind(at: date, now: now) } }

    /// Not a user action, so it isn't undoable.
    func markReminded(_ ids: [UUID]) {
        enqueue { [self] in
            var changes: [Change] = []
            for id in ids { if var t = try await repository.task(id) { t.markReminded(at: now); changes.append(.saveTask(t)) } }
            try await repository.apply(changes)
            try await reload()
        }
    }

    public func reminders() async -> [TaskItem] { (try? await repository.withReminders()) ?? [] }

    public func moveLeftoversToTomorrow() {
        move(board.filter { $0.card.day == today }.flatMap(\.open).filter { $0.ruleID == nil }.map(\.id), to: today.adding(days: 1))
    }

    // MARK: Repeats

    /// Today's tasks from repeats that are due.
    func repeatChanges() async throws -> [Change] {
        let due = try await repository.rules().filter { RuleEngine.isDue($0, on: today) }
        guard !due.isEmpty else { return [] }
        let labels = try await repository.labels()
        var cards: [UUID?: Card] = [:], changes: [Change] = []
        for (i, var rule) in due.enumerated() {
            let lane = Router().lane(for: rule.text, labelIDs: rule.labelIDs, labels: labels), card: Card
            if let known = cards[lane] { card = known } else { var c = try await dayCard(today, lane: lane); c.archived = false; cards[lane] = c; card = c }
            rule.lastMade = today
            changes += [.saveTask(task(from: rule, on: card, offset: Double(i) / 1000)), .saveRule(rule)]
        }
        return cards.values.map { .saveCard($0) } + changes
    }

    func task(from rule: Rule, on card: Card, offset: Double = 0) -> TaskItem {
        let day = card.day ?? today
        return TaskItem(cardID: card.id, text: rule.text, priority: rule.priority ?? settings.priorityEngine.priority(for: rule.text), priorityIsManual: rule.priority != nil, blocker: rule.blocker, labelIDs: rule.labelIDs + [card.laneLabelID].compactMap { $0 }.filter { !rule.labelIDs.contains($0) },
                        remindAt: rule.time.map { day.at($0, calendar: clock.calendar) }, ruleID: rule.id, originDay: day, createdAt: now, order: now.timeIntervalSince1970 + offset)
    }

    /// "Standup every weekday at 10:25am" typed into an add field.
    func addingRepeat(_ p: ParsedInput, _ frequency: Rule.Frequency, labelIDs: [UUID], labels: [TaskLabel]) async throws -> [Change] {
        var rule = Rule(text: p.text, frequency: frequency, time: p.time, priority: p.priority, blocker: p.blocker, labelIDs: labelIDs, start: p.due ?? today)
        let first = (0...366).lazy.map { rule.start.adding(days: $0) }.first { RuleEngine.occurs(rule, on: $0) } ?? rule.start
        notice = Notice(text: "Repeats \(RuleEngine.describe(frequency, time: p.time))" + (first == today ? "" : ", from \(DayFormat.relative(first, today: today))"), canUndo: true)
        guard first == today else { return [.saveRule(rule)] }
        let card = try await dayCard(today, lane: Router().lane(for: p.text, labelIDs: labelIDs, labels: labels))
        rule.lastMade = today
        var t = task(from: rule, on: card)
        if let r = t.remindAt, r <= now { t.remind(at: nil, now: now) } // that time has gone for today
        return [.saveRule(rule), .saveCard(card), .saveTask(t)]
    }

    /// Makes an existing task repeat, keeping everything about it.
    public func repeatTask(_ id: UUID, _ frequency: Rule.Frequency, time: TimeOfDay? = nil) {
        act("Repeat Task", notice: "Repeats \(RuleEngine.describe(frequency, time: nil))") { [self] in
            guard var t = try await repository.task(id) else { return [] }
            let day = try await repository.card(t.cardID)?.card.day ?? today
            if let r = t.ruleID, var rule = try await repository.rules().first(where: { $0.id == r }) { rule.frequency = frequency; if let time { rule.time = time }; return [.saveRule(rule)] }
            let rule = Rule(text: t.text, frequency: frequency, time: time ?? t.remindAt.map { TimeOfDay($0, calendar: clock.calendar) }, priority: t.priorityIsManual ? t.priority : nil, blocker: t.blocker, labelIDs: t.labelIDs, start: day, lastMade: day)
            t.link(rule: rule.id)
            return [.saveRule(rule), .saveTask(t)]
        }
    }

    public func saveRule(_ rule: Rule) { act("Edit Repeat") { [self] in try await repository.rules().contains(rule) ? [] : [.saveRule(rule)] } }

    /// Tasks already made stay, as ordinary tasks.
    public func deleteRule(_ id: UUID) {
        act("Stop Repeating", notice: "It won’t repeat any more") { [self] in
            try await repository.tasks(rule: id).filter { !$0.done }.map { var t = $0; t.link(rule: nil); return .saveTask(t) } + [.deleteRule(id)]
        }
    }

    // MARK: "Make this repeat?"

    /// Looks for the same task added on several different days.
    func suggestRepeat(for task: TaskItem) async throws {
        guard task.ruleID == nil, !rules.contains(where: { $0.text.lowercased() == task.text.lowercased() }), try await !dismissed().contains(task.text.lowercased()) else { return }
        if let f = RepeatSuggester.frequency(try await repository.days(using: task.text, since: today.adding(days: -60))) { suggestion = RepeatSuggestion(taskID: task.id, text: task.text, frequency: f) }
    }

    public func acceptSuggestion() { if let s = suggestion { repeatTask(s.taskID, s.frequency) }; suggestion = nil }

    public func clearSuggestion() { suggestion = nil }

    public func dismissSuggestion() {
        guard let s = suggestion else { return }
        suggestion = nil
        enqueue { [self] in try await repository.apply([.setValue("dismissed", try JSONEncoder().encode(try await dismissed() + [s.text.lowercased()]))]) }
    }

    private func dismissed() async throws -> [String] { try await repository.value("dismissed").flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? [] }

    // MARK: Settings

    public func updateSettings(_ change: @escaping @MainActor (inout AppSettings) -> Void) {
        var s = settings; change(&s)
        guard s != settings else { return }
        settings = s
        enqueue { [self] in try await repository.apply([.setValue("settings", try JSONEncoder().encode(s))]); try await reload() }
    }
}
