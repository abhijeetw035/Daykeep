import DaykeepDomain
import Foundation
import Testing
@testable import DaykeepServices

@MainActor struct LaneTests {
    let clock = FixedClock(), repo: SQLiteRepository, store: DaykeepStore
    init() async throws { repo = try SQLiteRepository(url: nil); store = DaykeepStore(repository: repo, clock: clock); store.start(); await store.settled() }

    func add(_ s: String, to card: UUID? = nil) async { store.add(s, to: card); await store.settled() }
    /// "general: a b | work: c", for one day.
    func lanes(_ day: LocalDate? = nil) -> String {
        store.board.filter { $0.card.day == day ?? store.today }.map { c in (store.label(c.card.laneLabelID)?.name ?? "general") + ": " + c.tasks.map(\.text).joined(separator: " ") }.sorted().joined(separator: " | ")
    }
    func task(_ s: String) throws -> TaskItem { try #require(store.board.flatMap(\.tasks).first { $0.text == s }) }
    func edit(_ name: String, _ f: (inout TaskLabel) -> Void) async throws { var l = try #require(store.labels.first { $0.name == name }); f(&l); store.updateLabel(l); await store.settled() }

    @Test func eachLabelGetsItsOwnCard() async throws {
        await add("a"); await add("b @work"); await add("c @home"); await add("d @work"); await add("e @work tomorrow")
        #expect(lanes() == "general: a | home: c | work: b d" && lanes(today.adding(days: 1)) == "work: e")
        #expect(store.labels.first { $0.name == "home" }?.countsAsWork == false && store.labels.first { $0.name == "work" }?.countsAsWork == true)
    }

    @Test func keywordsRouteAndLabelsWin() async throws {
        await add("x @home"); await add("y @work"); try await edit("home") { $0.keywords = ["gym"] }
        await add("gym at 6pm"); await add("gym contract @work"); await add("gymnastics")
        #expect(lanes() == "general: gymnastics | home: x gym | work: y gym contract")
        #expect(try task("gym").labelIDs == [store.labels.first { $0.name == "home" }!.id])
    }

    @Test func aLabelCanStayOnTheGeneralCard() async throws {
        await add("x @idea"); try await edit("idea") { $0.hasLane = false }; await add("y @idea"); #expect(lanes() == "general: y | idea: x")
    }

    @Test func typingInsideACardStaysThere() async throws {
        await add("a @work"); let work = store.board[0].id
        await add("b", to: work); await add("c @home", to: work); await add("d tomorrow", to: work)
        #expect(lanes() == "home: c | work: a b" && lanes(today.adding(days: 1)) == "work: d")
    }

    @Test func movingBetweenDaysAndLanes() async throws {
        await add("a @work"); await add("b"); store.move([try task("a").id, try task("b").id], to: today.adding(days: 1)); await store.settled()
        #expect(lanes() == "" && lanes(today.adding(days: 1)) == "general: b | work: a")
        store.moveToLane(try task("a").id, nil); await store.settled()
        #expect(lanes(today.adding(days: 1)) == "general: a b" )
        #expect(try task("a").labelIDs.isEmpty)
        store.undo(); await store.settled(); #expect(lanes(today.adding(days: 1)) == "general: b | work: a")
    }

    @Test func repeatsGoToTheirLane() async throws {
        await add("standup every day @work"); await add("deploy every day @work"); await add("water plants every day")
        clock.advance(days: 1); store.start(); await store.settled()
        #expect(lanes() == "general: water plants | work: standup deploy")
    }

    @Test func deletingALaneJoinsItsCardToGeneral() async throws {
        await add("a"); await add("b @work"); await add("c @work tomorrow"); let before = try await repo.everything()
        store.deleteLabel(store.labels[0].id); await store.settled()
        #expect(lanes() == "general: a b" && lanes(today.adding(days: 1)) == "general: c")
        store.undo(); await store.settled(); let after = try await repo.everything()
        #expect(Set(after.cards.map(\.id)) == Set(before.cards.map(\.id)) && lanes() == "general: a | work: b" && after.tasks.count == 3)
    }

    @Test func standupLeavesOutPersonalLabels() async throws {
        await add("ship @work"); await add("dentist @home"); await add("plain"); await add("both @home @work")
        let s = await store.standup(); #expect(s.text.contains("ship") && s.text.contains("plain") && s.text.contains("both") && !s.text.contains("dentist"))
    }

    @Test func labelsFromVersion2_0StillOpen() throws {
        let old = "{\"id\":\"\(UUID())\",\"name\":\"work\",\"color\":\"fog\",\"countsAsWork\":true,\"keywords\":[],\"order\":1}"
        #expect(try JSONDecoder().decode(TaskLabel.self, from: Data(old.utf8)).hasLane)
    }
}
