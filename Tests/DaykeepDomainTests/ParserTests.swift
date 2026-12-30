import Foundation
import Testing
@testable import DaykeepDomain

/// Thursday 17 December 2026, 10:00 in Kolkata.
let calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Kolkata")!; return c }()
let today = LocalDate("2026-12-17")!
let now = today.at(TimeOfDay(10)!, calendar: calendar)

struct Case: CustomTestStringConvertible, Sendable {
    let input: String, text: String, due: String?, time: String?
    init(_ input: String, _ text: String, due: String? = nil, time: String? = nil) { (self.input, self.text, self.due, self.time) = (input, text, due, time) }
    var testDescription: String { input }
}

@Suite struct ParserTests {
    func parse(_ s: String, at time: TimeOfDay = TimeOfDay(10)!) -> ParsedInput { QuickParser().parse(s, now: today.at(time, calendar: calendar), calendar: calendar) }

    static let cases: [Case] = [
        // Every example in the plan
        Case("11.00 AM meet with Sam", "meet with Sam", time: "11:00"), Case("meet at 11.30", "meet", time: "11:30"),
        Case("dinner tonight", "dinner", due: "2026-12-17", time: "20:00"), Case("demo next friday", "demo", due: "2026-12-18"),
        Case("review 15 dec", "review", due: "2026-12-15"), Case("review 10 dec", "review", due: "2026-12-10"),
        Case("fix 10 decimal bug", "fix 10 decimal bug"), Case("look at 3 PRs", "look at 3 PRs"), Case("dinner at 8", "dinner", time: "20:00"),
        Case("sync 2pm-3pm", "sync 2pm-3pm", time: "14:00"),
        // Clock times
        Case("call at 4pm", "call", time: "16:00"), Case("call 4 pm", "call", time: "16:00"), Case("call at 4:30pm", "call", time: "16:30"),
        Case("call 4.30pm", "call", time: "16:30"), Case("call 4.30 p.m.", "call", time: "16:30"), Case("call @5pm", "call", time: "17:00"), Case("call 12am", "call", time: "00:00"),
        Case("call 12pm", "call", time: "12:00"), Case("call 12:30 am", "call", time: "00:30"), Case("call at 17:30", "call", time: "17:30"),
        Case("call 17:30", "call", time: "17:30"), Case("call at 09:15", "call", time: "09:15"), Case("call at 17h", "call", time: "17:00"),
        Case("call 17h30", "call", time: "17:30"), Case("call at 11", "call", time: "11:00"), Case("call at 9", "call", time: "21:00"),
        Case("call at 3", "call", time: "15:00"), Case("call at 3:30", "call", time: "15:30"), Case("call at 12", "call", time: "12:00"),
        Case("lunch at noon", "lunch", time: "12:00"), Case("lunch noon", "lunch", time: "12:00"), Case("deploy at midnight", "deploy", time: "00:00"),
        Case("tea at half past 3", "tea", time: "15:30"), Case("tea quarter past 4pm", "tea", time: "16:15"), Case("tea quarter to 5", "tea", time: "16:45"),
        Case("breakfast at 9", "breakfast", time: "09:00"), Case("evening walk at 7", "evening walk", time: "19:00"), Case("4pm call", "call", time: "16:00"),
        Case("AT 4PM CALL", "CALL", time: "16:00"),
        // Ranges
        Case("sync 2-3pm", "sync 2-3pm", time: "14:00"), Case("sync 11-1pm", "sync 11-1pm", time: "11:00"), Case("sync from 2 to 3pm", "sync from 2 to 3pm", time: "14:00"),
        Case("sync 10:30-11:30", "sync 10:30-11:30", time: "10:30"), Case("sync 9am-10am friday", "sync 9am-10am", due: "2026-12-18", time: "09:00"), Case("read pages 2-3", "read pages 2-3"),
        // Not times
        Case("bump to 2.10", "bump to 2.10"), Case("upgrade node 22", "upgrade node 22"), Case("arrive at 3 gates", "arrive at 3 gates"), Case("Review PR #204", "Review PR #204"),
        Case("pay 13pm", "pay"), Case("ratio 4:3 image", "ratio 4:3 image"), Case("at 99", "", time: nil), Case("look at 25 things", "look at 25 things"), Case("spent 3h on it", "spent 3h on it"),
        // Days
        Case("ship today", "ship", due: "2026-12-17"), Case("ship tomorrow", "ship", due: "2026-12-18"), Case("ship tmrw", "ship", due: "2026-12-18"), Case("ship tommorow", "ship", due: "2026-12-18"), Case("Tommorrow: ship it", "ship it", due: "2026-12-18"), Case("ship day after tomorow", "ship", due: "2026-12-19"), Case("ship the day after tomorrow at 5pm", "ship", due: "2026-12-19", time: "17:00"),
        Case("ship monday", "ship", due: "2026-12-21"), Case("ship on mon", "ship", due: "2026-12-21"), Case("ship by fri", "ship", due: "2026-12-18"),
        Case("ship thursday", "ship", due: "2026-12-17"), Case("ship next thursday", "ship", due: "2026-12-24"), Case("ship this sunday", "ship", due: "2026-12-20"),
        Case("ship next week", "ship", due: "2026-12-24"), Case("ship in 3 days", "ship", due: "2026-12-20"), Case("ship in 2 weeks", "ship", due: "2026-12-31"),
        Case("ship 25 dec", "ship", due: "2026-12-25"), Case("ship 25th december", "ship", due: "2026-12-25"), Case("ship on 3 jan", "ship", due: "2027-01-03"),
        Case("ship 1 march", "ship", due: "2027-03-01"), Case("ship dec 25", "ship", due: "2026-12-25"), Case("ship 5 may 2028", "ship", due: "2028-05-05"),
        Case("ship 31 feb", "ship"), Case("call friday at 9", "call", due: "2026-12-18", time: "09:00"), Case("call friday at 5", "call", due: "2026-12-18", time: "17:00"),
        Case("tomorrow 4pm call Sam", "call Sam", due: "2026-12-18", time: "16:00"), Case("call at 8 tomorrow", "call", due: "2026-12-18", time: "08:00"),
        // Words that only look like days
        Case("sat with the team", "sat with the team"), Case("buy sun cream", "buy sun cream"), Case("may 5 people come", "may 5 people come"), Case("fix 3 marketing pages", "fix 3 marketing pages"),
        Case("read 2 novels", "read 2 novels"), Case("mondays are hard", "mondays are hard"), Case("todays news", "todays news"),
        Case("Don't forget Sam's gift", "Don't forget Sam's gift"), Case("  spaced   out  ", "spaced out"),
    ]

