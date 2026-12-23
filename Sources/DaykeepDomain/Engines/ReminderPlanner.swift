import Foundation

public struct PlannedNotification: Equatable, Sendable, Identifiable {
    public enum Kind: Equatable, Sendable { case task(UUID), rule(UUID, LocalDate), morning(LocalDate), evening(LocalDate), missed }

    public let kind: Kind, date: Date, title: String, body: String
    public init(kind: Kind, date: Date, title: String, body: String) { self.kind = kind; self.date = date; self.title = title; self.body = body }

    public var id: String { Self.id(kind) }
    public static func id(_ kind: Kind) -> String {
        switch kind {
        case .task(let t): "task:\(t)"
        case .rule(let r, let d): "rule:\(r):\(d)"
        case .morning(let d): "morning:\(d)"
        case .evening(let d): "evening:\(d)"
        case .missed: "missed"
        }
    }

    public static func kind(_ id: String) -> Kind? {
        let p = id.split(separator: ":").map(String.init)
        switch (p.first, p.count) {
        case ("task", 2): return UUID(uuidString: p[1]).map { .task($0) }
        case ("rule", 3): if let r = UUID(uuidString: p[1]), let d = LocalDate(p[2]) { return .rule(r, d) }
        case ("morning", 2): return LocalDate(p[1]).map { .morning($0) }
        case ("evening", 2): return LocalDate(p[1]).map { .evening($0) }
        case ("missed", _): return .missed
        default: break
        }
        return nil
    }
}

/// Decides what macOS should be asked to show, and when. It is handed over ahead of time, so it
/// arrives even when Daykeep is closed.
public struct ReminderPlanner: Sendable {
    /// macOS may limit how many notifications wait at once. The queue is topped up on every change.
    public static let limit = 50
    let now: Date, calendar: Calendar, settings: AppSettings
    private var today: LocalDate { LocalDate(now, calendar: calendar) }

    public init(now: Date, calendar: Calendar, settings: AppSettings) { self.now = now; self.calendar = calendar; self.settings = settings }

    /// - Parameters:
    ///   - reminders: open tasks with a reminder.
    ///   - board: cards for today and later, for the summaries.
    public func plan(reminders: [TaskItem], rules: [Rule], board: [CardWithTasks], backlog: Int) -> [PlannedNotification] {
        guard settings.notifications else { return [] }
        var out = reminders.compactMap { t in
            t.done ? nil : t.remindAt.map { PlannedNotification(kind: .task(t.id), date: $0, title: t.text, body: t.blocker ? "Blocked" : "Reminder") }
        }
        // A repeat's task is only made on its day, so its next reminders are queued from the rule.
        for rule in rules {
            guard let time = rule.time else { continue }
            for day in (0...7).map({ today.adding(days: $0) }) where RuleEngine.isDue(rule, on: day) {
                out.append(PlannedNotification(kind: .rule(rule.id, day), date: day.at(time, calendar: calendar), title: rule.text, body: "Repeats \(RuleEngine.describe(rule.frequency, time: nil))"))
            }
        }
        for day in (0...7).map({ today.adding(days: $0) }) where settings.summaryDays.contains(day.weekday) {
            if settings.morningOn { out.append(morning(day, rules, board, backlog)) }
            if settings.eveningOn, let e = evening(day, board) { out.append(e) }
        }
        return Array(out.filter { $0.date > now }.sorted { ($0.date, $0.id) < ($1.date, $1.id) }.prefix(Self.limit))
    }

    private func morning(_ day: LocalDate, _ rules: [Rule], _ board: [CardWithTasks], _ backlog: Int) -> PlannedNotification {
        let open = board.filter { $0.card.day == day }.flatMap(\.open), repeats = rules.filter { RuleEngine.isDue($0, on: day) }.count
        // What is still open today will be in the Backlog by then.
        let late = backlog + board.filter { ($0.card.day.map { $0 >= today && $0 < day }) ?? false }.flatMap(\.open).filter { $0.ruleID == nil }.count
        let count = open.count + repeats, high = open.filter { $0.priority == .high }.count
        var parts = [count == 0 ? "Nothing planned yet" : "\(count) task\(count == 1 ? "" : "s")" + (high > 0 ? ", \(high) high priority" : "")]
        if late > 0 { parts.append("\(late) in the Backlog") }
        if let top = open.max(by: { $0.priority < $1.priority }) { parts.append("First: \(top.text)") }
        return PlannedNotification(kind: .morning(day), date: day.at(settings.morningAt, calendar: calendar), title: "Good morning", body: parts.joined(separator: ". "))
    }

    private func evening(_ day: LocalDate, _ board: [CardWithTasks]) -> PlannedNotification? {
        let date = day.at(settings.eveningAt, calendar: calendar)
        guard day == today else { return PlannedNotification(kind: .evening(day), date: date, title: "End of day", body: "See what’s done and what’s left.") }
        let tasks = board.filter { $0.card.day == day }.flatMap(\.tasks), left = tasks.filter { !$0.done }
        guard !tasks.isEmpty else { return nil }
        let body = left.isEmpty ? "All \(tasks.count) done. Nice work." : "\(tasks.count - left.count) done, \(left.count) left: \(left.prefix(3).map(\.text).joined(separator: ", "))"
        return PlannedNotification(kind: .evening(day), date: date, title: "End of day", body: body)
    }
}

/// Notices when the same task keeps being added by hand.
public enum RepeatSuggester {
    /// - Parameter days: different days the task was added on.
    public static func frequency(_ days: [LocalDate]) -> Rule.Frequency? {
        let days = Set(days).sorted()
        guard days.count >= 3 else { return nil }
        let weekdays = Set(days.map(\.weekday))
        if weekdays.count == 1 { return .weekly([days[0].weekday]) }
        // Three times spread over months isn't a daily habit.
        guard days[days.count - 3].days(until: days[days.count - 1]) <= 7 else { return nil }
        return weekdays.contains(where: \.isWeekend) ? .daily : .weekdays
    }
}
