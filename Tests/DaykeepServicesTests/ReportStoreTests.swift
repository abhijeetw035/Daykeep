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
        await nextDay(4); #expect(store.stale.map(\.text) == ["b"])
    }

    @Test func standupUsesRealDays() async throws {
        store.toggle(try await add("shipped")); await store.settled(); await nextDay(1); _ = try await add("next up")
        let s = await store.standup(); #expect(s.hasPrefix("Yesterday\n• shipped\n\nToday\n• next up"))
    }
}