    @Test(arguments: cases) func reads(_ c: Case) {
        let p = parse(c.input)
        #expect(p.text == c.text)
        #expect(p.due?.description == c.due)
        #expect(p.time.map { String(format: "%02d:%02d", $0.hour, $0.minute) } == c.time)
    }

    @Test(arguments: [("a !h", Priority.high), ("a !m", .mid), ("a !low", .low), ("!high a", .high)]) func priority(_ s: String, _ p: Priority) {
        #expect(parse(s).priority == p && parse(s).text == "a")
    }

    @Test func priorityNeedsItsOwnWord() { #expect(parse("wow!high five").priority == nil) }

    @Test func labels() {
        let p = parse("run @Gym @health @gym")
        #expect(p.labels == ["gym", "health"] && p.text == "run")
        #expect(parse("mail sam@home.com").labels.isEmpty)
    }

    @Test(arguments: [("x every day", Rule.Frequency.daily), ("x daily", .daily), ("x every weekday", .weekdays), ("x weekly", .weekly([.thursday])), ("x monthly", .monthly(day: 17)),
                      ("x every month on the 31st", .monthly(day: 31)), ("x every monday", .weekly([.monday])), ("x every mon and wed", .weekly([.monday, .wednesday])),
                      ("x every fri, mon & wed", .weekly([.monday, .wednesday, .friday])),
                      ("x every mon wed fri 6am", .weekly([.monday, .wednesday, .friday])), ("x every mon, wed, and fri", .weekly([.monday, .wednesday, .friday])), ("x every tuesdays", .weekly([.tuesday])), ("x every mon to fri", .weekdays), ("x every mon-fri at 9", .weekdays),
                      ("x alternate tuesdays at 4", .everyWeeks(2, [.tuesday])), ("x on the 1st of every month", .monthly(day: 1))])
    func repeats(_ s: String, _ f: Rule.Frequency) { #expect(parse(s).frequency == f && parse(s).text == "x") }

    @Test func repeatWithTime() {
        #expect(parse("Standup every mon and wed at 9").time == TimeOfDay(9))
        #expect(parse("Standup notes every weekday at 10:25am").time == TimeOfDay(10, 25))
    }

    @Test(arguments: [("x in 30 min", 1800.0), ("x in 2h", 7200), ("x in an hour", 3600), ("x in half an hour", 1800), ("x in 5 minutes", 300)]) func delays(_ s: String, _ seconds: Double) {
        #expect(parse(s).delay == seconds && parse(s).text == "x")
    }

    @Test func blockers() {
        #expect(parse("waiting on Sam for keys").blocker && parse("blocked by infra").blocker)
        #expect(!parse("the waiting room").blocker)
    }

    @Test func reminderRollsToTomorrowOnlyWithoutADay() {
        let late = today.at(TimeOfDay(18)!, calendar: calendar)
        func remind(_ s: String) -> Date? { QuickParser().parse(s, now: late, calendar: calendar).reminder(now: late, day: today, calendar: calendar) }
        #expect(remind("call 4pm") == today.adding(days: 1).at(TimeOfDay(16)!, calendar: calendar))
        #expect(remind("call today 4pm") == today.at(TimeOfDay(16)!, calendar: calendar))
        #expect(remind("call at 8") == today.at(TimeOfDay(20)!, calendar: calendar))
        #expect(remind("call in 30 min") == late.addingTimeInterval(1800))
    }

    @Test func lateDecemberInJanuary() {
        let jan = LocalDate("2027-01-03")!.at(TimeOfDay(10)!, calendar: calendar)
        #expect(QuickParser().parse("review 28 dec", now: jan, calendar: calendar).due == LocalDate("2026-12-28"))
    }
}
