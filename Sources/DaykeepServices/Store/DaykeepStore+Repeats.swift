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

    /// Clicking a notification counts as an answer, so it stops ringing again.
    func noticed(_ id: UUID) {
        enqueue { [self] in
            guard var t = try await repository.task(id) else { return }
            t.keep(at: now); try await repository.apply([.saveTask(t)]); try await reload()
        }
    }

    /// When a task on the board rings.
    public func reminder(_ id: UUID) -> Date? { board.flatMap(\.tasks).first { $0.id == id }?.remindAt }

    public func reminders() async -> [TaskItem] { (try? await repository.withReminders()) ?? [] }

    public func moveLeftoversToTomorrow() {
        move(board.filter { $0.card.day == today }.flatMap(\.open).filter { !$0.isMissable(waiting) }.map(\.id), to: today.adding(days: 1))
    }

    // MARK: Repeats

    /// Today's tasks from repeats that are due.
    func repeatChanges() async throws -> [Change] {
        var due: [Rule] = []
        for r in try await repository.rules() {
            // One of these is always open. If it went missing with a deleted card, it starts again today.
            if !r.waitsForDone { if RuleEngine.isDue(r, on: today) { due.append(r) } }
            else if r.start <= today { let made = try await repository.tasks(rule: r.id); if made.allSatisfy(\.done) { due.append(r) } }
        }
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

    /// The next task of a repeat that comes back so many days after it's done.
    func next(after t: TaskItem) async throws -> [Change] {
        guard let id = t.ruleID, var rule = try await repository.rules().first(where: { $0.id == id }), case .afterDone(let days) = rule.frequency,
              !(try await repository.tasks(rule: id)).contains(where: { !$0.done && $0.id != t.id }) else { return [] }
        let day = today.adding(days: days)
        var card = try await dayCard(day, lane: Router().lane(for: rule.text, labelIDs: rule.labelIDs, labels: try await repository.labels()))
        card.archived = false; rule.lastMade = day
        return [.saveRule(rule), .saveCard(card), .saveTask(task(from: rule, on: card))]
    }

    /// Unticking takes back the one that ticking made.
    func takingBack(_ t: TaskItem, since: Date) async throws -> [Change] {
        guard let id = t.ruleID, try await repository.rules().first(where: { $0.id == id })?.waitsForDone == true else { return [] }
        return try await repository.tasks(rule: id).filter { !$0.done && $0.id != t.id && $0.createdAt >= since }.map { .deleteTask($0.id) }
    }

    func task(from rule: Rule, on card: Card, offset: Double = 0) -> TaskItem {
        let day = card.day ?? today
        return TaskItem(cardID: card.id, text: rule.text, priority: rule.priority ?? settings.priorityEngine.priority(for: rule.text), priorityIsManual: rule.priority != nil, blocker: rule.blocker, labelIDs: rule.labelIDs + [card.laneLabelID ?? (rule.labelIDs.isEmpty ? KeywordStep.label(for: rule.text, in: labels)?.id : nil)].compactMap { $0 }.filter { !rule.labelIDs.contains($0) },
                        remindAt: rule.time.map { day.at($0, calendar: clock.calendar) }, ruleID: rule.id, originDay: day, createdAt: now, order: now.timeIntervalSince1970 + offset)
    }

    /// "Standup every weekday at 10:25am" typed into an add field.
    func addingRepeat(_ p: ParsedInput, _ frequency: Rule.Frequency, labelIDs: [UUID], labels: [TaskLabel]) async throws -> [Change] {
        var rule = Rule(text: p.text, frequency: frequency, time: p.time, priority: p.priority, blocker: p.blocker, labelIDs: labelIDs, start: RuleEngine.start(frequency, from: p.due ?? today))
        let first = rule.waitsForDone ? rule.start : (0...366).lazy.map { rule.start.adding(days: $0) }.first { RuleEngine.occurs(rule, on: $0) } ?? rule.start
        notice = Notice(text: "Repeats \(RuleEngine.describe(frequency, time: p.time))" + (first == today ? "" : ", from \(DayFormat.relative(first, today: today))"), canUndo: true)
        guard first == today || rule.waitsForDone else { return [.saveRule(rule)] }
        let card = try await dayCard(first, lane: Router().lane(for: p.text, labelIDs: labelIDs, labels: labels))
        rule.lastMade = first
        var t = task(from: rule, on: card)
        if let r = t.remindAt, r <= now { t.remind(at: nil, now: now) } // that time has gone for today
        return [.saveRule(rule), .saveCard(card), .saveTask(t)]
    }

    /// Makes an existing task repeat, keeping everything about it.
    public func repeatTask(_ id: UUID, _ frequency: Rule.Frequency, time: TimeOfDay? = nil) {
        act("Repeat Task", notice: "Repeats \(RuleEngine.describe(frequency, time: nil))") { [self] in try await repeating(id, frequency, time: time) }
    }

    func repeating(_ id: UUID, _ frequency: Rule.Frequency, time: TimeOfDay?) async throws -> [Change] {
        guard var t = try await repository.task(id) else { return [] }
        let day = try await repository.card(t.cardID)?.card.day ?? today
        if let r = t.ruleID, var rule = try await repository.rules().first(where: { $0.id == r }) { let old = rule; rule.frequency = frequency; if let time { rule.time = time }; return [.saveRule(recounted(rule, from: old))] }
        let rule = Rule(text: t.text, frequency: frequency, time: time ?? t.remindAt.map { TimeOfDay($0, calendar: clock.calendar) }, priority: t.priorityIsManual ? t.priority : nil, blocker: t.blocker, labelIDs: t.labelIDs, start: RuleEngine.start(frequency, from: day), lastMade: day)
        t.link(rule: rule.id)
        return [.saveRule(rule), .saveTask(t)]
    }

    /// What AI suggested for a repeat. Its open tasks take the new name and time too, if that time is still to come.
    func changingRepeat(_ id: UUID, _ frequency: Rule.Frequency?, _ time: TimeOfDay?, _ text: String?) async throws -> [Change] {
        guard let old = try await repository.rules().first(where: { $0.id == id }) else { return [] }
        var rule = old; rule.frequency = frequency ?? old.frequency; rule.time = time ?? old.time; rule.text = text ?? old.text
        rule = recounted(rule, from: old)
        guard rule != old else { return [] }
        var changes: [Change] = [.saveRule(rule)]
        for var t in try await repository.tasks(rule: id) where !t.done {
            let before = t
            if let text, t.text != text { t.rename(text, at: now) }
            if let time, let day = try await repository.card(t.cardID)?.card.day { let at = day.at(time, calendar: clock.calendar); if at > now { t.remind(at: at, now: now) } }
            if t != before { changes.append(.saveTask(t)) }
        }
        return changes
    }

    func endingRepeat(_ id: UUID) async throws -> [Change] {
        guard try await repository.rules().contains(where: { $0.id == id }) else { return [] }
        return try await repository.tasks(rule: id).filter { !$0.done }.map { var t = $0; t.link(rule: nil); return .saveTask(t) } + [.deleteRule(id)]
    }

    public func saveRule(_ rule: Rule) {
        act("Edit Repeat") { [self] in
            let all = try await repository.rules()
            let new = all.first { $0.id == rule.id }.map { recounted(rule, from: $0) } ?? rule
            return all.contains(new) ? [] : [.saveRule(new)]
        }
    }

    /// "Every 2 weeks" counts from the day it was chosen, not from when the repeat was first made.
    /// Its first day and the last day it made a task for are the store's to keep, not the editor's.
    private func recounted(_ rule: Rule, from old: Rule) -> Rule {
        var r = rule
        r.start = old.start; r.lastMade = old.lastMade
        guard r.frequency != old.frequency else { return r }
        switch r.frequency { case .everyDays, .everyWeeks: r.start = RuleEngine.start(r.frequency, from: today); default: break }
        return r
    }

    /// Tasks already made stay, as ordinary tasks.
    public func deleteRule(_ id: UUID) {
        act("Stop Repeating", notice: "It won’t repeat any more") { [self] in try await endingRepeat(id) }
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
