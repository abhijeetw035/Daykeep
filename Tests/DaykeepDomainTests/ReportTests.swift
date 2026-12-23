import Foundation
import Testing
@testable import DaykeepDomain

@Suite struct ReportTests {
    let cal: Calendar, thu = LocalDate("2026-12-17")!
    init() { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Kolkata")!; cal = c }
    func at(_ d: LocalDate, _ h: Int = 10) -> Date { d.at(TimeOfDay(h)!, calendar: cal) }
    func task(_ s: String, done: Date? = nil, _ p: Priority = .mid, blocker: Bool = false, origin: Int = 0) -> TaskItem {
        TaskItem(cardID: UUID(), text: s, doneAt: done, priority: p, blocker: blocker, originDay: thu.adding(days: origin), createdAt: at(thu.adding(days: origin)))
    }

    @Test func standup() {
        let text = StandupBuilder.text(completed: [task("a", done: at(thu.adding(days: -1))), task("b", done: at(thu))], planned: [task("c"), task("d", blocker: true)], blockers: [task("d", blocker: true)], today: thu, calendar: cal)
        #expect(text == "Yesterday\n• a\n\nToday\n• b (done)\n• c\n\nBlockers\n• d")
        let mon = thu.adding(days: 4)
        #expect(StandupBuilder.previousWorkday(before: mon) == LocalDate("2026-12-18"))
        #expect(StandupBuilder.text(completed: [], planned: [], blockers: [], today: mon, calendar: cal) == "Since Fri\n• Nothing ticked off\n\nToday\n• Planning the day\n\nBlockers\n• None")
    }

    @Test func focus() {
        let t = [task("low", .low), task("high", .high), task("old mid", origin: -9), task("blocked", .high, blocker: true), task("mid")]
        #expect(FocusRanker.top(t, today: thu, now: at(thu)).map(\.text) == ["old mid", "high", "mid"])
    }

    @Test func stale() {
        var kept = task("kept", origin: -20); kept.keep(at: at(thu))
        var later = task("later", origin: -20); later.snoozeStale(until: at(thu.adding(days: 1)))
        #expect(StaleFinder.stale([task("old", origin: -8), task("new", origin: -6), kept, later], now: at(thu)).map(\.text) == ["old"])
    }

    @Test func weekSummary() {
        let s = WeekSummary(start: LocalDate("2026-12-28")!, completed: [task("x", done: at(thu)), task("y", done: at(thu), .high), task("z", done: at(thu))], open: 2)
        #expect(s.title(today: LocalDate("2027-01-04")!) == "Week of 28 Dec 2026–3 Jan")
        #expect(s.body == "Finished: 3 tasks\nStill open: 2\nBusiest priority: mid (2 done)\n\nHighlights:\n• y\n• x\n• z")
        #expect(WeekSummary(start: LocalDate("2026-12-14")!, completed: [], open: 0).title(today: thu) == "Week of 14–20 Dec")
    }
}
