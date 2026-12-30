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
        let s = StandupBuilder.build(completed: [task("a"), task("b"), task("a")], planned: [task("c"), task("d", blocker: true)], blockers: [task("d", blocker: true)])
        #expect(s.text == "Done\n• a (twice)\n• b\n\nNext\n• c\n\nBlockers\n• d" && !s.isEmpty)
        #expect(Standup().isEmpty && Standup().text == "Done\n• Nothing ticked off yet\n\nNext\n• Nothing planned\n\nBlockers\n• None")
        #expect(StandupBuilder.previousWorkday(before: thu.adding(days: 4)) == LocalDate("2026-12-18"))
    }

    @Test func nextStandup() {
        let at = TimeOfDay(9)!, fri = thu.adding(days: 1)
        #expect(StandupBuilder.nextDay(now: TimeOfDay(8)!, at: at, today: thu) == thu && StandupBuilder.nextDay(now: TimeOfDay(10)!, at: at, today: thu) == fri)
        #expect(StandupBuilder.nextDay(now: TimeOfDay(10)!, at: at, today: fri) == thu.adding(days: 4) && StandupBuilder.nextDay(now: TimeOfDay(8)!, at: at, today: thu.adding(days: 2)) == thu.adding(days: 4))
    }

    @Test func doneCountsFromTheLastStandup() {
        let at = TimeOfDay(9, 30)!, early = TimeOfDay(9)!, late = TimeOfDay(10)!, fri = thu.adding(days: 1), sat = thu.adding(days: 2), mon = thu.adding(days: 4), tue = thu.adding(days: 5)
        #expect(StandupBuilder.since(now: early, at: at, today: tue) == mon && StandupBuilder.since(now: late, at: at, today: tue) == tue)
        #expect(StandupBuilder.since(now: early, at: at, today: mon) == fri && StandupBuilder.since(now: at, at: at, today: mon) == fri && StandupBuilder.since(now: late, at: at, today: mon) == mon)
        #expect(StandupBuilder.since(now: late, at: at, today: fri) == fri && StandupBuilder.since(now: late, at: at, today: sat) == fri && StandupBuilder.since(now: early, at: at, today: sat.adding(days: 1)) == fri)
    }

    @Test func tally() { #expect(Tally.lines(["a", "b", "a", "c", "a", "c"]) == ["a (3 times)", "b", "c (twice)"]) }

    @Test func labelsWithAHash() {
        let p = QuickParser()
        #expect(p.parse("mow #home", now: at(thu), calendar: cal, labels: ["home"]).labels == ["home"])
        let r = p.parse("post in #general", now: at(thu), calendar: cal, labels: ["home"]); #expect(r.labels.isEmpty && r.text == "post in #general")
    }

    @Test func reviewedWeekIsFoundFromTheTitle() {
        func start(_ t: String, _ made: String) -> LocalDate? { WeekReview.start(title: t, created: LocalDate(made)!, firstDay: .monday) }
        #expect(start("Week of 14–18 Dec", "2026-12-18") == LocalDate("2026-12-14") && start("Week of 14–20 Dec", "2026-12-21") == LocalDate("2026-12-14") && start("Week of 28 Dec 2026–3 Jan", "2027-01-04") == LocalDate("2026-12-28") && start("Notes", "2026-12-18") == nil)
    }

    @Test func review() {
        let r = WeekReview(start: thu.adding(days: -3), completed: [task("x", done: at(thu)), task("x", done: at(thu)), task("y", done: at(thu), .high)], leftOver: [task("z")])
        #expect(r.short == "3 done, 1 left over" && r.finished == ["x (twice)", "y"] && r.busiest?.priority == .mid && !r.isEmpty)
        #expect(r.text(today: thu) == "14 to 20 December\n\n3 done\n• x (twice)\n• y\n\n1 left over\n• z")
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
        #expect(s.body == "Finished: 3 tasks\nStill open: 2\nBusiest priority: mid (2 done)\n\nHighlights:\n• y")
        #expect(WeekSummary(start: LocalDate("2026-12-14")!, completed: [], open: 0).title(today: thu) == "Week of 14–20 Dec")
    }
}
