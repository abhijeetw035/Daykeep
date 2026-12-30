import Foundation

/// What to say at a standup.
public struct Standup: Equatable, Sendable {
    public let done: [String], next: [String], blockers: [String]
    public init(done: [String] = [], next: [String] = [], blockers: [String] = []) { self.done = done; self.next = next; self.blockers = blockers }

    public var isEmpty: Bool { done.isEmpty && next.isEmpty && blockers.isEmpty }
    public var sections: [(title: String, lines: [String])] {
        [("Done", done.isEmpty ? ["Nothing ticked off yet"] : done), ("Next", next.isEmpty ? ["Nothing planned"] : next), ("Blockers", blockers.isEmpty ? ["None"] : blockers)]
    }
    public var text: String { sections.map { $0.title + "\n" + $0.lines.map { "• \($0)" }.joined(separator: "\n") }.joined(separator: "\n\n") }
}

public enum StandupBuilder {
    /// The last weekday before `day`, so Monday's standup covers Friday and the weekend.
    public static func previousWorkday(before day: LocalDate) -> LocalDate {
        (1...7).lazy.map { day.adding(days: -$0) }.first { !$0.weekday.isWeekend } ?? day.adding(days: -1)
    }

    /// - Parameters:
    ///   - completed: tasks finished since `since`.
    ///   - planned: open tasks for today. Steps are left out, their task says enough.
    ///   - blockers: every open blocked task.
    ///   - spent: seconds tracked for each task, if that should be said.
    public static func build(completed: [TaskItem], planned: [TaskItem], blockers: [TaskItem], spent: [UUID: TimeInterval] = [:]) -> Standup {
        Standup(done: Tally.lines(completed, spent: spent), next: Tally.lines(planned.filter { !$0.blocker && $0.parentID == nil }.map(\.text)), blockers: Tally.lines(blockers.map(\.text)))
    }

    /// The next one: today until its time has passed, then the next weekday.
    public static func nextDay(now: TimeOfDay, at: TimeOfDay, today: LocalDate) -> LocalDate {
        (0...7).lazy.map { today.adding(days: $0) }.first { !$0.weekday.isWeekend && ($0 != today || now <= at) } ?? today
    }

    /// The first day whose finished tasks belong in the next standup. On Monday morning that is Friday, so the weekend is in it too. Once today's standup is over, it is today.
    public static func since(now: TimeOfDay, at: TimeOfDay, today: LocalDate) -> LocalDate { previousWorkday(before: nextDay(now: now, at: at, today: today)) }

    /// Work tasks, and tasks without a label. One work label is enough. `hidden` are texts you left out, in small letters.
    public static func isWork(_ task: TaskItem, labels: [TaskLabel], hidden: Set<String> = []) -> Bool {
        guard !hidden.contains(task.text.lowercased()) else { return false }
        let own = labels.filter { task.labelIDs.contains($0.id) }
        return own.isEmpty || own.contains(where: \.countsAsWork)
    }
}

/// Joins repeats of the same text: "Water the plants (twice)".
public enum Tally {
    /// With the time they took together: "Fix the login (about 2h)".
    public static func lines(_ tasks: [TaskItem], spent: [UUID: TimeInterval]) -> [String] {
        var time: [String: TimeInterval] = [:]
        for t in tasks { time[t.text, default: 0] += spent[t.id] ?? 0 }
        var seen: Set<String> = []
        let texts = tasks.map(\.text).filter { seen.insert($0).inserted }
        return zip(texts, lines(tasks.map(\.text))).map { text, line in TimeSpent.about(time[text] ?? 0).map { "\(line) (\($0))" } ?? line }
    }

    public static func lines(_ texts: [String]) -> [String] {
        var order: [String] = [], counts: [String: Int] = [:]
        for t in texts { if counts[t] == nil { order.append(t) }; counts[t, default: 0] += 1 }
        return order.map { t in let n = counts[t]!; return n == 1 ? t : n == 2 ? "\(t) (twice)" : "\(t) (\(n) times)" }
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

extension FocusRanker {
    /// Why a task is in the top three.
    public static func reason(_ t: TaskItem, today: LocalDate, now: Date, calendar: Calendar = .current) -> String {
        if let r = t.remindAt, r.timeIntervalSince(now) < 2 * 3600 { return r < now ? "Reminder has passed" : "Reminder at \(TimeOfDay(r, calendar: calendar).clock)" }
        if t.priority == .high { return "High priority" }
        let age = t.originDay.days(until: today)
        return age > 0 ? "\(DayFormat.age(days: age)) old" : t.originDay > today ? "Planned for later" : "Planned for today"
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
        highlights = completed.filter { $0.ruleID == nil && $0.priority == .high }.sorted { $0.doneAt! < $1.doneAt! }.prefix(3).map(\.text)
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

/// One week, counted from the tasks themselves each time it is shown.
public struct WeekReview: Equatable, Sendable {
    public let start: LocalDate, done: Int, finished: [String], leftOver: [String], highlights: [String], byPriority: [Priority: Int]

    public init(start: LocalDate, completed: [TaskItem], leftOver open: [TaskItem], spent: [UUID: TimeInterval] = [:], tracked: TimeInterval = 0) {
        self.tracked = tracked
        let s = WeekSummary(start: start, completed: completed, open: open.count)
        self.start = start; done = s.done; highlights = s.highlights; byPriority = s.byPriority
        finished = Tally.lines(completed, spent: spent); leftOver = Tally.lines(open.map(\.text)); openCount = open.count
    }

    public let openCount: Int
    /// Seconds on the timer that week.
    public let tracked: TimeInterval
    public var isEmpty: Bool { done == 0 && openCount == 0 }
    public var busiest: (priority: Priority, count: Int)? { byPriority.max { ($0.value, $0.key) < ($1.value, $1.key) }.map { ($0.key, $0.value) } }
    public var short: String { "\(done) done" + (openCount == 0 ? "" : ", \(openCount) left over") }

    public func text(today: LocalDate) -> String {
        func part(_ title: String, _ lines: [String]) -> String? { lines.isEmpty ? nil : title + "\n" + lines.map { "• \($0)" }.joined(separator: "\n") }
        return [DayFormat.week(start, today: today), part("\(done) done", finished), part("\(openCount) left over", leftOver)].compactMap { $0 }.joined(separator: "\n\n")
    }

    /// The first day of the week a saved summary is about. Its title starts with the day: "Week of 14–20 Dec".
    public static func start(title: String, created: LocalDate, firstDay: Weekday) -> LocalDate? {
        guard let m = title.firstMatch(of: /\d+/), let day = Int(m.0) else { return nil }
        return (0...62).lazy.map { created.adding(days: -$0) }.first { $0.day == day }?.startOfWeek(firstDay: firstDay)
    }
}
