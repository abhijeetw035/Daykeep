import DaykeepDomain
import Foundation
import Observation

/// "Now" as the app sees it, so tests can stand still.
public protocol Clock: Sendable {
    var now: Date { get }
    var calendar: Calendar { get }
}

public struct SystemClock: Clock {
    public init() {}
    public var now: Date { Date() }
    public var calendar: Calendar { .current }
}

/// A short message at the bottom of the window.
public struct Notice: Equatable, Sendable {
    public let id = UUID()
    public let text: String
    public let canUndo: Bool
    public init(text: String, canUndo: Bool) { self.text = text; self.canUndo = canUndo }
}

/// The one thing views talk to. Actions run one after another: each works out its changes from what is
/// saved, saves them in one transaction, remembers how to undo them, and refreshes what is on screen.
@MainActor @Observable public final class DaykeepStore {
    public internal(set) var today: LocalDate
    public internal(set) var settings = AppSettings()
    public internal(set) var labels: [TaskLabel] = []
    public internal(set) var rules: [Rule] = []
    public internal(set) var board: [CardWithTasks] = []
    public internal(set) var backlog: [BacklogGroup] = []
    public internal(set) var isReady = false
    public var notice: Notice?
    /// Goes up after every change, for views that load their own data.
    public internal(set) var revision = 0

    struct Step { let name: String, changes: [Change] }
    /// Set when a task has been added by hand often enough to repeat.
    public internal(set) var suggestion: RepeatSuggestion?

    /// The standup as you edited it, until the day it was written on is over.
    public internal(set) var standupEdit: String?
    /// The tasks moved last, so the page can show where they went.
    public internal(set) var justMoved: Set<UUID> = []

    var undoStack: [Step] = []
    var redoStack: [Step] = []

    @ObservationIgnored let repository: any TaskRepository
    @ObservationIgnored public let clock: any Clock
    @ObservationIgnored private var queue: Task<Void, Never>?
    /// Set by the app when AI is available. Everything works without it.
    public var ai: AIController?
    @ObservationIgnored var aiTask: Task<Void, Never>?
    @ObservationIgnored var didReload: (@MainActor () -> Void)?
    @ObservationIgnored let parser = QuickParser()

    public init(repository: any TaskRepository, clock: any Clock = SystemClock()) {
        self.repository = repository; self.clock = clock
        today = LocalDate(clock.now, calendar: clock.calendar)
    }

    var now: Date { clock.now }
    public func label(_ id: UUID?) -> TaskLabel? { labels.first { $0.id == id } }

    // MARK: Running actions

    /// Adds work to the queue. `body` sees everything earlier actions saved.
    func enqueue(_ body: @escaping @MainActor () async throws -> Void) {
        let last = queue
        queue = Task { [weak self] in
            await last?.value
            do { try await body() } catch { self?.notice = Notice(text: "That wasn’t saved. \(Self.explain(error))", canUndo: false) }
        }
    }

    /// Waits until nothing is left to save, including work that queued actions add themselves.
    public func settled() async { while let last = queue { await last.value; if last == queue { return } } }

    /// A user action that can be undone. Returning no changes does nothing.
    func act(_ name: String, notice text: String? = nil, tidies: Bool = true, _ make: @escaping @MainActor () async throws -> [Change]) {
        enqueue { [self] in
            var changes = try await make()
            if tidies { changes = try await tidy(changes) }
            guard !changes.isEmpty else { return }
            undoStack.append(Step(name: name, changes: try await repository.apply(changes)))
            if undoStack.count > 100 { undoStack.removeFirst() }
            redoStack = []
            if let text { notice = Notice(text: text, canUndo: true) }
            try await reload()
        }
    }

    public var openToday: Int { board.filter { $0.card.day == today }.reduce(0) { $0 + $1.open.count } }

    public var undoName: String? { undoStack.last?.name }
    public var redoName: String? { redoStack.last?.name }
    public func undo() { step(from: \.undoStack, to: \.redoStack) }
    public func redo() { step(from: \.redoStack, to: \.undoStack) }

    private func step(from: ReferenceWritableKeyPath<DaykeepStore, [Step]>, to: ReferenceWritableKeyPath<DaykeepStore, [Step]>) {
        enqueue { [self] in
            guard let last = self[keyPath: from].last else { return }
            let back = try await repository.apply(last.changes)
            self[keyPath: from].removeLast()
            self[keyPath: to].append(Step(name: last.name, changes: back))
            notice = nil
            try await reload()
        }
    }

