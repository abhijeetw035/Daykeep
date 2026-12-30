import Foundation

public struct ParsedInput: Equatable, Sendable {
    public var text = ""
    public var priority: Priority?
    public var labels: [String] = []
    public var due: LocalDate?
    public var time: TimeOfDay?
    /// "in 30 min"
    public var delay: TimeInterval?
    public var frequency: Rule.Frequency?
    public var blocker = false
    /// The note card it is for: "add test to the Daykeep card".
    public var card: UUID?
    public init() {}

    /// When to remind. A time that has already gone today means tomorrow, unless a day was given.
    public func reminder(now: Date, day: LocalDate?, calendar: Calendar) -> Date? {
        if let delay { return now.addingTimeInterval(delay) }
        guard let time else { return nil }
        let today = LocalDate(now, calendar: calendar), base = due ?? day ?? today, date = base.at(time, calendar: calendar)
        return date <= now && due == nil && base == today ? base.adding(days: 1).at(time, calendar: calendar) : date
    }
}

/// The text still to be read, plus what has been found so far. Rules cut out what they understand.
public struct ParseState {
    public var rest: String
    public var found = ParsedInput()
    public let now: Date, calendar: Calendar
    /// Names of the labels that exist.
    public let labels: [String]
    public var today: LocalDate { LocalDate(now, calendar: calendar) }

    init(_ raw: String, now: Date, calendar: Calendar, labels: [String]) {
        // A space on each side lets every pattern look for " word ".
        rest = " " + raw.replacingOccurrences(of: "\n", with: " ") + " "; self.now = now; self.calendar = calendar; self.labels = labels
    }

    /// The groups of the first match, without changing the text.
    func match(_ pattern: String) -> [String?]? { find(pattern)?.groups }

    /// Finds the first match, removes it from the text and returns its groups.
    mutating func cut(_ pattern: String) -> [String?]? {
        guard let (range, groups) = find(pattern) else { return nil }
        rest.replaceSubrange(range, with: " ")
        return groups
    }

    private func find(_ pattern: String) -> (range: Range<String.Index>, groups: [String?])? {
        guard let regex = PatternCache.shared.regex(pattern),
              let m = regex.firstMatch(in: rest, range: NSRange(rest.startIndex..., in: rest)), let whole = Range(m.range, in: rest) else { return nil }
        return (whole, (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: rest).map { String(rest[$0]) } })
    }
}

/// Patterns run on every key press, so each is compiled once.
private final class PatternCache: @unchecked Sendable {
    static let shared = PatternCache()
    private let lock = NSLock()
    private var cache: [String: NSRegularExpression] = [:]
    func regex(_ pattern: String) -> NSRegularExpression? {
        lock.withLock {
            if let r = cache[pattern] { return r }
            let r = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive)
            cache[pattern] = r
            return r
        }
    }
}

public protocol ParseRule: Sendable {
    func apply(to s: inout ParseState)
}

/// Turns "Call vendor at 4pm !h" into a task. Each kind of phrase is its own rule; to support a new
/// phrase, add a rule instead of editing one.
public struct QuickParser: Sendable {
    /// Order matters: times come last, so "at 8" can tell it is at the end once dates are gone.
    public static let standard: [any ParseRule] = [PriorityRule(), LabelRule(), BlockerRule(), RepeatRule(), DelayRule(), DateRule(), TimeRule()]
    /// Only days: "tomorrow", "next friday", "15 dec".
    public static let dates: [any ParseRule] = [DateRule()]
    let rules: [any ParseRule]
    public init(rules: [any ParseRule] = standard) { self.rules = rules }

    public func parse(_ raw: String, now: Date, calendar: Calendar = .current, labels: [String] = []) -> ParsedInput {
        var s = ParseState(raw, now: now, calendar: calendar, labels: labels)
        for rule in rules { rule.apply(to: &s) }
        // "Tomorrow: call Sam" leaves ": call Sam".
        s.found.text = String(s.rest.split(whereSeparator: \.isWhitespace).joined(separator: " ").drop { ":,; ".contains($0) })
        return s.found
    }
}
