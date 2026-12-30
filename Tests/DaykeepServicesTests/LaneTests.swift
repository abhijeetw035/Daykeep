import DaykeepDomain
import Foundation
import Testing
@testable import DaykeepServices

@MainActor struct LaneTests {
    let clock = FixedClock(), repo: SQLiteRepository, store: DaykeepStore
    init() async throws { repo = try SQLiteRepository(url: nil); store = DaykeepStore(repository: repo, clock: clock); store.start(); await store.settled() }

    func add(_ s: String, to card: UUID? = nil) async { store.add(s, to: card); await store.settled() }
    /// Labels with a card of their own each day, which is off unless you turn it on.
    func own(_ names: String...) async { for n in names { store.updateLabel(TaskLabel(name: n, color: .fog, countsAsWork: !TaskLabel.looksPersonal(n), hasLane: true)) }; await store.settled() }
    /// "general: a b | work: c", for one day.
    func lanes(_ day: LocalDate? = nil) -> String {
        store.board.filter { $0.card.day == day ?? store.today }.map { c in (store.label(c.card.laneLabelID)?.name ?? "general") + ": " + c.tasks.map(\.text).joined(separator: " ") }.sorted().joined(separator: " | ")
    }
    func task(_ s: String) throws -> TaskItem { try #require(store.board.flatMap(\.tasks).first { $0.text == s }) }
    func edit(_ name: String, _ f: (inout TaskLabel) -> Void) async throws { var l = try #require(store.labels.first { $0.name == name }); f(&l); store.updateLabel(l); await store.settled() }

    @Test func eachLabelGetsItsOwnCard() async throws {
        await own("work", "home"); await add("a"); await add("b @work"); await add("c @home"); await add("d @work"); await add("e @work tomorrow")
        #expect(lanes() == "general: a | home: c | work: b d" && lanes(today.adding(days: 1)) == "work: e")
        #expect(store.labels.first { $0.name == "home" }?.countsAsWork == false && store.labels.first { $0.name == "work" }?.countsAsWork == true)
    }

    @Test func keywordsRouteAndLabelsWin() async throws {
        await own("home", "work"); await add("x @home"); await add("y @work"); try await edit("home") { $0.keywords = ["gym"] }
        await add("gym at 6pm"); await add("gym contract @work"); await add("gymnastics")
        #expect(lanes() == "general: gymnastics | home: x gym | work: y gym contract")
        #expect(try task("gym").labelIDs == [store.labels.first { $0.name == "home" }!.id])
    }

    @Test func aDayIsOneCardUnlessALabelAsksForItsOwn() async throws {
        await add("a"); await add("b @work"); await add("c @home"); try await edit("home") { $0.keywords = ["gym"] }; await add("gym at 6pm")
        let home = try #require(store.labels.first { $0.name == "home" }); #expect(try lanes() == "general: a b c gym" && task("gym").labelIDs == [home.id])
        store.moveToLane(try task("a").id, home.id); await store.settled(); #expect(try lanes() == "general: a b c gym" && task("a").labelIDs == [home.id])
    }

    @Test func turningItOffJoinsTheCards() async throws {
        await own("work"); await add("a"); await add("b @work"); await add("c @work tomorrow"); #expect(lanes() == "general: a | work: b"); let before = try await repo.everything()
        try await edit("work") { $0.hasLane = false }; #expect(try lanes() == "general: a b" && lanes(today.adding(days: 1)) == "general: c" && task("c").labelIDs.count == 1)
        store.undo(); await store.settled(); let after = try await repo.everything(); #expect(lanes() == "general: a | work: b" && Set(after.cards.map(\.id)) == Set(before.cards.map(\.id)))
    }

    /// Someone who updates from 3.x, with a card for each label.
    @Test func updatingJoinsTheCardsOnce() async throws {
        await own("work", "home"); await add("a @work"); await add("b @home"); await add("late @work"); await add("c @work tomorrow"); let old = try #require(store.board.first { $0.tasks.contains { $0.text == "a" } })
        store.setText(old.id, title: "", body: "A note"); await store.settled(); try await repo.apply([.setValue("oneCardADay", nil)])
        let all = try await repo.everything(); store.start(); await store.settled()
        #expect(lanes() == "general: a b late"); #expect(lanes(today.adding(days: 1)) == "general: c" && store.labels.allSatisfy { !$0.hasLane })
        let now = try await repo.everything(); #expect(Set(now.tasks.map(\.id)) == Set(all.tasks.map(\.id)) && now.tasks.allSatisfy { $0.labelIDs.count == 1 } && store.board.contains { $0.card.body == "A note" })
        try await edit("work") { $0.hasLane = true }; store.start(); await store.settled(); #expect(store.labels.first { $0.name == "work" }?.hasLane == true) // your own choice stays
    }

    /// Yesterday had two cards, and opening it showed only one of them.
    @Test func pastDaysAreOneCardToo() async throws {
        await own("work"); await add("a"); await add("b @work"); store.toggle(try task("a").id); store.toggle(try task("b").id); await store.settled(); #expect(lanes() == "general: a | work: b")
        clock.advance(days: 1); try await edit("work") { $0.hasLane = false }
        // As the first builds of 4.0 left it: split on a past day.
        try await repo.apply([.setValue("oneCardADay", Data("done".utf8))]); store.start(); await store.settled()
        let day = today, now = try await repo.everything(), b = try #require(now.tasks.first { $0.text == "b" })
        #expect(lanes(day) == "general: a b" && b.done && b.labelIDs.count == 1 && now.cards.filter { $0.day == day }.count == 1)
    }

    @Test func typingInsideACardStaysThere() async throws {
        await own("work", "home"); await add("a @work"); let work = store.board[0].id
        await add("b", to: work); await add("c @home", to: work); await add("d tomorrow", to: work)
        #expect(lanes() == "home: c | work: a b" && lanes(today.adding(days: 1)) == "work: d")
    }

    @Test func movingBetweenDaysAndLanes() async throws {
        await own("work"); await add("a @work"); await add("b"); store.move([try task("a").id, try task("b").id], to: today.adding(days: 1)); await store.settled()
        #expect(lanes() == "" && lanes(today.adding(days: 1)) == "general: b | work: a")
        store.moveToLane(try task("a").id, nil); await store.settled()
        #expect(lanes(today.adding(days: 1)) == "general: a b" )
        #expect(try task("a").labelIDs.isEmpty)
        store.undo(); await store.settled(); #expect(lanes(today.adding(days: 1)) == "general: b | work: a")
    }

    @Test func repeatsGoToTheirLane() async throws {
        await own("work"); await add("standup every day @work"); await add("deploy every day @work"); await add("water plants every day")
        clock.advance(days: 1); store.start(); await store.settled()
        #expect(lanes() == "general: water plants | work: standup deploy")
    }

    @Test func deletingALaneJoinsItsCardToGeneral() async throws {
        await own("work"); await add("a"); await add("b @work"); await add("c @work tomorrow"); let before = try await repo.everything()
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
