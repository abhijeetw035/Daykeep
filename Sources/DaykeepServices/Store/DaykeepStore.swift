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
    /// That is AI's wording, not your own notes.
    public internal(set) var standupSpoken = false
    /// The tasks moved last, so the page can show where they went.
    public internal(set) var justMoved: Set<UUID> = []

    public internal(set) var templates: [Template] = []
    /// Tasks you left out of Standup, by their text, so a repeat stays out too.
    public internal(set) var standupHidden: Set<String> = []
    /// Time spent on tasks, oldest first. The last one has no end while the timer runs.
    public internal(set) var times: [TimeEntry] = []
    /// Set when the timer ran while the Mac slept or Daykeep was closed, until you say whether that counts.
    public internal(set) var timerGap: TimerGap?

    var undoStack: [Step] = []
    var redoStack: [Step] = []

    @ObservationIgnored let repository: any TaskRepository
    @ObservationIgnored public let clock: any Clock
    @ObservationIgnored private var queue: Task<Void, Never>?
    /// Set by the app when AI is available. Everything works without it.
    public var ai: AIController?
    @ObservationIgnored private var didStart = false
    @ObservationIgnored var aiTask: Task<Void, Never>?
    @ObservationIgnored var lateTask: Task<Void, Never>?
    /// Goes up when a task becomes late.
    public internal(set) var lateTick = 0
    /// The standup as it is now. `nil` until it has been worked out for the first time.
    public internal(set) var standupNow: Standup?
    /// The last change added a task, which takes a little longer to open up than one leaving.
    @ObservationIgnored public internal(set) var addedLast = false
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
            try await settingsMayHaveChanged(changes)
            if undoStack.count > 100 { undoStack.removeFirst() }
            redoStack = []
            if let text { notice = Notice(text: text, canUndo: true) }
            try await reload()
        }
    }

    /// Several actions as one step, for when each has to see what the one before it saved. One undo takes them all back.
    func together(_ name: String, notice text: @escaping @MainActor (Int) -> String?, _ parts: [@MainActor () async throws -> [Change]]) {
        enqueue { [self] in
            var back: [[Change]] = []
            @MainActor func finish() async throws {
                guard !back.isEmpty else { return }
                undoStack.append(Step(name: name, changes: back.reversed().flatMap { $0 })); redoStack = []
                if let t = text(back.count) { notice = Notice(text: t, canUndo: true) }
                try await reload()
            }
            do { for part in parts { let c = try await tidy(try await part()); if !c.isEmpty { back.append(try await repository.apply(c)) } } }
            catch { try await finish(); throw error } // what did get saved can still be undone
            try await finish()
        }
    }

    private func loadStandupEdit() async throws {
        let edit = try await repository.value("standup").flatMap { try? JSONDecoder().decode(StandupEdit.self, from: $0) }.flatMap { $0.day == today ? $0 : nil }
        standupEdit = edit?.text; standupSpoken = edit?.spoken == true
    }

    private func settingsMayHaveChanged(_ changes: [Change]) async throws {
        if changes.contains(where: { if case .setValue("standup", _) = $0 { true } else { false } }) { try await loadStandupEdit() }
        guard changes.contains(where: { if case .setValue("settings", _) = $0 { true } else { false } }) else { return }
        settings = try await repository.value("settings").flatMap { try? JSONDecoder().decode(AppSettings.self, from: $0) } ?? AppSettings()
    }

    /// Repeats whose next task comes only when the last one is done.
    public var waiting: Set<UUID> { Set(rules.filter(\.waitsForDone).map(\.id)) }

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
            try await settingsMayHaveChanged(last.changes)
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
        // Loaded first and assigned together, so the page changes once and nothing follows a moment later.
        let loaded = try await repository.board(from: today.adding(days: days == 0 ? -30 : -days)), late = try await repository.openTasks(before: today)
        let r = try await repository.rules(), l = try await repository.labels(), hidden = Set(try await saved("standupHidden") as [String])
        let made: [Template] = try await saved("templates"), t: [TimeEntry] = try await saved("times")
        let finished = isReady && settings.showsStandup ? try await repository.completed(from: standupStart, to: .distantFuture) : nil
        // Only assign what changed, so SwiftUI only redraws that.
        addedLast = loaded.reduce(0) { $0 + $1.tasks.count } > board.reduce(0) { $0 + $1.tasks.count }
        if loaded != board { board = loaded }
        if r != rules { rules = r }
        let groups = BacklogBuilder.groups(late.map { ($0.day, $0.task) }, today: today, waiting: waiting)
        if groups != backlog { backlog = groups }
        if l != labels { labels = l }
        if hidden != standupHidden { standupHidden = hidden }
        if made != templates { templates = made }
        if t != times { times = t }
        if let finished { let s = standup(finished: finished); if s != standupNow { standupNow = s } }
        revision += 1
        watchLate()
        didReload?()
    }

    /// Call once at launch, and again whenever the day may have changed.
    public func start() {
        enqueue { [self] in
            today = LocalDate(clock.now, calendar: clock.calendar)
            if let data = try await repository.value("settings"), let s = try? JSONDecoder().decode(AppSettings.self, from: data) { settings = s }
            try await loadStandupEdit()
            try await repository.apply(try await oneCardADay())
            try await repository.apply(try await morningChanges())
            try await reload()
            isReady = true
            // The Board doesn't wait for the first one.
            if standupNow == nil { Task { [weak self] in if let s = await self?.standup(), self?.standupNow == nil { self?.standupNow = s } } }
            // Quitting stops the timer, so one still running means Daykeep or the Mac went down.
            if !didStart, let r = running, timerGap == nil { timerGap = TimerGap(entry: r.id, from: r.start, closed: true) }
            didStart = true
        }
    }

    func saved<T: Decodable>(_ key: String) async throws -> [T] { try await repository.value(key).flatMap { try? JSONDecoder().decode([T].self, from: $0) } ?? [] }

    /// What happens on its own when a day starts: old finished cards are archived, waiting tasks rise in
    /// priority, and old trash is emptied. Unfinished tasks are not moved.
    func morningChanges() async throws -> [Change] {
        var changes: [Change] = []
        let late = try await repository.openTasks(before: today), waiting = Set(try await repository.rules().filter(\.waitsForDone).map(\.id))
        if settings.escalate {
            let engine = settings.priorityEngine
            for var t in late.map(\.task) where t.ruleID == nil {
                let p = engine.escalated(t, today: today)
                if p != t.priority { t.suggestPriority(p); changes.append(.saveTask(t)) }
            }
        }
        if settings.archiveAfterDays > 0 {
            let limit = today.adding(days: -settings.archiveAfterDays), needed = Set(late.map(\.task).filter { !$0.isMissable(waiting) }.map(\.cardID))
            let old = try await repository.board(from: LocalDate("0001-01-01")!).filter { !$0.card.pinned && !needed.contains($0.id) && $0.onlyMissedRepeatsOpen(waiting: waiting) }
            for c in old {
                let finished = c.card.day.map { $0 < limit } ?? (c.tasks.isEmpty ? false : c.tasks.allSatisfy { $0.done && LocalDate($0.doneAt!, calendar: clock.calendar) < limit })
                if finished { var card = c.card; card.archived = true; changes.append(.saveCard(card)) }
            }
        }
        if settings.archiveDays > 0 {
            for id in try await repository.finishedCards(before: today.adding(days: -settings.archiveDays)) { if var c = try await repository.card(id)?.card, c.trashedAt == nil { c.trashedAt = now; changes.append(.saveCard(c)) } }
        }
        if settings.trashDays > 0 { for c in try await repository.trash() where now.timeIntervalSince(c.card.trashedAt!) > Double(settings.trashDays) * 86_400 { changes.append(.deleteCard(c.id)) } }
        if try await repository.value("personalLabels") == nil {
            // "Others" and the like counted as work before 1.4, which put them in Standup. Once only, so your own choice stays.
            for var l in try await repository.labels() where l.countsAsWork && ["others", "other", "misc", "random"].contains(l.name) { l.countsAsWork = false; changes.append(.saveLabel(l)) }
            changes.append(.setValue("personalLabels", Data("done".utf8)))
        }
        return try await changes + repeatChanges() + summaryChanges()
    }

    public static func explain(_ error: any Error) -> String {
        if case StorageError.sqlite(_, let message) = error { return message }
        if case StorageError.notADaykeepFile = error { return "That file isn’t a Daykeep backup." }
        return error.localizedDescription
    }
}
