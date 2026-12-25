import Foundation

public struct BacklogGroup: Identifiable, Equatable, Sendable {
    public let day: LocalDate
    public let tasks: [TaskItem]
    public var id: LocalDate { day }
}

/// The Backlog card is worked out when it is shown and never stored. Tasks stay on their own day.
public enum BacklogBuilder {
    /// - Parameter tasks: open tasks with the day of the card each one is on.
    public static func groups(_ tasks: [(day: LocalDate, task: TaskItem)], today: LocalDate, waiting: Set<UUID> = []) -> [BacklogGroup] {
        // A missed repeat is just missed; the next one appears on its own day.
        let late = tasks.filter { $0.day < today && !$0.task.done && !$0.task.isMissable(waiting) }
        return Dictionary(grouping: late, by: \.day).map { day, items in
            BacklogGroup(day: day, tasks: items.map(\.task).sorted { ($1.priority, $0.order) < ($0.priority, $1.order) })
        }.sorted { $0.day > $1.day }
    }
}
