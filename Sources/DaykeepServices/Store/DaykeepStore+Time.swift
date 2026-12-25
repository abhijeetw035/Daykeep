import DaykeepDomain
import Foundation

/// The timer ran while nobody was at the Mac. `from` is when that began.
public struct TimerGap: Equatable, Sendable {
    public let entry: UUID, from: Date, closed: Bool
}

extension Change {
    static func templates(_ t: [Template]) throws -> Change { .setValue("templates", try JSONEncoder().encode(t)) }
    static func times(_ t: [TimeEntry]) throws -> Change { .setValue("times", try JSONEncoder().encode(t)) }
}

extension DaykeepStore {
    // MARK: Timer

    public var running: TimeEntry? { times.last { $0.end == nil } }
    public func entries(_ task: UUID) -> [TimeEntry] { times.filter { $0.taskID == task } }
    /// Seconds spent on a task, up to now.
    public func spent(_ task: UUID) -> TimeInterval { entries(task).reduce(0) { $0 + $1.seconds(now: now) } }

    /// One runs at a time, so starting it stops the last one.
    public func startTimer(_ id: UUID) {
        act("Start Timer") { [self] in
            guard let t = try await repository.task(id), !t.done else { return [] }
            return [try .times(stopped(try await saved("times")) + [TimeEntry(taskID: id, start: now)])]
        }
    }

    public func stopTimer() { act("Stop Timer") { [self] in let all: [TimeEntry] = try await saved("times"); return all.contains { $0.end == nil } ? [try .times(stopped(all))] : [] } }

    private func stopped(_ all: [TimeEntry]) -> [TimeEntry] { all.compactMap { e in var e = e; if e.end == nil { e.end = now; if now.timeIntervalSince(e.start) < 1 { return nil } }; return e } }

    /// Stops the timer if it is on this task.
    func stopping(_ id: UUID) async throws -> [Change] {
        let all: [TimeEntry] = try await saved("times")
        return all.contains { $0.taskID == id && $0.end == nil } ? [try .times(stopped(all))] : []
    }

    /// Corrects how long one stretch took, for when you forgot to stop.
    public func setLength(_ entry: UUID, minutes: Int) {
        act("Edit Time") { [self] in
            var all: [TimeEntry] = try await saved("times")
            guard let i = all.firstIndex(where: { $0.id == entry }), all[i].end != nil else { return [] }
            all[i].end = all[i].start.addingTimeInterval(Double(max(1, minutes)) * 60)
            return [try .times(all)]
        }
    }

    public func deleteTime(_ entry: UUID) { act("Delete Time") { [self] in let all: [TimeEntry] = try await saved("times"); return [try .times(all.filter { $0.id != entry })] } }

    /// The Mac slept from `from` until now. A few minutes don't need a question.
    public func slept(from: Date) { if let r = running, now.timeIntervalSince(from) > 300 { timerGap = TimerGap(entry: r.id, from: max(from, r.start), closed: false) } }

    /// Counts the time away, or takes it out. After a sleep the timer goes on; after a crash it stops.
    public func answerGap(count: Bool) {
        guard let gap = timerGap else { return }
        timerGap = nil
        guard !(count && !gap.closed) else { return }
        act("Edit Time") { [self] in
            var all: [TimeEntry] = try await saved("times")
            guard let i = all.firstIndex(where: { $0.id == gap.entry && $0.end == nil }) else { return [] }
            let task = all[i].taskID
            if count { all[i].end = now } else if gap.from.timeIntervalSince(all[i].start) < 1 { all.remove(at: i) } else { all[i].end = gap.from }
            return [try .times(gap.closed ? all : all + [TimeEntry(taskID: task, start: now)])]
        }
    }

    // MARK: Templates

