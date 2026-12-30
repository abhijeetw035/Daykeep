import DaykeepDomain
import Foundation
import Testing
@testable import DaykeepServices

/// Made-up standups for a real AI, only when asked for. See `realAI`.
enum StandupSamples {
    static let all: [(name: String, day: String, notes: String)] = [
        ("one done", "Thu", "Done\n• Send the test build\n\nNext\n• Fix the login timeout\n\nBlockers\n• None"),
        ("twelve done", "Thu", "Done\n• PR #310 Invoices\n• PR #312 Invoices export\n• PR #315 Invoices\n• PR #318 Invoices: rounding\n• PR #321 Payments\n• PR #322 Payments: refunds\n• PR #320 Search (understand it)\n• PR #330 Date picker\n• Fix review comments\n• Reply to Leo about the budget\n• Collect notes for the standup by noon\n• Update the changelog\n\nNext\n• Test on staging\n\nBlockers\n• None"),
        ("none done", "Thu", "Next\n• Fix the login timeout\n• Review Maya's PR\n\nBlockers\n• None"),
        ("monday", "Mon", "Done\n• PR #401 Reports\n• PR #402 Reports: filters\n• Write the release notes\n\nNext\n• Ship the release\n\nBlockers\n• None"),
        ("blocked", "Thu", "Done\n• Send the test build\n\nNext\n• Fix the login timeout\n\nBlockers\n• PR #512 Export, waiting for Tom's review"),
        ("looked at", "Thu", "Done\n• PR #320 Search (understand it)\n• Check the new error format\n• Read the API guide\n• Checkout page\n\nNext\n• Start on search filters\n\nBlockers\n• None"),
        ("t1", "Thu", "Done\n• Fix review comments\n\nBlockers\n• None"),
        ("t2", "Thu", "Done\n• Review Maya's PR\n\nBlockers\n• None"),
        ("t3", "Thu", "Done\n• PR #320 Search (understand it)\n\nBlockers\n• None"),
        ("t4", "Thu", "Done\n• Checkout page\n\nBlockers\n• None"),
    ]
}
@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["DAYKEEP_LIVE_STANDUP"] != nil)) func realStandups() async throws {
    let env = ProcessInfo.processInfo.environment, key = try String(contentsOfFile: env["DAYKEEP_LIVE_KEY"]!, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines), only = env["DAYKEEP_LIVE_ONLY"]?.split(separator: ",").map(String.init)
    let r = Recorder(AISetup(service: .groq, key: key, model: env["DAYKEEP_LIVE_MODEL"] ?? "openai/gpt-oss-120b").provider)
    for s in StandupSamples.all where only?.contains(s.name) != false {
        r.said = []
        let t = try #require(try await AIAssistant(provider: r, today: today).standup(StandupBrief(s.notes) { _ in s.day == "Mon" ? "On Friday" : "Yesterday" }))
        print("LIVE [\(s.name)] \(r.said.filter { $0 != "(busy)" }.count) asked, \(t.split(whereSeparator: \.isWhitespace).count) words\n" + t.split(separator: "\n", omittingEmptySubsequences: false).map { "LIVE   \($0)" }.joined(separator: "\n"))
    }
}
