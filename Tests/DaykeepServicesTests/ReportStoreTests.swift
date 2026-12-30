import DaykeepDomain
import Foundation
import Testing
@testable import DaykeepServices

@MainActor struct ReportStoreTests {
    let clock = FixedClock(), repo: SQLiteRepository, store: DaykeepStore
    init() async throws { repo = try SQLiteRepository(url: nil); store = DaykeepStore(repository: repo, clock: clock); store.start(); await store.settled() }

    func add(_ s: String, on d: LocalDate? = nil) async throws -> UUID { store.add(s, on: d); await store.settled(); return try #require(try await repo.everything().tasks.max { $0.order < $1.order }).id }
    func nextDay(_ n: Int) async { clock.advance(days: n); store.start(); await store.settled() }

    @Test func aWeekEndsWithOneSummaryIncludingItsWeekend() async throws {
        await nextDay(3) // Sunday
        store.toggle(try await add("done on sunday")); _ = try await add("left"); await store.settled()
        await nextDay(1); await nextDay(0); await nextDay(1)
        let all = await store.summaries()
        #expect(all.map(\.card.title) == ["Week of 14–20 Dec"] && all[0].card.body.hasPrefix("Finished: 1 task\nStill open: 1"))
        #expect(!store.board.contains { $0.card.kind == .summary })
        await nextDay(7); let later = await store.summaries(); #expect(later.count == 1) // a quiet week gets none
    }

    @Test func weekShowsSevenDays() async throws {
        let monday = LocalDate("2026-12-14")!
        _ = try await add("sat", on: monday.adding(days: 5)); _ = try await add("sun", on: monday.adding(days: 6)); _ = try await add("next", on: monday.adding(days: 7))
        let w = await store.week(from: monday); #expect(w.cards.flatMap(\.tasks).map(\.text) == ["sat", "sun"] && w.summary.open == 2)
    }

    @Test func deletingALabelRemovesItEverywhereAndUndoRestoresIt() async throws {
        _ = try await add("a @work"); _ = try await add("b every day @work"); let l = store.labels[0].id
        store.toggleLabel(l, onCard: store.board[0].id); await store.settled()
        let before = try await repo.everything()
        store.deleteLabel(l); await store.settled()
        let gone = try await repo.everything()
        #expect(gone.labels.isEmpty && gone.tasks.allSatisfy { $0.labelIDs.isEmpty } && gone.rules.allSatisfy { $0.labelIDs.isEmpty } && gone.cards.allSatisfy { $0.labelIDs.isEmpty })
        store.undo(); await store.settled(); let back = try await repo.everything(); #expect(back == before)
    }

    @Test func labelsKeepUniqueNames() async throws {
        store.addLabel("Work"); store.addLabel("home"); await store.settled()
        var home = store.labels[1]; home.name = "@WORK"; store.updateLabel(home); await store.settled()
        #expect(store.labels.map(\.name) == ["work", "home"] && store.notice?.text == "There’s already a label called work")
    }

    @Test func staleTasksCanBeKeptOrHidden() async throws {
        let a = try await add("a"); _ = try await add("b"); await nextDay(8); #expect(store.stale.count == 2)
        store.keep(a); await store.settled(); #expect(store.stale.map(\.text) == ["b"])
        store.snoozeStale(); await store.settled(); #expect(store.stale.isEmpty)
        await nextDay(6); #expect(store.stale.isEmpty); await nextDay(2); #expect(store.stale.map(\.text).contains("b"))
    }

    @Test func standupUsesRealDays() async throws {
        store.updateSettings { $0.standupAt = TimeOfDay(23)! } // still to come
        store.toggle(try await add("shipped")); await store.settled(); await nextDay(1); _ = try await add("next up")
        let s = await store.standup(); #expect(s.done == ["shipped"] && s.next == ["next up"])
    }

    /// Goes to a time on a day in the same week or the next.
    func go(_ day: String, _ h: Int, _ m: Int = 0) async { clock.now = LocalDate(day)!.at(TimeOfDay(h, m)!, calendar: clock.calendar); store.start(); await store.settled() }
    func finish(_ s: String) async throws { store.toggle(try await add(s)); await store.settled() }

    @Test func afterTodaysStandupDoneIsOnlyToday() async throws {
        store.updateSettings { $0.standupAt = TimeOfDay(9, 30)! }
        await go("2026-12-21", 15); try await finish("ship build"); await go("2026-12-22", 9); try await finish("fix login")
        #expect(await store.standup().done == ["ship build", "fix login"])
        // The time passes while Daykeep is open.
        clock.now = LocalDate("2026-12-22")!.at(TimeOfDay(9, 31)!, calendar: clock.calendar); let tick = store.lateTick; await store.timePassed()
        #expect(store.standupNow?.done == ["fix login"] && store.lateTick == tick + 1)
        try await finish("write notes"); #expect(store.standupNow?.done == ["fix login", "write notes"])
        await go("2026-12-23", 9); #expect(await store.standup().done == ["fix login", "write notes"])
    }

    @Test func mondayShowsFridayAndTheWeekend() async throws {
        store.updateSettings { $0.standupAt = TimeOfDay(9, 30)! }
        await go("2026-12-17", 15); try await finish("older work"); await go("2026-12-18", 15); try await finish("send invoice")
        await go("2026-12-19", 12); try await finish("read guide"); await go("2026-12-20", 12); try await finish("sort files")
        #expect(await store.standup().done == ["send invoice", "read guide", "sort files"])
        await go("2026-12-21", 9); #expect(await store.standup().done == ["send invoice", "read guide", "sort files"])
        await go("2026-12-21", 10); try await finish("ship build"); #expect(await store.standup().done == ["ship build"])
    }

    @Test func anEditedStandupLastsForTheDay() async throws {
        store.editStandup("mine"); await store.settled()
        let again = DaykeepStore(repository: repo, clock: clock); again.start(); await again.settled(); #expect(again.standupEdit == "mine")
        await nextDay(1); #expect(store.standupEdit == nil)
    }

    @Test func aWeekWithTwoSummariesShowsOnce() async throws {
        store.toggle(try await add("late one")); await store.settled()
        let made = clock.now
        try await repo.apply(["Week of 14–18 Dec", "Week of 14–20 Dec"].map { .saveCard(Card(kind: .summary, title: $0, body: "Finished: 0 tasks", createdAt: made)) })
        let weeks = await store.reviewedWeeks(); #expect(weeks.map(\.start) == [LocalDate("2026-12-14")!] && weeks[0].cards.count == 2)
        let r = await store.review(of: LocalDate("2026-12-14")!); #expect(r.done == 1 && r.finished == ["late one"]) // counted now, not from the saved text
        store.deleteSummaries(weeks[0].cards.map(\.id)); await store.settled()
        let left = await store.reviewedWeeks(); #expect(left.isEmpty)
        store.undo(); await store.settled(); let back = await store.reviewedWeeks(); #expect(back.count == 1)
    }

    @Test func stepsAndMovingBetweenCards() async throws {
        let a = try await add("a"), b = store.insert("b", after: a, asStep: true); await store.settled()
        #expect(store.board[0].tasks.first { $0.id == b }?.parentID == a)
        store.setStep(b, false); await store.settled(); #expect(store.board[0].tasks.first { $0.id == b }?.parentID == nil)
        store.setStep(b, true); await store.settled(); #expect(store.board[0].tasks.first { $0.id == b }?.parentID == a)
        let note = store.newNote(); store.setText(note, title: "List", body: ""); store.moveToCard(a, note); await store.settled()
        #expect(Set(store.board.first { $0.id == note }?.tasks.map(\.text) ?? []) == ["a", "b"]) // steps go along
        store.setDay(note, store.today); await store.settled(); store.add("c"); await store.settled()
        #expect(store.board.first { $0.id == note }?.tasks.contains { $0.text == "c" } == false) // still its own card
    }
}
