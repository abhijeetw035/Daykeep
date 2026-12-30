import DaykeepDomain
import Foundation

extension DaykeepStore {
    func editCard(_ id: UUID, _ name: String, notice: String? = nil, _ change: @escaping @MainActor (inout Card) -> Void) {
        act(name, notice: notice) { [self] in
            guard var c = try await repository.card(id)?.card else { return [] }
            let before = c; change(&c)
            guard c != before else { return [] }
            c.updatedAt = now
            return [.saveCard(c)]
        }
    }

    /// Saves a new note card and returns its id, so the editor can open it.
    public func newNote() -> UUID {
        let c = Card(kind: .note, createdAt: now)
        act("New Card") { [.saveCard(c)] }
        return c.id
    }

    public func setText(_ id: UUID, title: String, body: String) { editCard(id, "Edit Card") { $0.title = title; $0.body = body } }
    /// Gives a note a day. It stays a card of its own.
    public func setDay(_ id: UUID, _ day: LocalDate) { editCard(id, "Set Day", notice: "Card moved to \(DayFormat.relative(day, today: today))") { $0.day = day } }
    public func setPinned(_ id: UUID, _ on: Bool) { editCard(id, on ? "Pin Card" : "Unpin Card") { $0.pinned = on } }
    public func setColor(_ id: UUID, _ color: CardColor?) { editCard(id, "Change Colour") { $0.color = color } }
    public func setArchived(_ id: UUID, _ on: Bool) { editCard(id, on ? "Archive Card" : "Unarchive Card", notice: on ? "Card archived" : "Card back on the board") { $0.archived = on } }
    public func trash(_ id: UUID) { editCard(id, "Delete Card", notice: "Card moved to Trash") { [now] in $0.trashedAt = now } }
    public func restore(_ id: UUID) { editCard(id, "Restore Card", notice: "Card restored") { $0.trashedAt = nil; $0.archived = false } }

    public func purge(_ ids: [UUID]) {
        act("Delete Forever", notice: ids.count == 1 ? "Card deleted" : "\(ids.count) cards deleted") { ids.map { .deleteCard($0) } }
    }

    /// A note closed without anything on it isn't worth keeping.
    public func discardIfEmpty(_ id: UUID) {
        enqueue { [self] in
            guard let c = try await repository.card(id), c.card.kind == .note, c.tasks.isEmpty, c.card.hasNoText else { return }
            try await repository.apply([.deleteCard(id)])
            undoStack.removeAll { $0.changes == [.deleteCard(id)] }
            try await reload()
        }
    }

    /// Puts a card in another's place on the board.
    public func reorderCard(_ id: UUID, before other: UUID) {
        let shown = board
        act("Reorder Cards") {
            guard id != other, var c = shown.first(where: { $0.id == id })?.card, let i = shown.firstIndex(where: { $0.id == other }) else { return [] }
            let target = shown[i].card, above = shown[..<i].last { $0.id != id && $0.card.pinned == target.pinned }?.card
            c.pinned = target.pinned
            c.order = above.map { ($0.order + target.order) / 2 } ?? target.order + 60
            return [.saveCard(c)]
        }
    }

    public func card(_ id: UUID) async -> CardWithTasks? { try? await repository.card(id) }
    public func archive(offset: Int) async -> [CardWithTasks] { (try? await repository.archive(limit: 60, offset: offset)) ?? [] }
    public func trashed() async -> [CardWithTasks] { (try? await repository.trash()) ?? [] }
    public func search(_ text: String) async -> [CardWithTasks] { (try? await repository.search(text, limit: 100)) ?? [] }
}

/// The board split into the sections it is shown in.
public struct BoardSections: Equatable, Sendable {
    /// `earlier` are past days, `others` are notes.
    public var pinned: [CardWithTasks] = [], today: [CardWithTasks] = [], others: [CardWithTasks] = [], upcoming: [CardWithTasks] = [], earlier: [CardWithTasks] = []

    public init(_ cards: [CardWithTasks], today day: LocalDate, waiting: Set<UUID> = []) {
        for c in cards {
            let isDay = c.card.kind == .day
            if isDay, c.card.day == day { today.append(c) } // even when pinned: today has its own place
            else if c.card.pinned { pinned.append(c) }
            else if isDay, let d = c.card.day { if d > day { upcoming.append(c) } else { earlier.append(c) } }
            // What is unfinished on an earlier day shows in Left over instead.
            else if c.card.day.map({ $0 >= day }) ?? true || c.onlyMissedRepeatsOpen(waiting: waiting) { others.append(c) }
        }
        upcoming.sort { $0.card.day! < $1.card.day! }; earlier.sort { $0.card.day! > $1.card.day! }
    }
}
