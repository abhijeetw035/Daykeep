import Foundation

/// One stretch of work on a task. `end` is empty while the timer runs.
public struct TimeEntry: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID, taskID: UUID
    public var start: Date, end: Date?
    public init(id: UUID = UUID(), taskID: UUID, start: Date, end: Date? = nil) { self.id = id; self.taskID = taskID; self.start = start; self.end = end }

    public func seconds(now: Date) -> TimeInterval { max(0, (end ?? now).timeIntervalSince(start)) }
}

public enum TimeSpent {
    /// Seconds per task, counting only the part inside `range`.
    public static func byTask(_ entries: [TimeEntry], in range: Range<Date>? = nil, now: Date) -> [UUID: TimeInterval] {
        var out: [UUID: TimeInterval] = [:]
        for e in entries {
            let from = max(e.start, range?.lowerBound ?? e.start), to = min(e.end ?? now, range?.upperBound ?? .distantFuture)
            if to > from { out[e.taskID, default: 0] += to.timeIntervalSince(from) }
        }
        return out
    }

    /// "1h 05m", "25m"
    public static func exact(_ s: TimeInterval) -> String {
        let m = Int(s / 60)
        return m < 60 ? "\(m)m" : "\(m / 60)h" + (m % 60 == 0 ? "" : " \(m % 60 < 10 ? "0" : "")\(m % 60)m")
    }

    /// "about 1h 30m", to the nearest quarter of an hour. `nil` for a few minutes, which isn't worth saying.
    public static func about(_ s: TimeInterval) -> String? {
        let quarters = Int((s / 900).rounded())
        return quarters == 0 ? nil : "about \(exact(Double(quarters) * 900))"
    }
}
