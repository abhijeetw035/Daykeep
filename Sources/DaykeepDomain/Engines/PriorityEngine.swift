import Foundation

public struct PriorityKeywords: Equatable, Codable, Sendable {
    public var high: [String], low: [String]
    public init(high: [String], low: [String]) { self.high = high; self.low = low }
    public static let standard = PriorityKeywords(
        high: ["prod", "production", "urgent", "asap", "bug", "blocker", "hotfix", "outage", "incident", "critical", "p0", "p1", "crashing", "crashes", "broken", "is down", "deadline"],
        low: ["refactor", "docs", "documentation", "cleanup", "clean up", "tidy", "someday", "later", "nice to have", "explore", "research", "learn"])
}

/// Decides a priority nobody has set by hand.
public struct PriorityEngine: Sendable {
    let keywords: PriorityKeywords, enabled: Bool
    public init(keywords: PriorityKeywords = .standard, enabled: Bool = true) { self.keywords = keywords; self.enabled = enabled }

    public func priority(for text: String) -> Priority {
        guard enabled else { return .mid }
        if keywords.high.contains(where: { Self.contains(text, phrase: $0) }) { return .high }
        return keywords.low.contains(where: { Self.contains(text, phrase: $0) }) ? .low : .mid
    }

    /// Waiting two days makes a task at least mid, and four days high.
    public func escalated(_ task: TaskItem, today: LocalDate) -> Priority {
        guard !task.priorityIsManual, !task.done else { return task.priority }
        let age = task.originDay.days(until: today)
        return max(task.priority, age >= 4 ? .high : age >= 2 ? .mid : .low)
    }

    /// Whole words only, so "prod" doesn't match "product".
    static func contains(_ text: String, phrase: String) -> Bool {
        let words = { (s: String) in s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init) }
        let hay = words(text), needle = words(phrase)
        guard !needle.isEmpty, hay.count >= needle.count else { return false }
        return (0...(hay.count - needle.count)).contains { Array(hay[$0..<($0 + needle.count)]) == needle }
    }
}
