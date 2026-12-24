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
        }
    }

    public static func isDue(_ rule: Rule, on day: LocalDate) -> Bool { occurs(rule, on: day) && (rule.lastMade.map { $0 < day } ?? true) }

    /// "every weekday at 10:25am"
    public static func describe(_ frequency: Rule.Frequency, time: TimeOfDay?) -> String {
        let when = switch frequency {
        case .daily: "every day"
        case .weekdays: "every weekday"
        case .weekly(let days): "every " + days.map(\.short).joined(separator: ", ")
        case .monthly(let d): "every month on the \(d)\(suffix(d))"
        }
        return when + (time.map { " at \($0.short)" } ?? "")
    }

    /// "Every Friday, 10:00 am", for lists and task details.
    public static func title(_ frequency: Rule.Frequency, time: TimeOfDay? = nil) -> String {
        let when: String
        if case .weekly(let days) = frequency, days.count == 1 { when = "Every \(days[0].long)" } else { let s = describe(frequency, time: nil); when = s.prefix(1).uppercased() + s.dropFirst() }
        return when + (time.map { ", \($0.clock)" } ?? "")
    }

    /// The next day it falls on, from `day` on.
    public static func next(_ rule: Rule, from day: LocalDate) -> LocalDate? { (0...366).lazy.map { day.adding(days: $0) }.first { isDue(rule, on: $0) } }

    private static func suffix(_ d: Int) -> String {
        if (11...13).contains(d % 100) { return "th" }
        return [1: "st", 2: "nd", 3: "rd"][d % 10] ?? "th"
    }
}
