import Foundation

public enum RuleEngine {
    public static func occurs(_ rule: Rule, on day: LocalDate) -> Bool {
        guard day >= rule.start else { return false }
        switch rule.frequency {
        case .daily: return true
        case .weekdays: return !day.weekday.isWeekend
        case .weekly(let days): return days.contains(day.weekday)
        // The 31st falls on the last day of shorter months.
        case .monthly(let d): return day.day == d || (day.isLastOfMonth && d > day.day)
        case .everyDays(let n): return rule.start.days(until: day) % max(n, 1) == 0
        case .everyWeeks(let n, let days): return days.contains(day.weekday) && rule.start.startOfWeek().days(until: day.startOfWeek()) / 7 % max(n, 1) == 0
        case .monthlyWeekday(let n, let w): return day.weekday == w && (n < 0 ? day.day + 7 > LocalDate.daysIn(month: day.month, year: day.year) : (day.day - 1) / 7 + 1 == n)
        case .afterDone: return false
        }
    }

    /// Where counting starts: the first day from `day` on that the repeat can fall on.
    public static func start(_ f: Rule.Frequency, from day: LocalDate) -> LocalDate {
        guard case .everyWeeks(_, let days) = f else { return day }
        return (0..<7).lazy.map { day.adding(days: $0) }.first { days.contains($0.weekday) } ?? day
    }

    public static func isDue(_ rule: Rule, on day: LocalDate) -> Bool { occurs(rule, on: day) && (rule.lastMade.map { $0 < day } ?? true) }

    /// "every weekday at 10:25am"
    public static func describe(_ frequency: Rule.Frequency, time: TimeOfDay?) -> String {
        let when = switch frequency {
        case .daily: "every day"
        case .weekdays: "every weekday"
        case .weekly(let days): "every " + days.map(\.short).joined(separator: ", ")
        case .monthly(let d): d == 31 ? "every month on the last day" : "every month on the \(d)\(suffix(d))"
        case .everyDays(let n): n == 1 ? "every day" : "every \(n) days"
        case .everyWeeks(let n, let days): (n == 1 ? "every week" : "every \(n) weeks") + " on " + days.map(\.short).joined(separator: ", ")
        case .monthlyWeekday(let n, let w): "on the \(ordinal(n)) \(w.long) of every month"
        case .afterDone(let n): n == 1 ? "the day after it’s done" : "\(n) days after it’s done"
        }
        return when + (time.map { " at \($0.short)" } ?? "")
    }

    /// "Every Friday, 10:00 am", for lists and task details.
    public static func title(_ frequency: Rule.Frequency, time: TimeOfDay? = nil) -> String {
        let when: String
        if case .weekly(let days) = frequency, days.count == 1 { when = "Every \(days[0].long)" }
        else if case .monthlyWeekday(let n, let w) = frequency { when = "\(ordinal(n).capitalized) \(w.long) of every month" } else { let s = describe(frequency, time: nil); when = s.prefix(1).uppercased() + s.dropFirst() }
        return when + (time.map { ", \($0.clock)" } ?? "")
    }

    /// The next day it falls on, from `day` on.
    public static func next(_ rule: Rule, from day: LocalDate) -> LocalDate? { (0...366).lazy.map { day.adding(days: $0) }.first { isDue(rule, on: $0) } }

    public static func ordinal(_ n: Int) -> String { n < 0 ? "last" : ["first", "second", "third", "fourth"][min(max(n, 1), 4) - 1] }

    private static func suffix(_ d: Int) -> String {
        if (11...13).contains(d % 100) { return "th" }
        return [1: "st", 2: "nd", 3: "rd"][d % 10] ?? "th"
    }
}
