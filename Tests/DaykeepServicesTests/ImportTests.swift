import DaykeepDomain
import Foundation
import Testing
@testable import DaykeepServices

@MainActor struct ImportTests {
    let repo: SQLiteRepository, store: DaykeepStore
    init() async throws { repo = try SQLiteRepository(url: nil); store = DaykeepStore(repository: repo, clock: FixedClock()); store.start(); await store.settled() }

    @Test func importAddsOnlyWhatIsMissing() async throws {
        store.add("mine"); store.add("other @work"); await store.settled()
        let file = try await store.exportData(), mine = try #require(store.board[0].tasks.first)
        store.rename(mine.id, "mine, edited"); store.deleteTask(store.board[0].tasks[1].id); await store.settled()
        store.importData(file); await store.settled()
        #expect(store.board[0].tasks.map(\.text) == ["mine, edited", "other"] && store.notice?.text == "Added 0 cards, 1 tasks and 0 labels")
        store.importData(file); await store.settled(); #expect(store.notice?.text == "Everything in that file is already here")
        store.undo(); await store.settled(); #expect(store.board[0].tasks.count == 1)
    }

    @Test func aWrongFileChangesNothing() async throws {
        store.importData(Data("{\"a\":1}".utf8)); await store.settled()
        #expect(store.notice?.text.contains("isn’t a Daykeep backup") == true && store.board.isEmpty)
    }

    @Test func aBigImportIsQuick() async throws {
        let big = try SQLiteRepository(url: nil); try await big.apply(threeYears()); let data = try await big.everything().json(), t = ContinuousClock.now
        store.importData(data); await store.settled()
        let n = try await repo.everything().tasks.count
        #expect(n == 11_000 && ContinuousClock.now - t < .seconds(20))
    }

    @Test func settingsSurvive() throws {
        var s = AppSettings(); s.quickAdd = nil; s.theme = .dark; s.weekStart = .sunday; s.summaryDays = [.sunday]
        #expect(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s)) == s)
        #expect(try JSONDecoder().decode(AppSettings.self, from: Data("{\"theme\":\"dark\"}".utf8)).quickAdd == .quickAdd)
        #expect(Hotkey.quickAdd.name == "⌥⇧Space" && Hotkey.quickAdd.isUsable && !Hotkey(keyCode: 0, modifiers: Hotkey.shift, key: "A").isUsable)
    }
}
