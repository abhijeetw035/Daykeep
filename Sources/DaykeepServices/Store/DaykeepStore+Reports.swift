import DaykeepDomain
import Foundation

struct StandupEdit: Codable { let day: LocalDate, text: String }

extension DaykeepStore {
    /// Open tasks for today and before, and in notes: everything you could work on now.
    var workable: [TaskItem] { backlog.flatMap(\.tasks) + board.filter { $0.card.day == nil || $0.card.day == today }.flatMap(\.open) }

    public var focus: [TaskItem] { FocusRanker.top(workable, today: today, now: now) }
    public var stale: [TaskItem] { StaleFinder.stale(workable, now: now) }

    private func start(of day: LocalDate) -> Date { day.at(TimeOfDay(0)!, calendar: clock.calendar) }

    public func standup() async -> Standup {
        let since = start(of: StandupBuilder.previousWorkday(before: today)), done = (try? await repository.completed(from: since, to: .distantFuture)) ?? []
        let work = { [labels] (t: TaskItem) in StandupBuilder.isWork(t, labels: labels) }
        let notes = board.filter { $0.card.day == nil }.flatMap(\.open).filter { $0.priority == .high }
        return StandupBuilder.build(completed: done.filter(work), planned: (board.filter { $0.card.day == today }.flatMap(\.open) + notes).filter(work), blockers: workable.filter(\.blocker).filter(work))
    }

    /// Keeps your own version for today. `nil` goes back to the one that follows your tasks.
    public func editStandup(_ text: String?) {
        guard standupEdit != text else { return }
        standupEdit = text
        enqueue { [self] in try await repository.apply([.setValue("standup", try text.map { try JSONEncoder().encode(StandupEdit(day: today, text: $0)) })]) }
    }

    public func keep(_ id: UUID) { edit(id, "Keep Task") { [now] in $0.keep(at: now) } }

    /// Hides the "hasn't moved" message for a week.
    public func snoozeStale() {
        let ids = stale.map(\.id), until = now.addingTimeInterval(7 * 86_400)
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

    /// Any week, counted from the tasks as they are now. "Left over" is what was planned by then and not finished in time.
    public func review(of start: LocalDate) async -> WeekReview {
        let after = start.adding(days: 7), done = (try? await repository.completed(from: self.start(of: start), to: self.start(of: after))) ?? []
        let last = min(after, today).adding(days: -1)
        let open = ((try? await repository.openTasks(before: LocalDate("9999-12-31")!)) ?? []).map(\.task)
        let later = after > today ? [] : (try? await repository.completed(from: self.start(of: after), to: .distantFuture)) ?? []
        return WeekReview(start: start, completed: done, leftOver: (open + later).filter { $0.ruleID == nil && $0.originDay <= last }.sorted { ($0.originDay, $0.order) < ($1.originDay, $1.order) })
    }

    /// Weeks with a saved summary, newest first. Two summaries of one week count once.
    public func reviewedWeeks() async -> [(start: LocalDate, cards: [CardWithTasks])] {
        let all = await summaries()
        return Dictionary(grouping: all) { WeekReview.start(title: $0.card.title, created: LocalDate($0.card.createdAt, calendar: clock.calendar), firstDay: settings.weekStart) ?? LocalDate($0.card.createdAt, calendar: clock.calendar).startOfWeek(firstDay: settings.weekStart) }
            .map { ($0.key, $0.value) }.sorted { $0.0 > $1.0 }
    }

    public func deleteSummaries(_ ids: [UUID]) {
        act("Delete Summary", notice: "Summary moved to Trash") { [self] in
            var changes: [Change] = []
            for id in ids { if var c = try await repository.card(id)?.card { c.trashedAt = now; changes.append(.saveCard(c)) } }
            return changes
        }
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
