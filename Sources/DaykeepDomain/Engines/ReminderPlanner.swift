import Foundation

public struct PlannedNotification: Equatable, Sendable, Identifiable {
    public enum Kind: Equatable, Sendable { case task(UUID), rule(UUID, LocalDate), morning(LocalDate), evening(LocalDate), missed, again(UUID, Int), ruleAgain(UUID, LocalDate, Int), review(LocalDate) }

    public let kind: Kind, date: Date, title: String, body: String, sound: ReminderSound
    public init(kind: Kind, date: Date, title: String, body: String, sound: ReminderSound = .standard) { self.kind = kind; self.date = date; self.title = title; self.body = body; self.sound = sound }

    public var id: String { Self.id(kind) }
    public static func id(_ kind: Kind) -> String {
        switch kind {
        case .task(let t): "task:\(t)"
        case .rule(let r, let d): "rule:\(r):\(d)"
        case .morning(let d): "morning:\(d)"
        case .evening(let d): "evening:\(d)"
        case .missed: "missed"
        case .again(let t, let n): "again:\(t):\(n)"
        case .ruleAgain(let r, let d, let n): "ruleagain:\(r):\(d):\(n)"
        case .review(let d): "review:\(d)"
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
        case ("again", 3): if let t = UUID(uuidString: p[1]), let n = Int(p[2]) { return .again(t, n) }
        case ("ruleagain", 4): if let r = UUID(uuidString: p[1]), let d = LocalDate(p[2]), let n = Int(p[3]) { return .ruleAgain(r, d, n) }
        case ("review", 2): return LocalDate(p[1]).map { .review($0) }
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
    /// Minutes after an ignored reminder that it rings again.
    static let again = [10, 20, 30]
    let now: Date, calendar: Calendar, settings: AppSettings
    private var today: LocalDate { LocalDate(now, calendar: calendar) }

    public init(now: Date, calendar: Calendar, settings: AppSettings) { self.now = now; self.calendar = calendar; self.settings = settings }

    /// - Parameters:
    ///   - reminders: open tasks with a reminder.
    ///   - board: cards for today and later, for the summaries.
    public func plan(reminders: [TaskItem], rules: [Rule], board: [CardWithTasks], backlog: Int) -> [PlannedNotification] {
        guard settings.notifications else { return [] }
        var out = reminders.compactMap { t in
            t.done ? nil : t.remindAt.map { PlannedNotification(kind: .task(t.id), date: $0, title: t.text, body: t.blocker ? "Blocked" : "Reminder", sound: settings.sound) }
        }
        // A repeat's task is only made on its day, so its next reminders are queued from the rule.
        for rule in rules {
            guard let time = rule.time else { continue }
            for day in (0...7).map({ today.adding(days: $0) }) where RuleEngine.isDue(rule, on: day) {
                out.append(PlannedNotification(kind: .rule(rule.id, day), date: day.at(time, calendar: calendar), title: rule.text, body: "Repeats \(RuleEngine.describe(rule.frequency, time: nil))", sound: settings.sound))
            }
        }
        for day in (0...7).map({ today.adding(days: $0) }) where settings.summaryDays.contains(day.weekday) {
            if settings.morningOn { out.append(morning(day, rules, board, backlog)) }
            if settings.eveningOn, let e = evening(day, board) { out.append(e) }
        }
        if let d = settings.reviewDay, let day = (0...7).lazy.map({ today.adding(days: $0) }).first(where: { $0.weekday == d && $0.at(settings.reviewAt, calendar: calendar) > now }) {
            out.append(PlannedNotification(kind: .review(day), date: day.at(settings.reviewAt, calendar: calendar), title: "Weekly review", body: "Go through what’s left over, see your week and plan the next one."))
        }
        let queue = out.filter { $0.date > now }.sorted { ($0.date, $0.id) < ($1.date, $1.id) }.prefix(Self.limit)
        guard settings.ringAgain else { return Array(queue) }
        // Extra rings only take places nothing else needs, the nearest reminders first.
        let extra = rings(reminders, queue: Array(queue)).filter { $0.date > now }.sorted { ($0.date, $0.id) < ($1.date, $1.id) }.prefix(Self.limit - queue.count)
        return (queue + extra).sorted { ($0.date, $0.id) < ($1.date, $1.id) }
    }

    /// More rings for reminders to come, and for ones that rang and were ignored. Touching the task in any way stops them.
    private func rings(_ tasks: [TaskItem], queue: [PlannedNotification]) -> [PlannedNotification] {
        func more(_ title: String, _ date: Date, _ kind: (Int) -> PlannedNotification.Kind) -> [PlannedNotification] {
            Self.again.enumerated().map { i, m in PlannedNotification(kind: kind(i + 1), date: date.addingTimeInterval(Double(m) * 60), title: title, body: "Reminder from \(TimeOfDay(date, calendar: calendar).short)", sound: settings.sound) }
        }
        let known = tasks.filter { !$0.done && $0.touchedAt <= $0.remindAt ?? .distantPast }.flatMap { t in more(t.text, t.remindAt!) { .again(t.id, $0) } }
        return known + queue.flatMap { p -> [PlannedNotification] in
            guard case .rule(let r, let d) = p.kind else { return [] }
            return more(p.title, p.date) { .ruleAgain(r, d, $0) }
        }
    }

    private func morning(_ day: LocalDate, _ rules: [Rule], _ board: [CardWithTasks], _ backlog: Int) -> PlannedNotification {
        let open = board.filter { $0.card.day == day }.flatMap(\.open), repeats = rules.filter { RuleEngine.isDue($0, on: day) }.count
        // What is still open today will be left over by then.
        let late = backlog + board.filter { ($0.card.day.map { $0 >= today && $0 < day }) ?? false }.flatMap(\.open).filter { $0.ruleID == nil }.count
        let count = open.count + repeats, high = open.filter { $0.priority == .high }.count
        var parts = [count == 0 ? "Nothing planned yet" : "\(count) task\(count == 1 ? "" : "s")" + (high > 0 ? ", \(high) high priority" : "")]
        if late > 0 { parts.append("\(late) left over") }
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
