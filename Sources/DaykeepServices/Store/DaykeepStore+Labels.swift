import DaykeepDomain
import Foundation

extension DaykeepStore {
    public func cards(label: UUID) async -> [CardWithTasks] { (try? await repository.cards(label: label, hidden: false)) ?? [] }

    /// Creates the label if it is new, and puts it on the task if one is given.
    public func addLabel(_ name: String, to task: UUID? = nil) {
        guard !TaskLabel.clean(name).isEmpty else { return }
        act("Add Label") { [self] in
            let (id, made) = try await ensureLabel(name)
            var changes = made.map { [Change.saveLabel($0)] } ?? []
            if let task, var t = try await repository.task(task), !t.labelIDs.contains(id) { t.setLabels(t.labelIDs + [id]); changes.append(.saveTask(t)) }
            return changes
        }
    }

    public func toggleLabel(_ label: UUID, on task: UUID) { edit(task, "Change Labels") { $0.setLabels($0.labelIDs.toggling(label)) } }
    public func toggleLabel(_ label: UUID, onCard card: UUID) { editCard(card, "Change Labels") { $0.labelIDs = $0.labelIDs.toggling(label) } }

    public func updateLabel(_ label: TaskLabel) {
        var label = label
        label.name = TaskLabel.clean(label.name)
        act("Edit Label") { [self] in
            let all = try await repository.labels()
            guard !label.name.isEmpty, !all.contains(label) else { return [] }
            guard !all.contains(where: { $0.id != label.id && $0.name == label.name }) else { notice = Notice(text: "There’s already a label called \(label.name)", canUndo: false); return [] }
            return [.saveLabel(label)]
        }
    }

    /// Takes the label off everything that uses it. Undo puts it back everywhere.
    public func deleteLabel(_ id: UUID) {
        act("Delete Label", notice: "Label deleted") { [self] in
            var changes: [Change] = []
            for c in try await repository.cards(label: id, hidden: true) where c.card.labelIDs.contains(id) { var c = c.card; c.labelIDs.removeAll { $0 == id }; changes.append(.saveCard(c)) }
            for var t in try await repository.tasks(label: id) { t.setLabels(t.labelIDs.filter { $0 != id }); changes.append(.saveTask(t)) }
            for var r in try await repository.rules() where r.labelIDs.contains(id) { r.labelIDs.removeAll { $0 == id }; changes.append(.saveRule(r)) }
            return changes + [.deleteLabel(id)]
        }
    }
}

extension [UUID] {
    func toggling(_ id: UUID) -> [UUID] { contains(id) ? filter { $0 != id } : self + [id] }
}