    /// A day card with nothing left on it goes away in the same step, so undo brings both back.
    private func tidy(_ changes: [Change]) async throws -> [Change] {
        var cards: [UUID: CardWithTasks] = [:], deleted: Set<UUID> = []
        func load(_ id: UUID) async throws { if cards[id] == nil, let c = try await repository.card(id) { cards[id] = c } }
        for change in changes {
            switch change {
            case .saveCard(let c): try await load(c.id); cards[c.id] = CardWithTasks(c, cards[c.id]?.tasks ?? [])
            case .deleteCard(let id): deleted.insert(id)
            case .saveTask(let t):
                if let old = try await repository.task(t.id) { try await load(old.cardID); cards[old.cardID]?.tasks.removeAll { $0.id == t.id } }
                for id in cards.keys { cards[id]?.tasks.removeAll { $0.id == t.id } }
                try await load(t.cardID); cards[t.cardID]?.tasks.removeAll { $0.id == t.id }; cards[t.cardID]?.tasks.append(t)
            case .deleteTask(let id):
                if let old = try await repository.task(id) { try await load(old.cardID); cards[old.cardID]?.tasks.removeAll { $0.id == id } }
            default: break
            }
        }
        return changes + cards.values.filter { $0.card.kind == .day && $0.tasks.isEmpty && $0.card.hasNoText && $0.card.trashedAt == nil && !deleted.contains($0.id) }.map { .deleteCard($0.id) }
    }

    // MARK: Loading

    /// Past cards stay on the board until they are archived.
    func reload() async throws {
        let days = settings.archiveAfterDays
        let loaded = try await repository.board(from: today.adding(days: days == 0 ? -30 : -days))
        let late = try await repository.openTasks(before: today)
        // Only assign what changed, so SwiftUI only redraws that.
        if loaded != board { board = loaded }
        let groups = BacklogBuilder.groups(late.map { ($0.day, $0.task) }, today: today)
        if groups != backlog { backlog = groups }
        let l = try await repository.labels(); if l != labels { labels = l }
        let r = try await repository.rules(); if r != rules { rules = r }
        revision += 1
        didReload?()
    }

    /// Call once at launch, and again whenever the day may have changed.
    public func start() {
        enqueue { [self] in
            today = LocalDate(clock.now, calendar: clock.calendar)
            if let data = try await repository.value("settings"), let s = try? JSONDecoder().decode(AppSettings.self, from: data) { settings = s }
            standupEdit = try await repository.value("standup").flatMap { try? JSONDecoder().decode(StandupEdit.self, from: $0) }.flatMap { $0.day == today ? $0.text : nil }
            try await repository.apply(try await morningChanges())
            try await reload()
            isReady = true
        }
    }

    /// What happens on its own when a day starts: old finished cards are archived, waiting tasks rise in
    /// priority, and old trash is emptied. Unfinished tasks are not moved.
    func morningChanges() async throws -> [Change] {
        var changes: [Change] = []
        let late = try await repository.openTasks(before: today)
        if settings.escalate {
            let engine = settings.priorityEngine
            for var t in late.map(\.task) where t.ruleID == nil {
                let p = engine.escalated(t, today: today)
                if p != t.priority { t.suggestPriority(p); changes.append(.saveTask(t)) }
            }
        }
        if settings.archiveAfterDays > 0 {
            let limit = today.adding(days: -settings.archiveAfterDays), waiting = Set(late.map(\.task).filter { $0.ruleID == nil }.map(\.cardID))
            let old = try await repository.board(from: LocalDate("0001-01-01")!).filter { !$0.card.pinned && !waiting.contains($0.id) && $0.onlyMissedRepeatsOpen }
            for c in old {
                let finished = c.card.day.map { $0 < limit } ?? (c.tasks.isEmpty ? false : c.tasks.allSatisfy { $0.done && LocalDate($0.doneAt!, calendar: clock.calendar) < limit })
                if finished { var card = c.card; card.archived = true; changes.append(.saveCard(card)) }
            }
        }
        if settings.deleteAfterYears > 0 { changes += try await repository.finishedCards(before: today.adding(days: -365 * settings.deleteAfterYears)).map { .deleteCard($0) } }
        for c in try await repository.trash() where now.timeIntervalSince(c.card.trashedAt!) > 7 * 86_400 { changes.append(.deleteCard(c.id)) }
        return try await changes + repeatChanges() + summaryChanges()
    }

    public static func explain(_ error: any Error) -> String {
        if case StorageError.sqlite(_, let message) = error { return message }
        if case StorageError.notADaykeepFile = error { return "That file isn’t a Daykeep backup." }
        return error.localizedDescription
    }
}
