import DaykeepDomain
import Foundation

/// One change to what is stored. A user action is a list of these, saved together.
public enum Change: Equatable, Sendable {
    case saveCard(Card), deleteCard(UUID)
    case saveTask(TaskItem), deleteTask(UUID)
    case saveLabel(TaskLabel), deleteLabel(UUID)
    case saveRule(Rule), deleteRule(UUID)
    case setValue(String, Data?)
}

public struct DatedTask: Equatable, Sendable {
    public let day: LocalDate, task: TaskItem
}

public protocol TaskReading: Sendable {
    /// Tasks finished from `from` up to, but not including, `to`.
    func completed(from: Date, to: Date) async throws -> [TaskItem]
    /// Weekly summaries, newest first.
    func summaries() async throws -> [CardWithTasks]
    /// Cards with this label, or with a task that has it. `hidden` adds archived and trashed ones.
    func cards(label: UUID, hidden: Bool) async throws -> [CardWithTasks]
    /// Cards on the board: notes, pinned cards, and day cards from `day` on.
    func board(from day: LocalDate) async throws -> [CardWithTasks]
    func cards(in days: ClosedRange<LocalDate>) async throws -> [CardWithTasks]
    func card(_ id: UUID) async throws -> CardWithTasks?
    func task(_ id: UUID) async throws -> TaskItem?
    func archive(limit: Int, offset: Int) async throws -> [CardWithTasks]
    /// Archived day cards from before `day` with nothing open on them.
    func finishedCards(before day: LocalDate) async throws -> [UUID]
    func trash() async throws -> [CardWithTasks]
    func openTasks(before day: LocalDate) async throws -> [DatedTask]
    func tasks(rule: UUID) async throws -> [TaskItem]
    func tasks(label: UUID) async throws -> [TaskItem]
    /// Days a task with this text was added to by hand.
    func days(using text: String, since day: LocalDate) async throws -> [LocalDate]
    func withReminders() async throws -> [TaskItem]
    func search(_ text: String, limit: Int) async throws -> [CardWithTasks]
    func labels() async throws -> [TaskLabel]
    func rules() async throws -> [Rule]
    /// All of it, for export.
    func everything() async throws -> Archive
    func value(_ key: String) async throws -> Data?
}

public protocol TaskWriting: Sendable {
    /// Saves everything or nothing, and returns the changes that undo it.
    @discardableResult func apply(_ changes: [Change]) async throws -> [Change]
}

public typealias TaskRepository = TaskReading & TaskWriting
