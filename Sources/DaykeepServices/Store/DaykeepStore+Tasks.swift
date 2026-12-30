import DaykeepDomain
import Foundation

extension DaykeepStore {
    public func parse(_ text: String) -> ParsedInput {
        func read(_ s: String) -> ParsedInput { parser.parse(s, now: now, calendar: clock.calendar, labels: labels.map(\.name)) }
        guard let (task, id) = namedCard(in: text) else { return read(text) }
        var p = read(task); guard !p.text.isEmpty else { return read(text) }
        // A repeat makes tasks on days, and a day without a time has no other place to be kept.
        if p.frequency == nil, p.due == nil || p.time != nil { p.card = id }
        return p
    }
    /// The task and the note card, if the words name one that is on the Board.
    func namedCard(in text: String) -> (task: String, card: UUID)? {
        let cards = board.filter { $0.card.day == nil && !$0.card.title.trimmingCharacters(in: .whitespaces).isEmpty }
        return CardNaming.read(text, names: cards.map(\.card.title)).map { ($0.task, cards[$0.card].id) }
    }
    public func cardTitle(_ id: UUID?) -> String? { id.flatMap { i in board.first { $0.id == i }?.card.title } }

    // MARK: Adding

    /// Adds what was typed to a day, or to `card`. A date in the text wins over both.
    public func add(_ raw: String, on day: LocalDate? = nil, to card: UUID? = nil, labelIDs: [UUID] = []) {
        if let t = Template.named(raw, in: templates) { return use(t, on: day, to: card, labelIDs: labelIDs) }
        let input = parse(raw)
        guard !input.text.isEmpty else { return }
        act("Add Task") { [self] in
            let changes = try await adding(input, on: day, to: card, labelIDs: labelIDs)
            if case .saveTask(let t)? = changes.last { enqueue { [self] in try await suggestRepeat(for: t); fillGaps(t, input) } }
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
        let known = try await repository.labels() + changes.compactMap { if case .saveLabel(let l) = $0 { l } else { nil } }
        if let f = p.frequency { return changes + (try await addingRepeat(p, f, labelIDs: ids, labels: known)) }
        let given = try await (p.card ?? cardID).asyncFlatMap { try await repository.card($0)?.card }, shown = given?.day ?? day ?? today
        var target: Card
        if let given, p.card != nil || p.due == nil || p.due == given.day, p.labels.isEmpty || given.day == nil {
            target = given // typed into a card, so it stays there
            if ids.isEmpty, given.day != nil, given.laneLabelID == nil, let l = KeywordStep.label(for: p.text, in: known) { ids = [l.id] }
        } else {
            if ids.isEmpty, let l = KeywordStep.label(for: p.text, in: known) { ids = [l.id] }
            let lane = Router().lane(for: p.text, labelIDs: ids, labels: known) ?? (p.labels.isEmpty ? given?.laneLabelID : nil)
            target = try await dayCard(p.due ?? shown, lane: lane)
        }
        if let lane = target.laneLabelID, !ids.contains(lane) { ids.append(lane) }
        if target.archived { target.archived = false }
        let t = TaskItem(cardID: target.id, text: p.text, priority: p.priority ?? settings.priorityEngine.priority(for: p.text), priorityIsManual: p.priority != nil, blocker: p.blocker, labelIDs: ids,
                         remindAt: p.reminder(now: now, day: target.day, calendar: clock.calendar), originDay: target.day ?? today, createdAt: now)
        if target.id != given?.id, let d = target.day, d != shown {
            notice = Notice(text: d < today ? "\(DayFormat.day(d, today: today)) has passed, so it’s in Left over" : "Added to \(DayFormat.relative(d, today: today))", canUndo: true)
        }
        if p.card != nil, target.id == p.card { notice = Notice(text: "Added to \(target.title)", canUndo: true) }
        return changes + [.saveCard(target), .saveTask(t)]
    }

    /// The day's card, or a new one that hasn't been saved yet.
    func dayCard(_ day: LocalDate, lane: UUID? = nil) async throws -> Card {
        try await repository.cards(in: day...day).map(\.card).first { $0.kind == .day && $0.laneLabelID == lane } ?? Card(kind: .day, day: day, laneLabelID: lane, createdAt: now)
    }

    func ensureLabel(_ raw: String) async throws -> (UUID, TaskLabel?) {
        let name = TaskLabel.clean(raw), all = try await repository.labels()
        if let l = all.first(where: { $0.name == name }) { return (l.id, nil) }
        let colors = CardColor.choices.dropFirst(), free = colors.first { c in !all.contains { $0.color == c } }
        let l = TaskLabel(name: name, color: free ?? colors[colors.startIndex + all.count % colors.count], countsAsWork: !TaskLabel.looksPersonal(name), order: (all.map(\.order).max() ?? 0) + 1)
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

    public func toggle(_ id: UUID) {
        act("Complete Task") { [self] in
            guard var t = try await repository.task(id) else { return [] }
            guard t.done else { return try await completing(t) }
            let wasDone = t.doneAt!
            t.reopen(at: now)
            return [.saveTask(t)] + (try await takingBack(t, since: wasDone))
        }
    }
    public func complete(_ id: UUID) {
        act("Complete Task") { [self] in if let t = try await repository.task(id), !t.done { try await completing(t) } else { [] } }
    }

    /// Ticks a task, stops its timer, and makes the next one if it repeats after being done.
    func completing(_ task: TaskItem) async throws -> [Change] {
        var t = task; t.complete(at: now)
        return [.saveTask(t)] + (try await stopping(t.id)) + (try await next(after: t))
    }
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
        act("Delete Task", notice: "Task deleted") { [self] in try await deleting(id) }
    }

    func deleting(_ id: UUID) async throws -> [Change] {
        guard let t = try await repository.task(id) else { return [] }
        // Deleting one that comes back after it's done skips it.
        return [.deleteTask(id)] + (try await openSteps(of: t)).map { .deleteTask($0) } + (try await stopping(id)) + (t.done ? [] : try await next(after: t))
    }

    public func move(_ ids: [UUID], to day: LocalDate) {
        guard !ids.isEmpty else { return }
        justMoved = Set(ids)
        let text = "\(ids.count == 1 ? "Moved" : "\(ids.count) tasks moved") to \(DayFormat.relative(day, today: today))"
        act("Move Task", notice: text) { [self] in try await moving(ids, to: day) }
    }

    func moving(_ ids: [UUID], to day: LocalDate) async throws -> [Change] {
        var targets: [UUID?: Card] = [:], changes: [Change] = []
        let labels = try await repository.labels()
        var all: [UUID] = []
        for id in ids { if let t = try await repository.task(id) { for i in [id] + (try await openSteps(of: t)) where !all.contains(i) { all.append(i) } } }
        for id in all {
            guard var t = try await repository.task(id), let from = try await repository.card(t.cardID)?.card, from.day != day else { continue }
            // Between days a task keeps its lane. From a note it is sorted like a new one.
            let lane = from.day == nil ? Router().lane(for: t.text, labelIDs: t.labelIDs, labels: labels) : from.laneLabelID
            let target: Card
            if let known = targets[lane] { target = known } else { var c = try await dayCard(day, lane: lane); c.archived = false; targets[lane] = c; target = c }
            t.move(to: target.id, from: from.day, to: day, now: now, calendar: clock.calendar)
            changes.append(.saveTask(t))
        }
        return targets.values.map { .saveCard($0) } + changes
    }

    /// Moves a task, with its open steps, onto a card without a date. `nil` makes a new card.
    public func moveToCard(_ id: UUID, _ card: UUID?) {
        justMoved = [id]
        act("Move Task", notice: "Task moved") { [self] in try await movingToCard(id, card) }
    }

    func movingToCard(_ id: UUID, _ card: UUID?) async throws -> [Change] {
        guard let t = try await repository.task(id) else { return [] }
        let target = try await card.asyncFlatMap { try await repository.card($0)?.card } ?? Card(kind: .note, createdAt: now)
        guard target.id != t.cardID, let from = try await repository.card(t.cardID)?.card else { return [] }
        var changes: [Change] = [.saveCard(target)]
        for i in try await [id] + openSteps(of: t) { if var s = try await repository.task(i) { s.move(to: target.id, from: from.day, to: target.day, now: now, calendar: clock.calendar); changes.append(.saveTask(s)) } }
        return changes
    }

    // MARK: Late

    /// Its time today has passed. Views that ask are drawn again at the moment that changes.
    public func isLate(_ t: TaskItem, on day: LocalDate?) -> Bool {
        _ = lateTick
        guard !t.done, day == today, let r = t.remindAt else { return false }
        return r < now && LocalDate(r, calendar: clock.calendar) == today
    }

    /// Wakes up when the next task becomes late, and when today's standup is over: from then on it is about the next one.
    func watchLate() {
        lateTask?.cancel()
        let over = today.at(settings.standupAt, calendar: clock.calendar).addingTimeInterval(60)
        guard let next = (board.filter({ $0.card.day == today }).flatMap(\.open).compactMap(\.remindAt) + [over]).filter({ $0 > now }).min() else { return }
        let wait = next.timeIntervalSince(now) + 0.5
        lateTask = Task { [weak self] in try? await Task.sleep(for: .seconds(wait)); if !Task.isCancelled { await self?.timePassed() } }
    }

    func timePassed() async {
        let s = settings.showsStandup ? await standup() : nil
        if let s, s != standupNow { standupNow = s }
        lateTick += 1; watchLate()
    }

    /// A new time for a late task. On another day it moves there.
    public func snooze(_ id: UUID, until date: Date) {
        let day = LocalDate(date, calendar: clock.calendar)
        justMoved = [id]
        act("Snooze Task", notice: "Snoozed until \(DayFormat.moment(date, today: today, calendar: clock.calendar))") { [self] in
            var changes = try await moving([id], to: day)
            if let i = changes.firstIndex(where: { if case .saveTask(let t) = $0 { t.id == id } else { false } }), case .saveTask(var t) = changes[i] { t.remind(at: date, now: now); changes[i] = .saveTask(t); return changes }
            guard var t = try await repository.task(id) else { return [] }
            t.remind(at: date, now: now); return [.saveTask(t)]
        }
    }

    /// Takes today's one away. The repeat goes on as planned.
    public func skipToday(_ id: UUID) { act("Skip Today", notice: "Skipped for today") { [self] in try await deleting(id) } }

    public func forgetMoved() { justMoved = [] }

    /// Moves a task to another card of the same day. Its label changes with it.
    public func moveToLane(_ id: UUID, _ lane: UUID?) {
        justMoved = [id]
        act("Move Task", notice: label(lane)?.hasLane == false ? "Put under \(label(lane)!.title)" : "Moved to \(label(lane)?.title ?? "the day’s card")") { [self] in try await movingToLane(id, lane) }
    }

    /// A label without a card of its own is only put on the task, which stays where it is.
    func movingToLane(_ id: UUID, _ lane: UUID?) async throws -> [Change] {
        if let lane, let l = try await repository.labels().first(where: { $0.id == lane }), !l.hasLane {
            guard var t = try await repository.task(id), !t.labelIDs.contains(lane) else { return [] }
            t.setLabels(t.labelIDs + [lane]); return [.saveTask(t)]
        }
        guard let t = try await repository.task(id), let from = try await repository.card(t.cardID)?.card, from.day == nil || from.laneLabelID != lane else { return [] }
        var target = try await dayCard(from.day ?? today, lane: lane)
        target.archived = false
        var changes: [Change] = [.saveCard(target)]
        for i in try await [id] + openSteps(of: t) {
            guard var s = try await repository.task(i) else { continue }
            s.setLabels(s.labelIDs.filter { $0 != from.laneLabelID && $0 != lane } + [lane].compactMap { $0 })
            s.move(to: target.id, from: from.day, to: target.day, now: now, calendar: clock.calendar)
            changes.append(.saveTask(s))
        }
        return changes
    }

    // MARK: Steps

    /// Adds a step or a task right below another one, and returns its id.
    @discardableResult public func insert(_ text: String, after id: UUID, asStep: Bool) -> UUID {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines), newID = UUID()
        guard !text.isEmpty else { return newID }
        act(asStep ? "Add Step" : "Add Task") { [self] in
            guard let t = try await repository.task(id), let card = try await repository.card(t.cardID) else { return [] }
            let parent = asStep ? t.parentID ?? t.id : t.parentID, new = TaskItem(id: newID, cardID: t.cardID, parentID: parent, text: text, priority: settings.priorityEngine.priority(for: text), labelIDs: t.labelIDs, originDay: card.card.day ?? today, createdAt: now)
            var list = card.tasks
            // Below the task it follows, and below that task's own steps.
            let last = list.lastIndex { $0.id == id || (t.parentID == nil && $0.parentID == id) } ?? list.count - 1
            list.insert(new, at: last + 1)
            return Self.numbered(list, always: new.id)
        }
        return newID
    }

