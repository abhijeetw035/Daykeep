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
            // Without a card of its own, what is on it goes back to the day's card.
            let had = all.first { $0.id == label.id }?.hasLane == true
            return [.saveLabel(label)] + (had && !label.hasLane ? try await joining([label.id]) : [])
        }
    }

    /// Since 1.5 a day is one card. Once only: labels that had a card each day stop, and what is on those cards joins the day's card.
    func oneCardADay() async throws -> [Change] {
        let before = try await repository.value("oneCardADay"), all = Data("all days".utf8)
        guard before != all else { return [] }
        let labels = try await repository.labels(), done = Change.setValue("oneCardADay", all)
        // The first builds of 1.5 left past days alone. A label that was given its own card again since then keeps it.
        guard before == nil else { return try await joining(Set(labels.filter { !$0.hasLane }.map(\.id))) + [done] }
        let own = labels.filter(\.hasLane)
        return try await own.map { var l = $0; l.hasLane = false; return .saveLabel(l) } + joining(Set(labels.map(\.id))) + [done]
    }

    /// Puts these labels' cards together with the day's own card. Tasks keep their label. Past cards in the Archive stay as they are.
    private func joining(_ lanes: Set<UUID>) async throws -> [Change] {
        guard !lanes.isEmpty else { return [] }
        let all = try await repository.cards(in: LocalDate("1970-01-01")!...LocalDate("9999-12-31")!).filter { $0.card.kind == .day && $0.card.trashedAt == nil && ($0.card.day! >= today || !$0.card.archived) }
        var changes: [Change] = []
        for (_, cards) in Dictionary(grouping: all, by: { $0.card.day! }).sorted(by: { $0.key < $1.key }) {
            let moving = cards.filter { c in c.card.laneLabelID.map(lanes.contains) ?? false }
            guard var day = cards.first(where: { $0.card.laneLabelID == nil })?.card ?? moving.first?.card else { continue }
            day.laneLabelID = nil
            for c in moving {
                for var t in c.tasks { if let l = c.card.laneLabelID, !t.labelIDs.contains(l) { t.setLabels(t.labelIDs + [l]) }; t.changeCard(day.id); changes.append(.saveTask(t)) }
                guard c.id != day.id else { continue }
                day.body = [day.body, c.card.body].filter { !$0.isEmpty }.joined(separator: "\n"); if day.title.isEmpty { day.title = c.card.title }
                day.labelIDs += c.card.labelIDs.filter { !day.labelIDs.contains($0) }; day.color = day.color ?? c.card.color
                day.pinned = day.pinned || c.card.pinned; day.archived = day.archived && c.card.archived
                changes.append(.deleteCard(c.id))
            }
            if !moving.isEmpty { changes.insert(.saveCard(day), at: 0) }
        }
        return changes
    }

    /// Takes the label off everything that uses it. Undo puts it back everywhere.
    public func deleteLabel(_ id: UUID) {
        act("Delete Label", notice: "Label deleted") { [self] in
            var changes: [Change] = []
            var moved: [UUID: UUID] = [:]
            for item in try await repository.cards(label: id, hidden: true) where item.card.labelIDs.contains(id) || item.card.laneLabelID == id {
                var c = item.card
                c.labelIDs.removeAll { $0 == id }
                if c.laneLabelID == id {
                    // Its cards join that day's General card, or become it.
                    if c.trashedAt == nil, let day = c.day, var general = try await repository.cards(in: day...day).map(\.card).first(where: { $0.kind == .day && $0.laneLabelID == nil }) {
                        general.body = [general.body, c.body].filter { !$0.isEmpty }.joined(separator: "\n")
                        general.archived = general.archived && c.archived
                        changes.append(.saveCard(general))
                        for t in item.tasks { moved[t.id] = general.id }
                        c.body = ""
                    }
                    c.laneLabelID = nil
                }
                changes.append(.saveCard(c))
            }
            for var t in try await repository.tasks(label: id) { t.setLabels(t.labelIDs.filter { $0 != id }); changes.append(.saveTask(t)) }
            for (task, card) in moved {
                guard var t = try await repository.task(task) else { continue }
                t.setLabels(t.labelIDs.filter { $0 != id }); t.changeCard(card)
                changes.append(.saveTask(t))
            }
            for var r in try await repository.rules() where r.labelIDs.contains(id) { r.labelIDs.removeAll { $0 == id }; changes.append(.saveRule(r)) }
            // A card left empty by this goes away, titled or not.
            let left = Set(moved.keys)
            for item in try await repository.cards(label: id, hidden: true) where !item.tasks.isEmpty && item.tasks.allSatisfy({ left.contains($0.id) }) { changes.append(.deleteCard(item.id)) }
            return changes + [.deleteLabel(id)]
        }
    }
}

extension [UUID] {
    func toggling(_ id: UUID) -> [UUID] { contains(id) ? filter { $0 != id } : self + [id] }
}