    public func saveTemplate(_ t: Template) {
        act("Save Template", notice: "Saved. Type /\(t.command) to use it") { [self] in
            var all: [Template] = try await saved("templates")
            if let i = all.firstIndex(where: { $0.id == t.id }) { all[i] = t } else { all.append(t) }
            return [try .templates(all.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending })]
        }
    }

    public func deleteTemplate(_ id: UUID) { act("Delete Template", notice: "Template deleted") { [self] in let all: [Template] = try await saved("templates"); return [try .templates(all.filter { $0.id != id })] } }

    /// Adds every line as if it had been typed.
    public func use(_ template: Template, on day: LocalDate? = nil, to card: UUID? = nil, labelIDs: [UUID] = []) {
        let last = Box<TaskItem?>(nil)
        together("Use Template", notice: { "Added \($0) task\($0 == 1 ? "" : "s") from “\(template.name)”" }, template.lines.enumerated().map { i, line in
            { [self] in
                let p = parse(line.text)
                guard !p.text.isEmpty else { return [] }
                if line.isStep, let top = last.value {
                    var t = TaskItem(cardID: top.cardID, parentID: top.id, text: p.text, priority: p.priority ?? settings.priorityEngine.priority(for: p.text), priorityIsManual: p.priority != nil, labelIDs: top.labelIDs, originDay: top.originDay, createdAt: now)
                    t.order = top.order + Double(i) / 100_000
                    return [.saveTask(t)]
                }
                var changes = try await adding(p, on: day, to: card, labelIDs: labelIDs)
                if case .saveTask(var t)? = changes.last { t.order += Double(i) / 1000; changes[changes.count - 1] = .saveTask(t); last.value = t }
                return changes
            }
        })
    }

    // MARK: Many tasks at once

    /// The open tasks a command is about. Repeats that come back by date stay on their day.
    public func tasks(in scope: BulkCommand.Scope, moving: Bool) -> [TaskItem] {
        let late = backlog.flatMap(\.tasks), shown = board.filter { ($0.card.day ?? today) >= today }
        let found: [TaskItem] = switch scope {
        case .leftOver: late
        case .day(let d): d < today ? backlog.filter { $0.day == d }.flatMap(\.tasks) : board.filter { $0.card.day == d }.flatMap(\.open)
        case .label(let n): labels.first { $0.name == n }.map { l in (late + shown.flatMap(\.open)).filter { $0.labelIDs.contains(l.id) } } ?? []
        case .all: late + shown.filter { $0.card.day != nil }.flatMap(\.open)
        }
        return moving ? found.filter { !$0.isMissable(waiting) } : found
    }

    private var finishedCards: [CardWithTasks] { board.filter { $0.card.day != today && !$0.card.pinned && !$0.tasks.isEmpty && $0.open.isEmpty } }

    /// What it will do, before it is done: "Move 4 tasks to Friday".
    public func describe(_ c: BulkCommand) -> (text: String, count: Int) {
        func n(_ i: Int, _ what: String) -> String { "\(i) \(what)\(i == 1 ? "" : "s")" }
        switch c {
        case .move(let s, let d): let k = moving(s, d).count; return ("Move \(n(k, "task")) to \(DayFormat.relative(d, today: today))", k)
        case .finish(let s): let k = tasks(in: s, moving: false).count; return ("Finish \(n(k, "task"))", k)
        case .archiveDone: let k = finishedCards.count; return ("Archive \(n(k, "finished card"))", k)
        }
    }

    private func moving(_ s: BulkCommand.Scope, _ d: LocalDate) -> [UUID] {
        let there = Set(board.filter { $0.card.day == d }.flatMap(\.tasks).map(\.id))
        return tasks(in: s, moving: true).map(\.id).filter { !there.contains($0) }
    }

    public func run(_ c: BulkCommand) {
        switch c {
        case .move(let s, let d): move(moving(s, d), to: d)
        case .finish(let s):
            together("Complete Tasks", notice: { "\($0) task\($0 == 1 ? "" : "s") finished" }, tasks(in: s, moving: false).map { t in { [self] in if let t = try await repository.task(t.id), !t.done { try await completing(t) } else { [] } } })
        case .archiveDone:
            let cards = finishedCards
            act("Archive Cards", notice: "\(cards.count) card\(cards.count == 1 ? "" : "s") archived") { cards.map { var c = $0.card; c.archived = true; return .saveCard(c) } }
        }
    }
}

/// Lets the parts of one action share a value.
@MainActor final class Box<T> { var value: T; init(_ v: T) { value = v } }
