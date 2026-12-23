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
