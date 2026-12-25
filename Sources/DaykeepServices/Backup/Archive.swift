import DaykeepDomain
import Foundation

/// The readable export. Import accepts this, and the v1 app's backup and data files.
public struct Archive: Codable, Equatable, Sendable {
    public var app = "daykeep"
    public var version = 2
    public var cards: [Card], tasks: [TaskItem], labels: [TaskLabel], rules: [Rule]
    public var settings: Data?
    /// Missing in files from before 3.0.
    public var templates: Data?, times: Data?

    public init(cards: [Card] = [], tasks: [TaskItem] = [], labels: [TaskLabel] = [], rules: [Rule] = [], settings: Data? = nil, templates: Data? = nil, times: Data? = nil) {
        self.cards = cards; self.tasks = tasks; self.labels = labels; self.rules = rules; self.settings = settings; self.templates = templates; self.times = times
    }

    public static func read(_ data: Data, calendar: Calendar = .current) throws -> Archive {
        if let a = try? JSONDecoder().decode(Archive.self, from: data), a.app == "daykeep" { return a }
        return try V1Migrator(calendar: calendar).read(data)
    }

    public func json() throws -> Data {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try e.encode(self)
    }

    /// Adds to what is there. A label that already exists by name is reused, so tasks keep their labels.
    public func merging(into current: [TaskLabel]) -> [Change] {
        var renamed: [UUID: UUID] = [:]
        let added = labels.filter { l in
            guard let same = current.first(where: { $0.id == l.id || $0.name == l.name }) else { return true }
            renamed[l.id] = same.id
            return false
        }
        let map = { (ids: [UUID]) in ids.map { renamed[$0] ?? $0 } }
        return added.map { .saveLabel($0) }
            + rules.map { var r = $0; r.labelIDs = map(r.labelIDs); return .saveRule(r) }
            + cards.map { var c = $0; c.labelIDs = map(c.labelIDs); c.laneLabelID = c.laneLabelID.map { renamed[$0] ?? $0 }; return .saveCard(c) }
            + tasks.map { var t = $0; t.setLabels(map(t.labelIDs)); return .saveTask(t) }
    }
}
