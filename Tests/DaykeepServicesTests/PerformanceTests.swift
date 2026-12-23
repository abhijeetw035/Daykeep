import DaykeepDomain
import Foundation
import Testing
@testable import DaykeepServices

/// Three years of use: about 1,100 cards and 11,000 tasks.
func threeYears(shiftedBy shift: Int = 0) -> [Change] {
    let words = ["review", "deploy", "invoice", "design", "standup", "groceries", "release", "refactor", "email", "budget", "meeting", "parser"]
    return (0..<1100).flatMap { n -> [Change] in
        let day = today.adding(days: 5 - n + shift), at = day.at(TimeOfDay(9)!, calendar: cal)
        let c = Card(kind: .day, day: day, archived: n > 10, createdAt: at)
        return [.saveCard(c)] + (0..<10).map { i in
            .saveTask(TaskItem(cardID: c.id, text: "\(words[(n + i) % 12]) \(words[(n * 7 + i * 5) % 12]) #\(n * 10 + i)", doneAt: n > 5 && (n * 10 + i) % 200 != 0 ? at : nil, originDay: day, createdAt: at, order: Double(i)))
        }
    }
}

/// Limits are generous, because tests run unoptimised and beside other work. They catch a query that
/// has started reading the whole history, not a few milliseconds.
@Suite(.serialized) struct PerformanceTests {
    func best(_ body: () async throws -> Void) async rethrows -> Double {
        var least = Double.infinity
        for _ in 0..<5 { let t = ContinuousClock.now; try await body(); least = min(least, Double((ContinuousClock.now - t).components.attoseconds) / 1e15 + Double((ContinuousClock.now - t).components.seconds) * 1000) }
        return least
    }

    /// scripts/measure.sh uses this to give the app a large database.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["DAYKEEP_SAMPLE_HOME"] != nil)) func writeSampleHome() async throws {
        let paths = AppPaths(home: URL(filePath: ProcessInfo.processInfo.environment["DAYKEEP_SAMPLE_HOME"]!))
        try FileManager.default.createDirectory(at: paths.support, withIntermediateDirectories: true)
        let repo = try SQLiteRepository(url: paths.database), shift = today.days(until: LocalDate(Date()))
        try await repo.apply(threeYears(shiftedBy: shift)); await repo.close()
    }

    @Test func staysFastWithThreeYearsOfData() async throws {
        let paths = tempHome(); try FileManager.default.createDirectory(at: paths.support, withIntermediateDirectories: true)
        let repo = try SQLiteRepository(url: paths.database); try await repo.apply(threeYears())
        let c = dayCard(); try await repo.apply([.saveCard(c)])
        let open = try await best { let r = try SQLiteRepository(url: paths.database); _ = try await r.board(from: today.adding(days: -3)); _ = try await r.openTasks(before: today); await r.close() }
        let save = try await best { try await repo.apply([.saveTask(item("x", in: c))]) }
        let find = try await best { _ = try await repo.search("deploy budget", limit: 50) }
        print("PERF open+board \(open) ms, save \(save) ms, search \(find) ms")
        #expect(open < 200); #expect(save < 20); #expect(find < 100)
    }
}
