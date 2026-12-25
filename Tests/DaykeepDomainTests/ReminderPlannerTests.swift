import Foundation
import Testing
@testable import DaykeepDomain

@Suite struct ReminderPlannerTests {
    let cal: Calendar, today = LocalDate("2026-12-17")! // Thursday
    let now: Date
    init() { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Kolkata")!; cal = c; now = today.at(TimeOfDay(10)!, calendar: c) }

    func task(_ text: String, at h: Int, day: Int = 0) -> TaskItem { TaskItem(cardID: UUID(), text: text, remindAt: today.adding(days: day).at(TimeOfDay(h)!, calendar: cal), originDay: today, createdAt: now) }
    func plan(_ s: AppSettings, _ t: [TaskItem] = [], _ r: [Rule] = [], _ b: [CardWithTasks] = [], backlog: Int = 0) -> [PlannedNotification] {
        ReminderPlanner(now: now, calendar: cal, settings: s).plan(reminders: t, rules: r, board: b, backlog: backlog)
    }
    var quiet: AppSettings { var s = AppSettings(); s.morningOn = false; s.eveningOn = false; return s }

    @Test func remindersInOrderAndNeverInThePast() {
        #expect(plan(quiet, [task("late", at: 9), task("b", at: 16), task("a", at: 11)]).map(\.title) == ["a", "b"])
        var off = quiet; off.notifications = false
        #expect(plan(off, [task("a", at: 11)]).isEmpty)
    }

    @Test func atMostFiftySoonestFirst() {
        let p = plan(quiet, (0..<80).map { task("t\($0)", at: 12, day: 80 - $0) })
        #expect(p.count == 50 && p.first?.title == "t79")
    }

    @Test func repeatsRingBeforeTheirTaskExists() {
        let made = Rule(text: "Standup", frequency: .weekdays, time: TimeOfDay(10, 25), start: today, lastMade: today)
        #expect(plan(quiet, [], [made]).map { LocalDate($0.date, calendar: cal).weekday } == [.friday, .monday, .tuesday, .wednesday, .thursday])
    }

    @Test func summaries() throws {
        let c = Card(kind: .day, day: today, createdAt: now), t = Card(kind: .day, day: today.adding(days: 1), createdAt: now)
        let board = [CardWithTasks(c, [TaskItem(cardID: c.id, text: "open", originDay: today, createdAt: now), TaskItem(cardID: c.id, text: "x", doneAt: now, originDay: today, createdAt: now)]),
                     CardWithTasks(t, [TaskItem(cardID: t.id, text: "deploy", priority: .high, originDay: today, createdAt: now)])]
        let p = plan(AppSettings(), [], [], board, backlog: 2)
        #expect(p.first?.body == "1 done, 1 left: open")
        #expect(p.first { $0.kind == .morning(today.adding(days: 1)) }?.body == "1 task, 1 high priority. 3 left over. First: deploy")
        #expect(!p.contains { LocalDate($0.date, calendar: cal).weekday.isWeekend })
        var weekend = AppSettings(); weekend.summaryDays = [.saturday]
        #expect(plan(weekend).allSatisfy { LocalDate($0.date, calendar: cal).weekday == .saturday } && !plan(weekend).isEmpty)
    }

    @Test func idsRoundTrip() {
        for k in [PlannedNotification.Kind.task(UUID()), .rule(UUID(), today), .morning(today), .evening(today), .missed, .again(UUID(), 2), .ruleAgain(UUID(), today, 3), .review(today)] { #expect(PlannedNotification.kind(PlannedNotification.id(k)) == k) }
        #expect(PlannedNotification.kind("junk") == nil)
    }

    @Test func suggestions() {
        func f(_ o: [Int]) -> Rule.Frequency? { RepeatSuggester.frequency(o.map { today.adding(days: $0) }) }
        #expect(f([0, -1, -2]) == .weekdays && f([0, -7, -14]) == .weekly([.thursday]) && f([2, 1, 0]) == .daily)
        #expect(f([0, -1]) == nil && f([0, 0, 0]) == nil && f([0, -20, -41]) == nil)
    }
}
