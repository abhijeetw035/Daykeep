import Foundation

/// Builds the text to read out at a standup.
public enum StandupBuilder {
    /// The last weekday before `day`, so Monday's standup covers Friday and the weekend.
    public static func previousWorkday(before day: LocalDate) -> LocalDate {
        (1...7).lazy.map { day.adding(days: -$0) }.first { !$0.weekday.isWeekend } ?? day.adding(days: -1)
    }

    /// - Parameters:
    ///   - completed: tasks finished since the previous working day.
    ///   - planned: open tasks for today.
    ///   - blockers: every open blocked task.
    public static func text(completed: [TaskItem], planned: [TaskItem], blockers: [TaskItem], today: LocalDate, calendar: Calendar = .current) -> String {
        let doneToday = completed.filter { LocalDate($0.doneAt!, calendar: calendar) == today }.map { $0.text + " (done)" }
        let before = completed.filter { LocalDate($0.doneAt!, calendar: calendar) < today }.map(\.text)
        let last = previousWorkday(before: today)
        return [
            section(last == today.adding(days: -1) ? "Yesterday" : "Since \(last.weekday.short)", before, empty: "Nothing ticked off"),
            section("Today", doneToday + planned.filter { !$0.blocker }.map(\.text), empty: "Planning the day"),
            section("Blockers", blockers.map(\.text), empty: "None"),
        ].joined(separator: "\n\n")
    }

    /// Work tasks, and tasks without a label. One work label is enough.
    public static func isWork(_ task: TaskItem, labels: [TaskLabel]) -> Bool {
        let own = labels.filter { task.labelIDs.contains($0.id) }
        return own.isEmpty || own.contains(where: \.countsAsWork)
    }

    private static func section(_ title: String, _ lines: [String], empty: String) -> String {
        title + "\n" + (lines.isEmpty ? [empty] : lines).map { "• \($0)" }.joined(separator: "\n")
    }
}

/// Picks what to work on now: priority first, then age and reminders coming up. Blocked tasks sit out.
public enum FocusRanker {
    public static func top(_ tasks: [TaskItem], today: LocalDate, now: Date, count: Int = 3) -> [TaskItem] {
        func score(_ t: TaskItem) -> Double {
            Double(t.priority.rawValue) * 10 + Double(min(max(t.originDay.days(until: today), 0), 10)) * 1.5 + ((t.remindAt.map { $0.timeIntervalSince(now) < 2 * 3600 } ?? false) ? 8 : 0)
        }
        return Array(tasks.filter { !$0.done && !$0.blocker }.sorted { (score($1), $0.createdAt) < (score($0), $1.createdAt) }.prefix(count))
    }
}

/// Open tasks nobody has touched for a week.
public enum StaleFinder {
    public static func stale(_ tasks: [TaskItem], now: Date) -> [TaskItem] {
        tasks.filter { !$0.done && $0.ruleID == nil && now.timeIntervalSince($0.touchedAt) > 7 * 86_400 && ($0.snoozedUntil.map { $0 < now } ?? true) }
    }
}

public struct WeekSummary: Equatable, Sendable {
    public let start: LocalDate, done: Int, byPriority: [Priority: Int], open: Int, highlights: [String]

    /// - Parameter completed: tasks finished in this week, all seven days of it.
    public init(start: LocalDate, completed: [TaskItem], open: Int) {
        self.start = start; self.open = open; done = completed.count
        byPriority = Dictionary(grouping: completed, by: \.priority).mapValues(\.count)
        highlights = completed.filter { $0.ruleID == nil }.sorted { ($1.priority, $0.doneAt!) < ($0.priority, $1.doneAt!) }.prefix(6).map(\.text)
    }

    public func title(today: LocalDate) -> String {
        let end = start.adding(days: 6)
        return "Week of \(start.month == end.month ? "\(start.day)" : DayFormat.day(start, today: end))–\(DayFormat.day(end, today: today))"
    }

    public var body: String {
        var lines = ["Finished: \(done) task\(done == 1 ? "" : "s")", "Still open: \(open)"]
        if let top = byPriority.max(by: { ($0.value, $0.key) < ($1.value, $1.key) }) { lines.append("Busiest priority: \(top.key.name) (\(top.value) done)") }
        if !highlights.isEmpty { lines += ["", "Highlights:"] + highlights.map { "• \($0)" } }
        return lines.joined(separator: "\n")
    }
}
