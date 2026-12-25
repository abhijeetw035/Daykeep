import DaykeepDomain
import Foundation

extension DaykeepStore {
    /// After a task is saved, asks AI only about what the parser couldn't tell. A failure is silent: the task is already there.
    func fillGaps(_ task: TaskItem, _ parsed: ParsedInput) {
        guard let assistant = ai?.assistant, parsed.frequency == nil, task.ruleID == nil else { return }
        let wantsTime = settings.aiTimes && parsed.due == nil && parsed.time == nil && parsed.delay == nil
        let lanes = labels.filter(\.hasLane), wantsLabel = settings.aiLabels && task.labelIDs.isEmpty && !lanes.isEmpty
        let wantsWording = settings.aiWording
        guard wantsTime || wantsLabel || wantsWording else { return }
        aiTask = Task { [weak self] in
            guard let r = try? await assistant.read(task.text, labels: wantsLabel ? lanes : [], rewording: wantsWording), let self else { return }
            self.apply(AIAssistant.Reading(date: wantsTime ? r.date : nil, time: wantsTime ? r.time : nil, label: wantsLabel ? r.label : nil, text: r.text), to: task)
        }
    }

    private func apply(_ r: AIAssistant.Reading, to old: TaskItem) {
        guard r != AIAssistant.Reading() else { return }
        act("AI Changes") { [self] in
            // The task may have been changed while waiting. What the user did wins.
            guard var t = try await repository.task(old.id), t == old, let from = try await repository.card(t.cardID)?.card else { return [] }
            let lane = try await repository.labels().first { $0.name == r.label }?.id
            var said: [String] = []
            var target = from
            if from.day != nil, (r.date ?? from.day) != from.day || (lane != nil && from.laneLabelID == nil) { target = try await dayCard(r.date ?? from.day ?? today, lane: lane ?? from.laneLabelID) }
            if from.day == nil, let d = r.date { target = try await dayCard(d, lane: lane) }
            if let lane { t.setLabels(t.labelIDs + [lane]); said.append(label(lane)?.name ?? "") }
            if target.id != from.id { t.move(to: target.id, from: from.day, to: target.day, now: now, calendar: clock.calendar) }
            var p = ParsedInput(); p.due = r.date; p.time = r.time
            if let when = p.reminder(now: now, day: target.day, calendar: clock.calendar), when > now { t.remind(at: when, now: now); said.insert(DayFormat.moment(when, today: today, calendar: clock.calendar), at: 0) }
            else if let d = r.date, d != from.day { said.insert(DayFormat.relative(d, today: today), at: 0) }
            if let text = r.text { t.rename(text, at: now) }
            guard t != old else { return [] }
            target.archived = false
            let name = "“\(t.text.prefix(40))”"
            notice = Notice(text: said.isEmpty ? "AI changed the wording to \(name)" : "AI set \(name) to \(said.joined(separator: ", "))", canUndo: true)
            return [.saveCard(target), .saveTask(t)]
        }
    }

    /// Adds several tasks as one step, so one undo removes them all.
    public func addAll(_ inputs: [ParsedInput]) {
        var made = 0
        for p in inputs where !p.text.isEmpty {
            enqueue { [self] in
                let changes = try await adding(p, on: nil, to: nil, labelIDs: [])
                undoStack.append(Step(name: "Add Tasks", changes: try await repository.apply(changes)))
                redoStack = []; made += 1
                try await reload()
            }
        }
        enqueue { [self] in
            guard made > 0 else { return }
            let last = undoStack.suffix(made)
            undoStack.removeLast(last.count)
            undoStack.append(Step(name: "Add Tasks", changes: last.reversed().flatMap(\.changes)))
            notice = Notice(text: "Added \(made) task\(made == 1 ? "" : "s")", canUndo: true)
        }
    }

    public func breakIntoSteps(_ id: UUID) async {
        guard let t = try? await repository.task(id), let steps = await ai?.run("Finding the steps…", { try await $0.steps(for: t.text) }) else { return }
        act("Add Steps", notice: "Added \(steps.count) steps") { [self] in
            guard let t = try await repository.task(id) else { return [] }
            return steps.enumerated().map { i, s in
                .saveTask(TaskItem(cardID: t.cardID, parentID: t.id, text: s, priority: t.priority, labelIDs: t.labelIDs, originDay: t.originDay, createdAt: now, order: t.order + Double(i + 1) / 100_000))
            }
        }
    }

    /// Steps still open under a task. They move and go with it.
    func openSteps(of t: TaskItem) async throws -> [UUID] { try await repository.card(t.cardID)?.open.filter { $0.parentID == t.id }.map(\.id) ?? [] }
}
