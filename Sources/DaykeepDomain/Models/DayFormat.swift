import Foundation

/// Every place that shows a day or a time goes through here, so they all read the same.
public enum DayFormat {
    public static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    /// "17 Dec", with the year when it isn't this year.
    public static func day(_ d: LocalDate, today: LocalDate) -> String {
        "\(d.day) \(months[d.month - 1])" + (d.year == today.year ? "" : " \(d.year)")
    }

    /// "Today", "Tomorrow", "Fri 19 Dec"
    public static func relative(_ d: LocalDate, today: LocalDate) -> String {
        switch today.days(until: d) {
        case 0: "Today"
        case 1: "Tomorrow"
        case -1: "Yesterday"
        default: "\(d.weekday.short) \(day(d, today: today))"
        }
    }

    public static let longMonths = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]

    /// "21 to 27 December", "30 November to 6 December"
    public static func week(_ start: LocalDate, today: LocalDate) -> String {
        let end = start.adding(days: 6), year = end.year == today.year ? "" : " \(end.year)"
        return "\(start.day)\(start.month == end.month ? "" : " \(longMonths[start.month - 1])") to \(end.day) \(longMonths[end.month - 1])\(year)"
    }

    /// "Thu 24 Dec"
    public static func full(_ d: LocalDate, today: LocalDate) -> String { "\(d.weekday.short) \(day(d, today: today))" }

    /// How far back something goes: "from Wed 23 Dec", "from last week", "from 3 Dec".
    public static func since(_ d: LocalDate, today: LocalDate, firstDay: Weekday) -> String {
        switch d.startOfWeek(firstDay: firstDay).days(until: today.startOfWeek(firstDay: firstDay)) / 7 {
        case ...0: "from \(full(d, today: today))"
        case 1: "from last week"
        default: "from \(day(d, today: today))"
        }
    }

    /// "Today, 4:00 pm"
    public static func scheduled(_ date: Date, today: LocalDate, calendar: Calendar = .current) -> String {
        "\(relative(LocalDate(date, calendar: calendar), today: today)), \(TimeOfDay(date, calendar: calendar).clock)"
    }

    /// "Today, 4pm"
    public static func moment(_ date: Date, today: LocalDate, calendar: Calendar = .current) -> String {
        "\(relative(LocalDate(date, calendar: calendar), today: today)), \(TimeOfDay(date, calendar: calendar).short)"
    }

    /// "Completed Tue 16 Dec, 4:12pm"
    public static func completed(_ date: Date, today: LocalDate, calendar: Calendar = .current) -> String {
        "Completed \(moment(date, today: today, calendar: calendar))"
    }

    public static func age(days: Int) -> String { days == 1 ? "1 day" : "\(days) days" }
}
