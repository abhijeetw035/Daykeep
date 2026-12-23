import DaykeepDomain
import Foundation

extension DaykeepStore {
    /// Open tasks for today and before, and in notes: everything you could work on now.
    var workable: [TaskItem] { backlog.flatMap(\.tasks) + board.filter { $0.card.day == nil || $0.card.day == today }.flatMap(\.open) }

    public var focus: [TaskItem] { FocusRanker.top(workable, today: today, now: now) }
    public var stale: [TaskItem] { StaleFinder.stale(workable, now: now) }

    private func start(of day: LocalDate) -> Date { day.at(TimeOfDay(0)!, calendar: clock.calendar) }

    public func standup() async -> String {
        let since = start(of: StandupBuilder.previousWorkday(before: today)), done = (try? await repository.completed(from: since, to: .distantFuture)) ?? []
        let work = { [labels] (t: TaskItem) in StandupBuilder.isWork(t, labels: labels) }
        let notes = board.filter { $0.card.day == nil }.flatMap(\.open).filter { $0.priority == .high }
        return StandupBuilder.text(completed: done.filter(work), planned: (board.filter { $0.card.day == today }.flatMap(\.open) + notes).filter(work), blockers: workable.filter(\.blocker).filter(work), today: today, calendar: clock.calendar)
    }

    public func keep(_ id: UUID) { edit(id, "Keep Task") { [now] in $0.keep(at: now) } }

    /// Hides the "hasn't moved" message for three days.
    public func snoozeStale() {
        let ids = stale.map(\.id), until = now.addingTimeInterval(3 * 86_400)
        act("Hide Old Tasks") { [self] in
            var changes: [Change] = []
            for id in ids { if var t = try await repository.task(id) { t.snoozeStale(until: until); changes.append(.saveTask(t)) } }
            return changes
        }
    }

    // MARK: Week

    public func week(from start: LocalDate) async -> (cards: [CardWithTasks], summary: WeekSummary) {
        let end = start.adding(days: 6), cards = (try? await repository.cards(in: start...end)) ?? []
        let done = (try? await repository.completed(from: self.start(of: start), to: self.start(of: end.adding(days: 1)))) ?? []
        return (cards, WeekSummary(start: start, completed: done, open: cards.flatMap(\.open).count))
    }

    public func summaries() async -> [CardWithTasks] { (try? await repository.summaries()) ?? [] }

    /// Written once a week has ended, so nothing finished on its last evening is left out.
    func summaryChanges() async throws -> [Change] {
        let last = today.startOfWeek(firstDay: settings.weekStart).adding(days: -7), key = "summary", mark = Data(last.description.utf8)
        if let made = try await repository.value(key).flatMap({ LocalDate(String(decoding: $0, as: UTF8.self)) }), made >= last { return [] }
        let done = try await repository.completed(from: start(of: last), to: start(of: last.adding(days: 7)))
        let open = try await repository.openTasks(before: last.adding(days: 7)).filter { $0.task.ruleID == nil }.count
        guard !done.isEmpty else { return [.setValue(key, mark)] }
        let s = WeekSummary(start: last, completed: done, open: open)
        return [.saveCard(Card(kind: .summary, title: s.title(today: today), body: s.body, createdAt: now)), .setValue(key, mark)]
    }
}
