import DaykeepDomain
import Foundation

extension DaykeepStore {
    /// Adds what is missing. Anything already here stays as it is.
    public func importData(_ data: Data) {
        act("Import", tidies: false) { [self] in
            let file = try Archive.read(data, calendar: clock.calendar), current = try await repository.everything()
            let known = Set(current.cards.map(\.id) + current.tasks.map(\.id) + current.rules.map(\.id))
            var new = file
            new.cards.removeAll { known.contains($0.id) }; new.tasks.removeAll { known.contains($0.id) }; new.rules.removeAll { known.contains($0.id) }
            // A task whose card is in neither place can't be shown anywhere.
            let cards = known.union(new.cards.map(\.id))
            new.tasks.removeAll { !cards.contains($0.cardID) }
            let changes = new.merging(into: current.labels), labels = changes.reduce(0) { if case .saveLabel = $1 { $0 + 1 } else { $0 } }
            notice = Notice(text: changes.isEmpty ? "Everything in that file is already here" : "Added \(new.cards.count) cards, \(new.tasks.count) tasks and \(labels) labels", canUndo: !changes.isEmpty)
            return changes
        }
    }

    public func exportData() async throws -> Data { await settled(); return try await repository.everything().json() }
}
