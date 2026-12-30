import Foundation

/// One way of deciding which lane a task belongs in. Returns nil to leave it to the next step.
public protocol RouteStep: Sendable {
    func lane(for text: String, labelIDs: [UUID], labels: [TaskLabel]) -> UUID?
}

/// `@work` was typed, or the task already has a label.
public struct LabelStep: RouteStep {
    public init() {}
    public func lane(for text: String, labelIDs: [UUID], labels: [TaskLabel]) -> UUID? {
        labelIDs.first { id in labels.contains { $0.id == id && $0.hasLane } }
    }
}

/// A word in the task is one of a label's keywords.
public struct KeywordStep: RouteStep {
    public init() {}
    /// The label for this text, whether or not it has a card of its own.
    public static func label(for text: String, in labels: [TaskLabel]) -> TaskLabel? { labels.first { $0.keywords.contains { PriorityEngine.contains(text, phrase: $0) } } }
    public func lane(for text: String, labelIDs: [UUID], labels: [TaskLabel]) -> UUID? {
        labels.first { l in l.hasLane && l.keywords.contains { PriorityEngine.contains(text, phrase: $0) } }?.id
    }
}

/// Sends a task to a lane. Steps are asked in order; when none answers, the task goes to General (nil).
public struct Router: Sendable {
    let steps: [any RouteStep]
    public init(steps: [any RouteStep] = [LabelStep(), KeywordStep()]) { self.steps = steps }

    public func lane(for text: String, labelIDs: [UUID], labels: [TaskLabel]) -> UUID? {
        for step in steps { if let lane = step.lane(for: text, labelIDs: labelIDs, labels: labels) { return lane } }
        return nil
    }
}
