import Foundation
import Testing
@testable import DaykeepDomain

func task(_ text: String = "t", _ priority: Priority = .mid, origin: LocalDate = today, done: Date? = nil, rule: UUID? = nil, blocker: Bool = false, labels: [UUID] = [], created: Date = now, order: Double = 0) -> TaskItem {
    TaskItem(cardID: UUID(), text: text, doneAt: done, priority: priority, blocker: blocker, labelIDs: labels, ruleID: rule, originDay: origin, createdAt: created, order: order)
}

@Suite struct DateTests {
    @Test func arithmeticMatchesFoundation() {
        var utc = Calendar(identifier: .gregorian); utc.timeZone = .gmt
        for n in stride(from: -20_000, through: 40_000, by: 37) {
            let date = Date(timeIntervalSince1970: Double(n) * 86_400), d = LocalDate(date, calendar: utc)
            #expect(LocalDate("1970-01-01")!.adding(days: n) == d)
            #expect(d.weekday.rawValue == utc.component(.weekday, from: date) - 1)
        }
    }

    @Test func weekStarts() {
        #expect(today.startOfWeek() == LocalDate("2026-12-14") && today.startOfWeek(firstDay: .sunday) == LocalDate("2026-12-13"))
        #expect(LocalDate("2026-12-20")!.startOfWeek() == LocalDate("2026-12-14"))
    }

    @Test func labelsShowTheYearOnlyWhenNeeded() {
        #expect(DayFormat.day(LocalDate("2026-01-01")!, today: today) == "1 Jan" && DayFormat.day(LocalDate("2025-01-01")!, today: today) == "1 Jan 2025")
        #expect(DayFormat.completed(LocalDate("2026-12-15")!.at(TimeOfDay(16, 12)!, calendar: calendar), today: today, calendar: calendar) == "Completed Tue 15 Dec, 4:12pm")
    }

    @Test func movingKeepsTheClockTimeAcrossAClockChange() {
        var ny = Calendar(identifier: .gregorian); ny.timeZone = TimeZone(identifier: "America/New_York")!
        let from = LocalDate("2026-03-07")!, to = LocalDate("2026-03-08")!
        var t = task(); t.remind(at: from.at(TimeOfDay(9)!, calendar: ny), now: now)
        t.move(to: UUID(), from: from, to: to, now: now, calendar: ny)
        #expect(t.remindAt == to.at(TimeOfDay(9)!, calendar: ny))
    }
}

@Suite struct EngineTests {
    @Test(arguments: [("fix prod outage", Priority.high), ("urgent: reply", .high), ("site is down", .high), ("write down notes", .mid), ("crash course", .mid),
                      ("read PR", .mid), ("product roadmap", .mid), ("update docs", .low), ("clean up branches", .low), ("call Sam", .mid)])
    func keywords(_ text: String, _ p: Priority) { #expect(PriorityEngine().priority(for: text) == p) }

    @Test func escalation() {
        let e = PriorityEngine()
        #expect(e.escalated(task(origin: today.adding(days: -1)), today: today) == .mid)
        #expect(e.escalated(task("t", .low, origin: today.adding(days: -2)), today: today) == .mid)
        #expect(e.escalated(task("t", .low, origin: today.adding(days: -4)), today: today) == .high)
        var manual = task(origin: today.adding(days: -9)); manual.setPriority(.low, at: now)
        #expect(e.escalated(manual, today: today) == .low)
    }

    @Test func monthlyOnThe31stUsesTheLastDay() {
        let r = Rule(text: "rent", frequency: .monthly(day: 31), start: LocalDate("2026-01-01")!)
        #expect(["2026-01-31", "2026-02-28", "2026-04-30", "2028-02-29"].allSatisfy { RuleEngine.occurs(r, on: LocalDate($0)!) })
        #expect(!RuleEngine.occurs(r, on: LocalDate("2026-03-30")!) && !RuleEngine.occurs(r, on: LocalDate("2028-02-28")!))
    }

    @Test func rulesMakeOneTaskADay() {
        var r = Rule(text: "x", frequency: .weekdays, start: today)
        #expect(RuleEngine.isDue(r, on: today) && !RuleEngine.isDue(r, on: today.adding(days: 2)) && !RuleEngine.isDue(r, on: today.adding(days: -1)))
        r.lastMade = today
        #expect(!RuleEngine.isDue(r, on: today))
        #expect(RuleEngine.describe(.monthly(day: 22), time: TimeOfDay(9)) == "every month on the 22nd at 9am")
    }

    @Test func backlogGroupsByDayAndSkipsRepeats() {
        let a = today.adding(days: -1), b = today.adding(days: -3)
        let g = BacklogBuilder.groups([(b, task("low", .low)), (a, task("one")), (b, task("high", .high)), (a, task("done", done: now)), (a, task("repeat", rule: UUID())), (today, task("today"))], today: today)
        #expect(g.map(\.day) == [a, b] && g[0].tasks.map(\.text) == ["one"] && g[1].tasks.map(\.text) == ["high", "low"])
    }

    @Test func tones() {
        #expect(CardTone([]) == .plain && CardTone([task(done: now)]) == .done && CardTone([task("a", .low), task("b", .high, done: now)]) == .open(.low))
    }

    @Test func completingKeepsTheTime() {
        var t = task(); t.complete(at: now); #expect(t.done && t.doneAt == now)
        t.reopen(at: now); #expect(!t.done && t.doneAt == nil)
    }
}
