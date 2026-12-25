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
            let changes = new.merging(into: current.labels) + (try await mergingExtras(file, tasks: known.union(new.tasks.map(\.id)))), labels = changes.reduce(0) { if case .saveLabel = $1 { $0 + 1 } else { $0 } }
            notice = Notice(text: changes.isEmpty ? "Everything in that file is already here" : "Added \(new.cards.count) cards, \(new.tasks.count) tasks and \(labels) labels", canUndo: !changes.isEmpty)
            return changes
        }
    }

    /// Templates and times the file has and this Mac doesn't.
    private func mergingExtras(_ file: Archive, tasks: Set<UUID>) async throws -> [Change] {
        func read<T: Decodable>(_ d: Data?) -> [T] { d.flatMap { try? JSONDecoder().decode([T].self, from: $0) } ?? [] }
        let mine: [Template] = try await saved("templates"), more = (read(file.templates) as [Template]).filter { n in !mine.contains { $0.id == n.id || $0.command == n.command } }
        let spent: [TimeEntry] = try await saved("times"), new = (read(file.times) as [TimeEntry]).filter { n in n.end != nil && tasks.contains(n.taskID) && !spent.contains { $0.id == n.id } }
        return (more.isEmpty ? [] : [try .templates(mine + more)]) + (new.isEmpty ? [] : [try .times((new + spent).sorted { $0.start < $1.start })])
    }

    /// Makes everything as it was in a backup. It is one step, so ⌘Z brings back what was here before.
    public func restore(_ old: Archive, from name: String) {
        act("Restore Backup", notice: "Restored \(name)", tidies: false) { [self] in
            let cur = try await repository.everything()
            func gone<T: Identifiable>(_ a: [T], _ b: [T]) -> [T.ID] { let keep = Set(b.map(\.id)); return a.map(\.id).filter { !keep.contains($0) } }
            func new<T: Identifiable & Equatable>(_ a: [T], _ b: [T]) -> [T] { let have = Dictionary(b.map { ($0.id, $0) }) { x, _ in x }; return a.filter { have[$0.id] != $0 } }
            var changes: [Change] = gone(cur.tasks, old.tasks).map { .deleteTask($0) }
            changes += gone(cur.cards, old.cards).map { .deleteCard($0) }
            changes += gone(cur.rules, old.rules).map { .deleteRule($0) } + gone(cur.labels, old.labels).map { .deleteLabel($0) }
            changes += new(old.labels, cur.labels).map { .saveLabel($0) } + new(old.rules, cur.rules).map { .saveRule($0) }
            changes += new(old.cards, cur.cards).map { .saveCard($0) } + new(old.tasks, cur.tasks).map { .saveTask($0) }
            for (key, a, b) in [("settings", old.settings, cur.settings), ("templates", old.templates, cur.templates), ("times", old.times, cur.times)] where a != b { changes.append(.setValue(key, a)) }
            return changes
        }
        start() // today's repeats, and anything else due since that backup
    }

    public func exportSpreadsheet() async throws -> Data {
        await settled()
        let a = try await repository.everything()
        return Data(Spreadsheet.csv(cards: a.cards, tasks: a.tasks, labels: a.labels, rules: a.rules, times: times, now: now, calendar: clock.calendar).utf8)
    }

    public func exportData() async throws -> Data { await settled(); return try await repository.everything().json() }
}
