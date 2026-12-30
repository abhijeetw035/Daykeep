import DaykeepDomain
import Foundation

extension DaykeepStore {
    /// After a task is saved, asks AI only about what the parser couldn't tell. A failure is silent: the task is already there.
    func fillGaps(_ task: TaskItem, _ parsed: ParsedInput) {
        guard let ai, ai.isOn, parsed.frequency == nil, task.ruleID == nil else { return }
        let wantsTime = settings.aiTimes && parsed.card == nil && parsed.due == nil && parsed.time == nil && parsed.delay == nil
        let wantsLabel = settings.aiLabels && task.labelIDs.isEmpty && !labels.isEmpty
        let wantsWording = settings.aiWording
        guard wantsTime || wantsLabel || wantsWording else { return }
        aiTask = Task { [weak self] in
            guard let self, let assistant = await ai.ready() else { return }
            // Once only: if you delete the label it made, it isn't made again.
            var makesWork = wantsLabel && !self.labels.contains(where: \.countsAsWork)
            if makesWork { makesWork = (try? await self.repository.value("aiMadeWork") == nil) ?? false }
            guard let r = try? await assistant.read(task.text, labels: wantsLabel ? labels : [], makesWork: makesWork, dating: wantsTime, rewording: wantsWording) else { return }
            self.apply(AIAssistant.Reading(date: r.date, time: r.time, label: wantsLabel ? r.label : nil, text: r.text), to: task)
        }
    }

    private func apply(_ r: AIAssistant.Reading, to old: TaskItem) {
        guard r != AIAssistant.Reading() else { return }
        act("AI Changes") { [self] in
            // The task may have been changed while waiting. What the user did wins.
            guard var t = try await repository.task(old.id), t == old, let from = try await repository.card(t.cardID)?.card else { return [] }
            var found: UUID?, made: TaskLabel?
            if let name = r.label { (found, made) = try await ensureLabel(name) }
            // Only a label with a card of its own moves the task.
            let lane = (made ?? label(found))?.hasLane == true ? found : nil
            if made != nil { try await repository.apply([.setValue("aiMadeWork", Data("done".utf8))]) }
            var said: [String] = []
            var target = from
            if from.day != nil, (r.date ?? from.day) != from.day || (lane != nil && from.laneLabelID == nil) { target = try await dayCard(r.date ?? from.day ?? today, lane: lane ?? from.laneLabelID) }
            if from.day == nil, let d = r.date { target = try await dayCard(d, lane: lane) }
            if let found { t.setLabels(t.labelIDs + [found]); said.append(made.map { "\($0.title), a new label" } ?? label(found)?.title ?? "") }
            if target.id != from.id { t.move(to: target.id, from: from.day, to: target.day, now: now, calendar: clock.calendar) }
            var p = ParsedInput(); p.due = r.date; p.time = r.time
            if let when = p.reminder(now: now, day: target.day, calendar: clock.calendar), when > now { t.remind(at: when, now: now); said.insert(DayFormat.moment(when, today: today, calendar: clock.calendar), at: 0) }
            else if let d = r.date, d != from.day { said.insert(DayFormat.relative(d, today: today), at: 0) }
            if let text = r.text { t.rename(text, at: now) }
            guard t != old else { return [] }
            target.archived = false
            let name = "“\(t.text.prefix(40))”"
            notice = Notice(text: said.isEmpty ? "AI changed the wording to \(name)" : "AI set \(name) to \(said.joined(separator: ", "))", canUndo: true)
            return (made.map { [.saveLabel($0)] } ?? []) + [.saveCard(target), .saveTask(t)]
        }
    }

    /// Adds several tasks as one step, so one undo removes them all.
    public func addAll(_ inputs: [ParsedInput]) {
        together("Add Tasks", notice: { "Added \($0) task\($0 == 1 ? "" : "s")" }, inputs.filter { !$0.text.isEmpty }.map { p in { [self] in try await adding(p, on: nil, to: nil, labelIDs: []) } })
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
