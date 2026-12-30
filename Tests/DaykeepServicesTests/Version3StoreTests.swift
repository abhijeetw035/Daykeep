import DaykeepDomain
import Foundation
import Testing
@testable import DaykeepServices

@MainActor struct Version3StoreTests {
    let clock = FixedClock(), repo: SQLiteRepository, store: DaykeepStore, center = FakeNotifications(), service: ReminderService
    init() async throws { repo = try SQLiteRepository(url: nil); store = DaykeepStore(repository: repo, clock: clock); service = ReminderService(store: store, center: center); store.start(); store.updateSettings { $0.morningOn = false; $0.eveningOn = false }; await store.settled() }

    func add(_ s: String, on d: LocalDate? = nil) async { store.add(s, on: d); await store.settled() }
    func all() async throws -> [TaskItem] { try await repo.everything().tasks }
    func find(_ s: String) async throws -> TaskItem { try #require(try await all().first { $0.text == s && !$0.done }) }
    func day(_ t: TaskItem) async throws -> LocalDate? { try await repo.card(t.cardID)?.card.day }
    func nextDay(_ n: Int = 1) async { clock.advance(days: n); store.start(); await store.settled() }

    // MARK: After done

    @Test func theNextOneComesWhenThisOneIsDone() async throws {
        await add("water plants 3 days after done at 6pm"); let a = try await find("water plants"); var d = try await day(a); #expect(d == today && store.rules.count == 1)
        await nextDay(2); #expect(store.backlog.flatMap(\.tasks).map(\.text) == ["water plants"]) // it waits, and no second one is made
        store.toggle(a.id); await store.settled()
        let b = try await find("water plants"); d = try await day(b)
        #expect(d == today.adding(days: 5) && b.id != a.id && b.remindAt == today.adding(days: 5).at(TimeOfDay(18)!, calendar: cal))
        store.toggle(a.id); await store.settled(); var open = try await all().filter { !$0.done }; #expect(open.map(\.id) == [a.id]) // unticking takes it back
        store.undo(); store.undo(); await store.settled(); open = try await all().filter { !$0.done }; #expect(open.map(\.id) == [a.id])
        store.deleteTask(a.id); await store.settled(); open = try await all(); #expect(open.count == 1 && open[0].id != a.id) // deleting skips it
    }

    @Test func aLostOneStartsAgain() async throws {
        await add("water 3 days after done"); store.trash(store.board[0].id); await store.settled(); await nextDay(); var t = try await all(); #expect(t.count == 1)
        store.purge([t[0].cardID]); await store.settled(); await nextDay(); t = try await all(); #expect(t.count == 1); let d = try await day(t[0]); #expect(d == store.today)
    }

    @Test func everyTwoWeeksCountsFromTheChange() async throws {
        await add("report every day"); await nextDay(5); var r = store.rules[0]; r.frequency = .everyWeeks(2, [store.today.weekday]); store.saveRule(r); await store.settled()
        #expect(store.rules[0].start == store.today)
        r.time = TimeOfDay(9); store.saveRule(r); await store.settled(); #expect(store.rules[0].start == store.today && store.rules[0].time == TimeOfDay(9)) // a second change keeps the new first day
    }

    // MARK: Notifications

    @Test func snoozeChoicesAndClicking() async throws {
        store.updateSettings { $0.ringAgain = true }; await add("Call at 4pm"); await service.refresh(); let id = center.queue[0].id; #expect(center.queue.count == 4)
        await service.handle(id, .snoozeHour); var t = try await find("Call"); #expect(t.remindAt == clock.now.addingTimeInterval(3600))
        await service.handle("again:\(t.id):1", .snoozeMorning); t = try await find("Call"); #expect(t.remindAt == today.adding(days: 1).at(TimeOfDay(9, 30)!, calendar: cal))
        clock.now = t.remindAt!.addingTimeInterval(60); await service.refresh(); #expect(center.queue.count == 3)
        await service.handle(id, .open); await service.refresh(); #expect(center.queue.isEmpty)
        t = try await find("Call"); #expect(!t.done)
    }

    // MARK: Templates

    @Test func templatesAddInOneStep() async throws {
        store.saveTemplate(Template(name: "Release", text: "Build it !h\n  Run it\nWrite notes tomorrow at 10am\nTell people @work")); await store.settled()
        await add("/release")
        let a = try await find("Build it"), step = try await find("Run it"), notes = try await find("Write notes"), d = try await day(notes)
        #expect(step.parentID == a.id && step.cardID == a.cardID && a.priority == .high && d == today.adding(days: 1) && store.notice?.text == "Added 4 tasks from “Release”")
        store.undo(); await store.settled(); #expect(store.board.isEmpty && store.templates.count == 1)
        await add("/unknown"); let u = try await find("/unknown"); #expect(!u.done) // not a template, so it's just text
        store.deleteTemplate(store.templates[0].id); await store.settled(); #expect(store.templates.isEmpty); store.undo(); await store.settled(); #expect(store.templates.count == 1)
    }

    // MARK: Timer

    @Test func oneTimerAtATimeAndTickingStopsIt() async throws {
        await add("a"); clock.now += 1; await add("b"); let a = try await find("a").id, b = try await find("b").id
        store.startTimer(a); await store.settled(); clock.now += 1800; #expect(store.running?.taskID == a && store.spent(a) == 1800)
        store.startTimer(b); await store.settled(); clock.now += 3600; #expect(store.running?.taskID == b && store.times.count == 2)
        store.toggle(b); await store.settled(); #expect(store.running == nil && store.spent(b) == 3600 && store.spent(a) == 1800)
        let s = await store.standup(); #expect(s.done == ["b (about 1h)"])
        let r = await store.review(of: today.startOfWeek()); #expect(r.tracked == 5400 && r.finished == ["b (about 1h)"])
        store.updateSettings { $0.showsTime = false }; await store.settled(); let quiet = await store.standup(); #expect(quiet.done == ["b"])
        store.setLength(store.times[0].id, minutes: 5); await store.settled(); #expect(store.spent(a) == 300)
        store.undo(); store.undo(); await store.settled(); #expect(store.running?.taskID == b)
    }

    @Test func sleepIsNotCountedUnlessYouSaySo() async throws {
        await add("a"); let a = try await find("a").id
        store.startTimer(a); await store.settled(); clock.now += 600; let slept = clock.now; clock.now += 7200
        store.slept(from: slept); #expect(store.timerGap?.closed == false)
        store.answerGap(count: false); await store.settled(); clock.now += 60; #expect(store.spent(a) == 660 && store.running != nil && store.timerGap == nil)
        store.slept(from: clock.now.addingTimeInterval(-30)); #expect(store.timerGap == nil)
        let again = DaykeepStore(repository: repo, clock: clock); again.start(); await again.settled(); #expect(again.timerGap?.closed == true) // it was still running when Daykeep went away
        again.answerGap(count: false); await again.settled(); #expect(again.running == nil && again.spent(a) == 600)
    }

    // MARK: Standup

    @Test func onlyWorkGoesInStandup() async throws {
        await add("ship it @work"); await add("buy milk @others"); await add("plain"); await add("water plants every day")
        #expect(store.labels.first { $0.name == "others" }?.countsAsWork == false)
        var s = await store.standup(); #expect(Set(s.next) == ["ship it", "plain", "water plants"])
        store.leaveOut(try await find("water plants"), true); await store.settled(); s = await store.standup(); #expect(Set(s.next) == ["ship it", "plain"])
        await nextDay(); s = await store.standup(); #expect(s.next.isEmpty) // tomorrow's repeat stays out too
        store.leaveOut(try await find("water plants"), false); await store.settled(); s = await store.standup(); #expect(s.next == ["water plants"])
    }

    @Test func anOldOthersLabelStopsCountingAsWorkOnce() async throws {
        let old = try SQLiteRepository(url: nil), l = TaskLabel(name: "others", color: .coral), w = TaskLabel(name: "work", color: .fog)
        try await old.apply([.saveLabel(l), .saveLabel(w)]); let s = DaykeepStore(repository: old, clock: clock); s.start(); await s.settled()
        #expect(s.labels.filter(\.countsAsWork).map(\.name) == ["work"])
        var mine = try #require(s.labels.first { $0.name == "others" }); mine.countsAsWork = true; s.updateLabel(mine); s.start(); await s.settled(); #expect(s.labels.filter(\.countsAsWork).count == 2) // your choice stays
    }

    // MARK: Deleting by itself

    @Test func trashKeepsCardsAsLongAsYouChose() async throws {
        await add("a"); store.trash(store.board[0].id); await store.settled()
        await nextDay(29); var t = await store.trashed(); #expect(t.count == 1); await nextDay(2); t = await store.trashed(); #expect(t.isEmpty)
        store.updateSettings { $0.trashDays = 0 }; await add("b"); store.trash(store.board[0].id); await store.settled(); await nextDay(400); t = await store.trashed(); #expect(t.count == 1)
        store.updateSettings { $0.trashDays = 7 }; await store.settled(); await nextDay(); t = await store.trashed(); #expect(t.isEmpty)
    }

    @Test func oldFinishedDaysGoToTrashOnlyWhenAsked() async throws {
        await add("a"); store.toggle(try await find("a").id); await store.settled(); await nextDay(100); var kept = await store.archive(offset: 0); #expect(kept.count == 1) // never, at first
        store.updateSettings { $0.archiveDays = 90 }; await store.settled(); await nextDay(); kept = await store.archive(offset: 0); let t = await store.trashed(); #expect(kept.isEmpty && t.count == 1)
    }

    @Test func theDarkThemeIsKeptAfterARestart() async throws {
        store.updateSettings { $0.darkTheme = .ocean; $0.theme = .light }; await store.settled()
        let again = DaykeepStore(repository: repo, clock: clock); again.start(); await again.settled(); #expect(again.settings.darkTheme == .ocean && again.settings.theme == .light)
    }

    // MARK: Many at once

    @Test func bulkCommands() async throws {
        await add("late", on: today.adding(days: -2)); await add("x @work"); await add("y @work"); await add("z"); await add("daily every day")
        func parse(_ s: String) throws -> BulkCommand { try #require(BulkCommand.parse(s, now: clock.now, calendar: cal, labels: store.labels.map(\.name))) }
        let move = try parse("move all @work to monday"); #expect(store.describe(move).text == "Move 2 tasks to Mon 21 Dec")
        store.run(move); await store.settled(); let x = try await find("x"), d = try await day(x); #expect(d == LocalDate("2026-12-21"))
        store.undo(); await store.settled(); #expect(store.describe(try parse("move everything to tomorrow")).count == 4) // the daily one stays
        store.run(try parse("move left over to today")); await store.settled(); #expect(store.backlog.isEmpty)
        store.run(try parse("finish today")); await store.settled(); #expect(store.openToday == 0 && store.notice?.text == "5 tasks finished")
        store.undo(); await store.settled(); #expect(store.openToday == 5)
        await add("old", on: today.adding(days: -1)); store.toggle(try await find("old").id); await store.settled()
        store.run(.archiveDone); await store.settled(); #expect(store.notice?.text == "1 card archived")
    }

    // MARK: Backups

    /// The same things, in any order.
    func same(_ a: Archive, _ b: Archive) -> Bool {
        func sorted(_ x: Archive) -> Archive { var x = x; x.cards.sort { $0.id.uuidString < $1.id.uuidString }; x.tasks.sort { $0.id.uuidString < $1.id.uuidString }; return x }
        return sorted(a) == sorted(b)
    }

    @Test func restoringIsOneStep() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "daykeep-\(UUID())"), backups = BackupService(folder: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        await add("keep @work"); await add("edited"); store.saveTemplate(Template(name: "T", text: "a")); store.updateSettings { $0.theme = .dark }; await store.settled()
        try await backups.backUp(repo, today: today); let then = try await repo.everything()
        store.rename(try await find("edited").id, "changed"); store.deleteTask(try await find("keep").id); store.deleteLabel(store.labels[0].id); await add("new"); store.deleteTemplate(store.templates[0].id); store.updateSettings { $0.theme = .light }; await store.settled()
        let before = try await repo.everything()
        #expect(backups.all.map(\.isWeekly) == [true, false] && backups.all.allSatisfy { $0.day.days(until: today) < 7 })
        store.restore(try await backups.read(backups.all[1]), from: "today’s backup"); await store.settled()
        let after = try await repo.everything(); #expect(same(after, then) && store.settings.theme == .dark && store.templates.count == 1)
        #expect(Set(after.tasks.map(\.text)) == ["keep", "edited"] && after.labels == then.labels && after.settings == then.settings && after.templates == then.templates)
        store.undo(); await store.settled(); let back = try await repo.everything(); #expect(same(back, before) && store.settings.theme == .light)
    }

    @Test func aBackupForEachOfTheLastDays() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "daykeep-\(UUID())"), backups = BackupService(folder: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        for d in 0..<10 { try await backups.backUp(repo, today: today.adding(days: d)) }
        #expect(backups.all.filter { !$0.isWeekly }.count == 7 && backups.all.filter(\.isWeekly).count == 2)
    }

    @Test func exportsCarryTemplatesAndTime() async throws {
        await add("a"); store.saveTemplate(Template(name: "T", text: "x")); store.startTimer(try await find("a").id); await store.settled(); clock.now += 60; store.stopTimer(); await store.settled()
        let file = try await store.exportData(), other = DaykeepStore(repository: try SQLiteRepository(url: nil), clock: clock); other.start(); other.importData(file); await other.settled()
        #expect(other.templates.map(\.name) == ["T"] && other.times.count == 1); other.importData(file); await other.settled(); #expect(other.templates.count == 1 && other.times.count == 1)
        let csv = String(decoding: try await store.exportSpreadsheet(), as: UTF8.self); #expect(csv.contains(",a,,No,"))
    }
}
