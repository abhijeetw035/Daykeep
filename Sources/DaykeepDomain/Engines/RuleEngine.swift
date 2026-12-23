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

    private static func suffix(_ d: Int) -> String {
        if (11...13).contains(d % 100) { return "th" }
        return [1: "st", 2: "nd", 3: "rd"][d % 10] ?? "th"
    }
}