    /// Turns a task into a step of the one above it, or a step back into a task.
    public func setStep(_ id: UUID, _ on: Bool) {
        act(on ? "Make Step" : "Make Task") { [self] in
            guard var t = try await repository.task(id), let card = try await repository.card(t.cardID), (t.parentID != nil) != on else { return [] }
            guard on else { t.setParent(nil); return [.saveTask(t)] }
            guard let i = card.tasks.firstIndex(where: { $0.id == id }), let above = card.tasks[..<i].last(where: { !$0.done }) else { return [] }
            let parent = above.parentID ?? above.id
            t.setParent(parent)
            return [.saveTask(t)] + card.tasks.filter { $0.parentID == id }.map { var s = $0; s.setParent(parent); return .saveTask(s) }
        }
    }

    static func numbered(_ list: [TaskItem], always: UUID? = nil) -> [Change] {
        list.enumerated().compactMap { i, t in var t = t; let same = t.order == Double(i); t.order = Double(i); return same && t.id != always ? nil : .saveTask(t) }
    }

    /// Puts a task just before another on the same card.
    public func reorder(_ id: UUID, before other: UUID) {
        act("Reorder Tasks") { [self] in
            guard let moved = try await repository.task(id), let card = try await repository.card(moved.cardID), card.tasks.contains(where: { $0.id == other }) else { return [] }
            var list = card.tasks.filter { $0.id != id }
            list.insert(moved, at: list.firstIndex { $0.id == other } ?? list.count)
            return Self.numbered(list)
        }
    }
}

extension Optional {
    @MainActor func asyncFlatMap<T>(_ f: @MainActor (Wrapped) async throws -> T?) async rethrows -> T? { if let self { try await f(self) } else { nil } }
}
