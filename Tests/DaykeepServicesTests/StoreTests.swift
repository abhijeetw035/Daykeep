import DaykeepDomain
import Foundation
import Testing
@testable import DaykeepServices

final class FixedClock: Clock, @unchecked Sendable {
    var now = DaykeepServicesTests.now
    let calendar = cal
    func advance(days: Int) { now = calendar.date(byAdding: .day, value: days, to: now)! }
}

@MainActor struct StoreTests {
    let clock = FixedClock(), repo: SQLiteRepository, store: DaykeepStore

    init() async throws {
        repo = try SQLiteRepository(url: nil); store = DaykeepStore(repository: repo, clock: clock)
        store.start(); await store.settled()
    }

    func add(_ s: String, on day: LocalDate? = nil) async { store.add(s, on: day); await store.settled() }
    func find(_ text: String) async throws -> TaskItem { try #require(try await repo.everything().tasks.first { $0.text == text }) }
    func dayOf(_ t: TaskItem) async throws -> LocalDate? { try await repo.card(t.cardID)?.card.day }

    @Test func addingUsesTheParser() async throws {
        await add("Fix prod bug tomorrow at 4pm @work"); await add("Plain")
        let t = try await find("Fix prod bug"), day = try await dayOf(t)
        #expect(day == today.adding(days: 1) && t.priority == .high && t.remindAt == today.adding(days: 1).at(TimeOfDay(16)!, calendar: cal) && store.labels.map(\.name) == ["work"])
        #expect(store.notice?.text == "Added to Tomorrow")
        let s = BoardSections(store.board, today: store.today)
        #expect(s.today.count == 1 && s.upcoming.count == 1)
    }

    @Test func lateTasks() async throws {
        await add("early at 8am"); await add("call at 4pm"); await add("standup every day at 8am"); let early = try await find("early"), day = store.today
        store.setReminder(early.id, at: day.at(TimeOfDay(0, 1)!, calendar: cal)); await store.settled()
        let t = try await find("early"), call = try await find("call"); #expect(store.isLate(t, on: day) && !store.isLate(call, on: day) && !store.isLate(t, on: day.adding(days: -1)))
        store.snooze(t.id, until: day.at(TimeOfDay(23, 30)!, calendar: cal)); await store.settled(); let later = try await find("early"), sameDay = try await dayOf(later); #expect(!store.isLate(later, on: day) && sameDay == day)
        store.snooze(t.id, until: day.adding(days: 1).at(TimeOfDay(9, 30)!, calendar: cal)); await store.settled(); let moved = try await find("early"), next = try await dayOf(moved)
        #expect(next == day.adding(days: 1) && moved.remindAt == day.adding(days: 1).at(TimeOfDay(9, 30)!, calendar: cal))
        store.undo(); await store.settled(); let back = try await dayOf(try await find("early")); #expect(back == day)
    }

    @Test func skippingTodayKeepsTheRepeat() async throws {
        await add("standup every day at 11:55pm"); let t = try await find("standup"); store.skipToday(t.id); await store.settled(); #expect(store.board.isEmpty && store.rules.count == 1)
        store.start(); await store.settled(); #expect(store.board.isEmpty) // not made again today
        clock.advance(days: 1); store.start(); await store.settled(); #expect(store.board.flatMap(\.tasks).map(\.text) == ["standup"])
    }

    @Test func theBoardIsDaysNotesAndEarlier() async throws {
        await add("a"); await add("b", on: today.adding(days: 2)); await add("c", on: today.adding(days: 1)); store.toggle(try await find("a").id); let n = store.newNote(); store.setText(n, title: "N", body: ""); await store.settled()
        store.setPinned(store.board.first { $0.card.day == today }!.id, true); await store.settled()
        var s = BoardSections(store.board, today: today); #expect(s.today.count == 1 && s.pinned.isEmpty && s.upcoming.map(\.card.day) == [today.adding(days: 1), today.adding(days: 2)] && s.others.map(\.id) == [n] && s.earlier.isEmpty)
        store.setPinned(s.today[0].id, false); await store.settled(); s = BoardSections(store.board, today: today.adding(days: 1)); #expect(s.earlier.count == 1 && s.today.count == 1 && s.upcoming.count == 1)
    }

    @Test func quickAddsKeepTheirOrder() async throws {
        for i in 0..<20 { store.add("task \(i)") }
        await store.settled()
        #expect(store.board.count == 1 && store.board[0].tasks.map(\.text) == (0..<20).map { "task \($0)" })
    }

    @Test func unfinishedTasksStayAndShowInTheBacklog() async throws {
        await add("late"); await add("finished"); store.toggle(try await find("finished").id); await store.settled()
        clock.advance(days: 2); store.start(); await store.settled()
        let t = try await find("late"), day = try await dayOf(t)
        #expect(day == today && store.backlog.map(\.day) == [today] && store.backlog[0].tasks.map(\.text) == ["late"])
        store.toggle(t.id); await store.settled()
        let after = try await dayOf(try await find("late"))
        #expect(store.backlog.isEmpty && after == today)
    }

    @Test func movingFromTheBacklogKeepsItsAge() async throws {
        await add("late"); clock.advance(days: 3); store.start(); await store.settled()
        store.move([try await find("late").id], to: store.today); await store.settled()
        let t = try await find("late"), day = try await dayOf(t)
        #expect(day == store.today && t.originDay == today && store.backlog.isEmpty)
        let cards = try await repo.everything().cards
        #expect(cards.count == 1) // the emptied card is gone
        store.undo(); await store.settled()
        #expect(store.backlog.count == 1)
    }

    @Test func emptyDayCardsGoAwayAndUndoBringsThemBack() async throws {
        await add("only"); store.deleteTask(try await find("only").id); await store.settled()
        #expect(store.board.isEmpty)
        store.undo(); await store.settled(); #expect(store.board.first?.tasks.count == 1)
        store.redo(); await store.settled(); #expect(store.board.isEmpty)
    }

    @Test func oldTasksRiseAndOldCardsAreArchived() async throws {
        await add("tidy desk"); await add("done one", on: today.adding(days: 1)); store.toggle(try await find("done one").id); await store.settled()
        clock.advance(days: 5); store.start(); await store.settled()
        let p = try await find("tidy desk").priority, archived = await store.archive(offset: 0)
        #expect(p == .high && archived.map { $0.tasks[0].text } == ["done one"])
    }

    @Test func oldCardsAreDeletedOnlyWhenAsked() async throws {
        await add("old"); store.toggle(try await find("old").id); await store.settled()
        clock.advance(days: 5); store.start(); await store.settled(); clock.advance(days: 400); store.start(); await store.settled()
        var n = await store.archive(offset: 0).count; #expect(n == 1)
        store.updateSettings { $0.archiveDays = 365 }; store.start(); await store.settled()
        n = await store.archive(offset: 0).count; #expect(n == 0)
    }

    @Test func reorder() async throws {
        for s in ["a", "b", "c"] { await add(s) }
        store.reorder(try await find("c").id, before: try await find("a").id); await store.settled()
        #expect(store.board[0].tasks.map(\.text) == ["c", "a", "b"])
        let n = store.newNote(), m = store.newNote(); store.setText(n, title: "N", body: ""); store.setText(m, title: "M", body: ""); await store.settled()
        store.reorderCard(n, before: m); await store.settled()
        #expect(store.board.filter { $0.card.kind == .note }.map(\.card.title) == ["N", "M"])
    }

    @Test func emptyNotesAreDiscarded() async throws {
        let n = store.newNote(); store.discardIfEmpty(n); await store.settled()
        #expect(store.board.isEmpty && store.undoName == nil)
    }

    @Test func aPastDateGoesToTheBacklog() async throws {
        await add("review 10 dec")
        #expect(store.backlog.first?.day == LocalDate("2026-12-10") && store.notice?.text == "10 Dec has passed, so it’s in Left over")
    }
}
