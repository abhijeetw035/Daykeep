import Foundation

/// What your finished tasks say, once there are enough of them to mean something.
public struct Insights: Equatable, Sendable {
    public struct Slip: Equatable, Sendable { public let name: String, late: Int, all: Int; public var percent: Int { Int((Double(late) / Double(all) * 100).rounded()) } }
    public static let weeks = 12, leastTasks = 20, leastDays = 28

    /// Labels by the share of tasks finished after the day they were first planned for.
    public let slips: [Slip]
    /// Days from the first planned day to done, on average.
    public let wait: Double
    /// The weekdays most gets finished on, best first.
    public let bestDays: [(day: Weekday, count: Int)]
    public let time: [(name: String, seconds: TimeInterval)]
    public let count: Int

    public static func == (a: Insights, b: Insights) -> Bool { a.slips == b.slips && a.wait == b.wait && a.count == b.count && a.bestDays.map(\.day) == b.bestDays.map(\.day) && a.time.map(\.name) == b.time.map(\.name) && a.time.map(\.seconds) == b.time.map(\.seconds) }

    /// - Parameters:
    ///   - completed: tasks finished in the last twelve weeks. Repeats are left out, because they can't slip.
    ///   - spent: seconds per task over the same weeks, with the labels of each task.
    /// - Returns: `nil` until there are four weeks and twenty tasks to go on.
    public init?(completed: [TaskItem], spent: [(labels: [UUID], seconds: TimeInterval)], labels: [TaskLabel], today: LocalDate, calendar: Calendar) {
        let tasks = completed.filter { $0.ruleID == nil && $0.parentID == nil && $0.doneAt != nil }
        let day = { (t: TaskItem) in LocalDate(t.doneAt!, calendar: calendar) }
        guard tasks.count >= Self.leastTasks, let first = tasks.map(day).min(), first.days(until: today) >= Self.leastDays else { return nil }
        count = tasks.count
        let name = { (ids: [UUID]) in labels.first { ids.contains($0.id) }?.title ?? "No label" }
        slips = Dictionary(grouping: tasks) { name($0.labelIDs) }.filter { $0.value.count >= 3 }
            .map { Slip(name: $0.key, late: $0.value.filter { day($0) > $0.originDay }.count, all: $0.value.count) }.sorted { (Double($1.late) / Double($1.all), $0.name) < (Double($0.late) / Double($0.all), $1.name) }
        wait = Double(tasks.reduce(0) { $0 + max(0, $1.originDay.days(until: day($1))) }) / Double(tasks.count)
        bestDays = Dictionary(grouping: tasks) { day($0).weekday }.map { ($0.key, $0.value.count) }.sorted { ($1.1, $0.0) < ($0.1, $1.0) }.prefix(3).map { (day: $0.0, count: $0.1) }
        var t: [String: TimeInterval] = [:]
        for s in spent where s.seconds >= 60 { t[name(s.labels), default: 0] += s.seconds }
        time = t.map { (name: $0.key, seconds: $0.value) }.sorted { ($1.seconds, $0.name) < ($0.seconds, $1.name) }
    }
}
