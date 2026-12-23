import DaykeepDomain
import Foundation
import Testing
@testable import DaykeepServices

/// Point DAYKEEP_V1_SAMPLE at a copy of a real v1 data.json to check that all of it comes over.
@Test(.enabled(if: ProcessInfo.processInfo.environment["DAYKEEP_V1_SAMPLE"] != nil)) func realV1File() async throws {
    let paths = tempHome(); try FileManager.default.createDirectory(at: paths.support, withIntermediateDirectories: true)
    let data = try Data(contentsOf: URL(filePath: ProcessInfo.processInfo.environment["DAYKEEP_V1_SAMPLE"]!)); try data.write(to: paths.support.appending(path: "data.json"))
    let source = try #require(JSONSerialization.jsonObject(with: data) as? [String: [String: Any]]), notes = source.filter { $0.key != "meta" }.values
    let (repo, _) = try await DataStore.open(paths), all = try await repo.everything()
    #expect(all.tasks.count == notes.reduce(0) { $0 + (($1["tasks"] as? [Any])?.count ?? 0) })
    #expect(all.cards.count >= notes.filter { !(($0["tasks"] as? [Any])?.isEmpty ?? true) || !(($0["body"] as? String)?.isEmpty ?? true) }.count)
    #expect(all.rules.count == (source["meta"]?["rules"] as? [Any])?.count ?? 0 && all.labels.count == (source["meta"]?["labels"] as? [Any])?.count ?? 0)
    #expect(all.tasks.filter(\.done).count == notes.flatMap { $0["tasks"] as? [[String: Any]] ?? [] }.filter { $0["done"] as? Bool == true }.count)
}
