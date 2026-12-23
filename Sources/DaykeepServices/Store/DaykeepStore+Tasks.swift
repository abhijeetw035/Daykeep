import DaykeepDomain
import Foundation

extension DaykeepStore {
    public func parse(_ text: String) -> ParsedInput { parser.parse(text, now: now, calendar: clock.calendar) }

    // MARK: Adding

    /// Adds what was typed to a day, or to `card`. A date in the text wins over both.
    public func add(_ raw: String, on day: LocalDate? = nil, to card: UUID? = nil, labelIDs: [UUID] = []) {
        let input = parse(raw)
        guard !input.text.isEmpty else { return }
        act("Add Task") { [self] in
            let changes = try await adding(input, on: day, to: card, labelIDs: labelIDs)
            if case .saveTask(let t)? = changes.last { enqueue { [self] in try await suggestRepeat(for: t) } }
            return changes
        }
    }

    func adding(_ p: ParsedInput, on day: LocalDate?, to cardID: UUID?, labelIDs: [UUID]) async throws -> [Change] {
        var changes: [Change] = [], ids = labelIDs
        for name in p.labels {
            let (id, made) = try await ensureLabel(name)
            if let made { changes.append(.saveLabel(made)) }
            if !ids.contains(id) { ids.append(id) }
        }
        if let f = p.frequency { return changes + (try await addingRepeat(p, f, labelIDs: ids)) }
        let given = try await cardID.asyncFlatMap { try await repository.card($0)?.card }, shown = given?.day ?? day ?? today
        var target: Card
        if let given, p.due == nil || p.due == given.day { target = given } else { target = try await dayCard(p.due ?? shown) }
        if target.archived { target.archived = false }
        let t = TaskItem(cardID: target.id, text: p.text, priority: p.priority ?? settings.priorityEngine.priority(for: p.text), priorityIsManual: p.priority != nil, blocker: p.blocker, labelIDs: ids,
                         remindAt: p.reminder(now: now, day: target.day, calendar: clock.calendar), originDay: target.day ?? today, createdAt: now)
        if target.id != given?.id, let d = target.day, d != shown {
            notice = Notice(text: d < today ? "\(DayFormat.day(d, today: today)) has passed, so it’s in the Backlog" : "Added to \(DayFormat.relative(d, today: today))", canUndo: true)
        }
        return changes + [.saveCard(target), .saveTask(t)]
    }

    /// The day's card, or a new one that hasn't been saved yet.
    func dayCard(_ day: LocalDate) async throws -> Card {
        try await repository.cards(in: day...day).map(\.card).first { $0.laneLabelID == nil } ?? Card(kind: .day, day: day, createdAt: now)
    }

    func ensureLabel(_ raw: String) async throws -> (UUID, TaskLabel?) {
        let name = TaskLabel.clean(raw), all = try await repository.labels()
        if let l = all.first(where: { $0.name == name }) { return (l.id, nil) }
        let l = TaskLabel(name: name, color: CardColor.allCases[all.count % (CardColor.allCases.count - 1)], order: (all.map(\.order).max() ?? 0) + 1)
        return (l.id, l)
    }

    // MARK: Changing one task

    func edit(_ id: UUID, _ name: String, notice: String? = nil, _ change: @escaping @MainActor (inout TaskItem) -> Void) {
        act(name, notice: notice) { [self] in
            guard var t = try await repository.task(id) else { return [] }
            let before = t; change(&t)
            return t == before ? [] : [.saveTask(t)]
        }
    }

    public func toggle(_ id: UUID) { edit(id, "Complete Task") { [now] in $0.done ? $0.reopen(at: now) : $0.complete(at: now) } }
    public func complete(_ id: UUID) { edit(id, "Complete Task") { [now] in if !$0.done { $0.complete(at: now) } } }
    public func setPriority(_ id: UUID, _ p: Priority) { edit(id, "Change Priority") { [now] in $0.setPriority(p, at: now) } }
    public func setBlocker(_ id: UUID, _ on: Bool) { edit(id, "Change Blocker") { [now] in $0.setBlocker(on, at: now) } }

    /// Emptying a task's text deletes it.
    public func rename(_ id: UUID, _ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return deleteTask(id) }
        let p = settings.priorityEngine.priority(for: text)
        edit(id, "Edit Task") { [now] in if $0.text != text { $0.rename(text, at: now); $0.suggestPriority(max(p, $0.priority == .mid ? p : $0.priority)) } }
    }

    public func deleteTask(_ id: UUID) {
        act("Delete Task", notice: "Task deleted") { [self] in try await repository.task(id) == nil ? [] : [.deleteTask(id)] }
    }

    public func move(_ ids: [UUID], to day: LocalDate) {
        guard !ids.isEmpty else { return }
        let text = "\(ids.count == 1 ? "Moved" : "\(ids.count) tasks moved") to \(DayFormat.relative(day, today: today))"
        act("Move Task", notice: text) { [self] in
            var target = try await dayCard(day), changes: [Change] = []
            for id in ids {
                guard var t = try await repository.task(id), t.cardID != target.id else { continue }
                t.move(to: target.id, from: try await repository.card(t.cardID)?.card.day, to: day, now: now, calendar: clock.calendar)
                changes.append(.saveTask(t))
            }
            target.archived = false
            return changes.isEmpty ? [] : [.saveCard(target)] + changes
        }
    }

    /// Puts a task just before another on the same card.
    public func reorder(_ id: UUID, before other: UUID) {
        act("Reorder Tasks") { [self] in
            guard let moved = try await repository.task(id), let card = try await repository.card(moved.cardID), card.tasks.contains(where: { $0.id == other }) else { return [] }
            var list = card.tasks.filter { $0.id != id }
            list.insert(moved, at: list.firstIndex { $0.id == other } ?? list.count)
            return list.enumerated().compactMap { i, t in var t = t; let same = t.order == Double(i); t.order = Double(i); return same ? nil : .saveTask(t) }
        }
    }
}

extension Optional {
    @MainActor func asyncFlatMap<T>(_ f: @MainActor (Wrapped) async throws -> T?) async rethrows -> T? { if let self { try await f(self) } else { nil } }
}
