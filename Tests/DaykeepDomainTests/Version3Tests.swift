import Foundation
import Testing
@testable import DaykeepDomain

@Suite struct Version3Tests {
    let cal: Calendar, today = LocalDate("2026-12-17")! // Thursday
    let now: Date
    init() { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Kolkata")!; cal = c; now = today.at(TimeOfDay(10)!, calendar: c) }
    func parse(_ s: String) -> ParsedInput { QuickParser().parse(s, now: now, calendar: cal) }
    func task(_ s: String, done: Date? = nil, origin: Int = 0, at remind: Date? = nil, rule: UUID? = nil, labels: [UUID] = [], manual: Priority? = nil, parent: UUID? = nil) -> TaskItem {
        TaskItem(cardID: UUID(), parentID: parent, text: s, doneAt: done, priority: manual ?? .mid, priorityIsManual: manual != nil, labelIDs: labels, remindAt: remind, ruleID: rule, originDay: today.adding(days: origin), createdAt: now.addingTimeInterval(-86_400))
    }

    // MARK: Repeats

    @Test(arguments: [("x every 2 weeks", Rule.Frequency.everyWeeks(2, [.thursday])), ("x every other friday", .everyWeeks(2, [.friday])), ("x every 3 days", .everyDays(3)), ("x every other day", .everyDays(2)),
                      ("x every 2 weeks on mon and wed", .everyWeeks(2, [.monday, .wednesday])), ("x every 1 week", .weekly([.thursday])), ("x every 1 day", .daily),
                      ("x last friday of the month", .monthlyWeekday(-1, .friday)), ("x on the first monday of every month", .monthlyWeekday(1, .monday)), ("x every month on the 2nd tuesday", .monthlyWeekday(2, .tuesday)), ("x every month on the last day", .monthly(day: 31)),
                      ("x 3 days after done", .afterDone(days: 3)), ("x a week after it's done", .afterDone(days: 7)), ("x 2 weeks after finished", .afterDone(days: 14))])
    func repeats(_ s: String, _ f: Rule.Frequency) { let p = parse(s); #expect(p.frequency == f && p.text == "x" && p.due == nil && p.delay == nil, "\(s) gave \(p)") }

    @Test(arguments: ["last friday was good", "2 days after the launch", "the first monday meeting", "every other idea", "call 3 people after lunch"]) func ordinaryWordsDontRepeat(_ s: String) { #expect(parse(s).frequency == nil) }

    func days(_ f: Rule.Frequency, from: LocalDate? = nil, _ n: Int = 70) -> [String] {
        let start = RuleEngine.start(f, from: from ?? today), r = Rule(text: "x", frequency: f, start: start)
        return (0..<n).map { today.adding(days: $0) }.filter { RuleEngine.occurs(r, on: $0) }.map(\.description)
    }

    @Test func countedRepeatsFallOnTheRightDays() {
        #expect(days(.everyDays(3), 10) == ["2026-12-17", "2026-12-20", "2026-12-23", "2026-12-26"])
        #expect(days(.everyWeeks(2, [.thursday]), 30) == ["2026-12-17", "2026-12-31", "2027-01-14"])
        #expect(days(.everyWeeks(2, [.monday]), 30) == ["2026-12-21", "2027-01-04"]) // the first Monday counts, though it is next week
        #expect(days(.monthlyWeekday(-1, .friday)) == ["2026-12-25", "2027-01-29"])
        #expect(days(.monthlyWeekday(1, .monday)) == ["2027-01-04", "2027-02-01"])
        #expect(days(.monthlyWeekday(4, .friday), 40) == ["2026-12-25", "2027-01-22"])
        #expect(days(.afterDone(days: 1)).isEmpty)
    }

    @Test func repeatsReadWell() throws {
        #expect(RuleEngine.title(.everyWeeks(2, [.friday])) == "Every 2 weeks on Fri" && RuleEngine.title(.monthlyWeekday(-1, .friday), time: TimeOfDay(9)) == "Last Friday of every month, 9:00 am" && RuleEngine.title(.afterDone(days: 3)) == "3 days after it’s done")
        for f in [Rule.Frequency.everyDays(3), .everyWeeks(2, [.friday]), .monthlyWeekday(-1, .friday), .afterDone(days: 3), .monthly(day: 4)] { #expect(try JSONDecoder().decode(Rule.Frequency.self, from: JSONEncoder().encode(f)) == f) }
    }

    @Test func unfinishedOnesThatWaitAreLeftOver() {
        let a = UUID(), b = UUID()
        #expect(BacklogBuilder.groups([(today.adding(days: -1), task("waits", rule: a)), (today.adding(days: -1), task("missed", rule: b))], today: today, waiting: [a]).flatMap(\.tasks).map(\.text) == ["waits"])
    }

    // MARK: Reminders

    var quiet: AppSettings { var s = AppSettings(); s.morningOn = false; s.eveningOn = false; return s }
    func plan(_ s: AppSettings, _ t: [TaskItem], _ r: [Rule] = []) -> [PlannedNotification] { ReminderPlanner(now: now, calendar: cal, settings: s).plan(reminders: t, rules: r, board: [], backlog: 0) }

    @Test func ignoredRemindersRingAgain() {
        var s = quiet; let soon = task("soon", at: now.addingTimeInterval(60)), rang = task("rang", at: now.addingTimeInterval(-15 * 60))
        #expect(plan(s, [soon, rang]).map(\.title) == ["soon"]) // off at first
        s.ringAgain = true
        #expect(plan(s, [soon]).map { $0.date.timeIntervalSince(now) / 60 } == [1, 11, 21, 31])
        #expect(plan(s, [rang]).map { $0.date.timeIntervalSince(now) / 60 } == [5, 15])
        var seen = rang; seen.keep(at: now); #expect(plan(s, [seen]).isEmpty) // any answer stops it
        let many = (0..<48).map { task("t\($0)", at: now.addingTimeInterval(Double($0 + 1) * 86_400)) }
        let p = plan(s, many); #expect(p.count == 50 && Set(p.map(\.title)).count == 48) // real reminders are never pushed out
        #expect(plan(s, [], [Rule(text: "r", frequency: .everyDays(7), time: TimeOfDay(11), start: today)]).filter { $0.title == "r" }.count == 8)
    }

    @Test func reviewIsOfferedOnItsDay() {
        var s = quiet; #expect(plan(s, []).isEmpty)
        s.reviewDay = .friday; #expect(plan(s, []).map(\.kind) == [.review(today.adding(days: 1))])
        s.reviewDay = .thursday; s.reviewAt = TimeOfDay(9)!; #expect(plan(s, []).map(\.kind) == [.review(today.adding(days: 7))]) // today's has passed
    }

    @Test func settingsFromBefore3KeepWorking() throws {
        let s = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"theme":"dark"}"#.utf8)); #expect(s.theme == .dark && !s.ringAgain && s.reviewDay == nil && s.shortcuts.isEmpty && s.sound == .standard && s.trashDays == 30 && s.archiveDays == 0)
        #expect(try JSONDecoder().decode(AppSettings.self, from: Data(#"{"deleteAfterYears":2}"#.utf8)).archiveDays == 730)
        let strange = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"darkTheme":"neon","theme":"dark"}"#.utf8)); #expect(s.darkTheme == .night && strange.darkTheme == .night && strange.theme == .dark) // a name it doesn't know
        var t = s; t.darkTheme = .plum; t.reviewDay = .sunday; t.sound = .bell; t.shortcuts = ["focus": .quickAdd]; #expect(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(t)) == t)
    }

    @Test func howFarBackLeftOverGoes() {
        func f(_ d: String) -> String { DayFormat.since(LocalDate(d)!, today: today, firstDay: .monday) }
        #expect(f("2026-12-15") == "from Tue 15 Dec" && f("2026-12-13") == "from last week" && f("2026-12-07") == "from last week" && f("2026-12-06") == "from 6 Dec" && f("2025-12-06") == "from 6 Dec 2025")
    }

    // MARK: Commands

    @Test func bulkCommands() {
        func c(_ s: String) -> BulkCommand? { BulkCommand.parse(s, now: now, calendar: cal, labels: ["work"]) }
        let fri = today.adding(days: 1)
        #expect(c("move all @work to friday") == .move(.label("work"), to: fri) && c("Move left over to tomorrow") == .move(.leftOver, to: fri) && c("move backlog to today") == .move(.leftOver, to: today))
        #expect(c("move everything to 24 dec") == .move(.all, to: today.adding(days: 7)) && c("move today to monday") == .move(.day(today), to: today.adding(days: 4)) && c("move all tasks from today to tomorrow") == nil)
        #expect(c("finish today") == .finish(.day(today)) && c("archive done") == .archiveDone)
        for s in ["move the sofa to friday", "move all @nobody to friday", "move all to yesterday", "move all to london", "move", "finish the report"] { #expect(c(s) == nil, "\(s)") }
    }

    // MARK: Templates

    @Test func templates() {
        let t = Template(name: "Release Day", text: "Test the build !h\n  Run it once\n- Check the size\n\nWrite notes tomorrow at 10am")
        #expect(t.command == "release-day" && t.lines.map(\.isStep) == [false, true, true, false] && t.lines[2].text == "Check the size")
        #expect(Template.named("/release-day ", in: [t]) == t && Template.named("/Release Day", in: [t]) == t && Template.named("/rel", in: [t]) == nil && Template.named("release-day", in: [t]) == nil)
        #expect(Template.matching("/", in: [t]) == [t] && Template.matching("/day", in: [t]) == [t] && Template.matching("/x", in: [t]).isEmpty && Template.matching("re", in: [t]).isEmpty)
    }

    @Test func aCardBecomesATemplate() {
        let work = TaskLabel(name: "work", color: .fog), a = task("a", at: today.at(TimeOfDay(16)!, calendar: cal), labels: [work.id], manual: .high), b = task("b", parent: a.id), c = task("c")
        #expect(Template(name: "T", tasks: [a, c, b], labels: [work], lane: nil, calendar: cal).text == "a !h @work at 4pm\n  b\nc")
        #expect(Template(name: "T", tasks: [a], labels: [work], lane: work.id, calendar: cal).text == "a !h at 4pm")
    }

    // MARK: Time

    @Test func timeSpent() {
        #expect(TimeSpent.exact(59) == "0m" && TimeSpent.exact(3900) == "1h 05m" && TimeSpent.exact(7200) == "2h")
        #expect(TimeSpent.about(300) == nil && TimeSpent.about(500) == "about 15m" && TimeSpent.about(7000) == "about 2h")
        let id = UUID(), e = TimeEntry(taskID: id, start: now, end: now.addingTimeInterval(3600))
        #expect(TimeSpent.byTask([e], in: now.addingTimeInterval(1800)..<now.addingTimeInterval(9000), now: now) == [id: 1800] && TimeSpent.byTask([TimeEntry(taskID: id, start: now)], now: now.addingTimeInterval(60)) == [id: 60])
        let a = task("a", done: now), b = task("a", done: now), d = task("d", done: now)
        #expect(Tally.lines([a, b, d], spent: [a.id: 3600, b.id: 1800]) == ["a (twice) (about 1h 30m)", "d"])
    }

    @Test func insightsNeedEnoughToGoOn() throws {
        let home = TaskLabel(name: "home", color: .mint)
        func done(_ ago: Int, late: Int, _ l: [UUID] = []) -> TaskItem { TaskItem(cardID: UUID(), text: "t", doneAt: today.adding(days: -ago).at(TimeOfDay(9)!, calendar: cal), labelIDs: l, originDay: today.adding(days: -ago - late), createdAt: now) }
        func insights(_ t: [TaskItem], _ s: [(labels: [UUID], seconds: TimeInterval)] = []) -> Insights? { Insights(completed: t, spent: s, labels: [home], today: today, calendar: cal) }
        #expect(insights((0..<30).map { done($0 % 7, late: 0) }) == nil && insights((0..<10).map { done($0 * 4, late: 0) }) == nil)
        let i = try #require(insights((0..<20).map { done($0 * 2, late: $0 < 10 ? 2 : 0, $0 < 10 ? [home.id] : []) }, [([home.id], 7200), ([], 30)]))
        #expect(i.slips == [.init(name: "Home", late: 10, all: 10), .init(name: "No label", late: 0, all: 10)] && i.slips[0].percent == 100 && i.wait == 1 && i.count == 20 && i.time.map(\.name) == ["Home"] && i.bestDays.count == 3)
    }

    @Test func spreadsheet() {
        let c = Card(kind: .day, day: today, createdAt: now), gone = Card(kind: .note, trashedAt: now, createdAt: now)
        let t = TaskItem(cardID: c.id, text: "Say \"hi\", then go", priority: .high, originDay: today, createdAt: now), bad = TaskItem(cardID: c.id, text: "=1+1", originDay: today, createdAt: now), hidden = TaskItem(cardID: gone.id, text: "gone", originDay: today, createdAt: now)
        let rows = Spreadsheet.csv(cards: [c, gone], tasks: [t, bad, hidden], labels: [], rules: [], times: [TimeEntry(taskID: t.id, start: now, end: now.addingTimeInterval(600))], now: now, calendar: cal).components(separatedBy: "\r\n")
        #expect(rows.count == 4 && rows[1].hasPrefix("2026-12-17,,\"Say \"\"hi\"\", then go\",,No,,High") && rows[1].hasSuffix(",10") && rows[2].contains(",'=1+1,"))
    }
}
