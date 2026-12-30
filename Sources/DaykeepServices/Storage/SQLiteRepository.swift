import DaykeepDomain
import Foundation

public actor SQLiteRepository: TaskRepository {
    private let db: Database
    private let encoder = JSONEncoder(), decoder = JSONDecoder()

    /// Pass `nil` for a database in memory, which tests use.
    public init(url: URL?) throws {
        db = try Database(path: url?.path ?? ":memory:")
        do {
            try db.execute("PRAGMA journal_mode = WAL; PRAGMA synchronous = NORMAL; PRAGMA foreign_keys = ON; PRAGMA cache_size = -1000;")
            guard try db.query("PRAGMA quick_check(1)", row: { $0.text(0) }) == ["ok"] else { throw StorageError.damaged }
        } catch { db.abandon(); throw error }
        try Schema.migrate(db)
    }

    public func close() { try? db.execute("PRAGMA optimize"); db.close() }

    /// A complete copy that can be opened as it is.
    public func copy(to url: URL) throws { try db.run("VACUUM INTO ?", [.text(url.path)]) }

    // MARK: Reading

    private static let cardColumns = "c.id, c.kind, c.day, c.lane_label_id, c.title, c.body, c.label_ids, c.pinned, c.archived, c.trashed_at, c.color, c.sort, c.created_at, c.updated_at"
    private static let taskColumns = "t.id, t.card_id, t.parent_id, t.text, t.done_at, t.priority, t.priority_manual, t.blocker, t.label_ids, t.remind_at, t.reminded_at, t.rule_id, t.origin_day, t.snoozed_until, t.created_at, t.touched_at, t.sort"

    private func card(_ r: Database.Row) -> Card {
        Card(id: r.uuid(0)!, kind: .init(rawValue: r.text(1)) ?? .note, day: r.optionalText(2).flatMap { LocalDate($0) }, laneLabelID: r.uuid(3), title: r.text(4), body: r.text(5), labelIDs: r.uuids(6),
             pinned: r.bool(7), archived: r.bool(8), trashedAt: r.date(9), color: r.optionalText(10).flatMap(CardColor.init(rawValue:)), order: r.real(11), createdAt: r.date(12)!, updatedAt: r.date(13)!)
    }

    private func task(_ r: Database.Row) -> TaskItem {
        TaskItem(id: r.uuid(0)!, cardID: r.uuid(1)!, parentID: r.uuid(2), text: r.text(3), doneAt: r.date(4), priority: Priority(rawValue: r.int(5)) ?? .mid, priorityIsManual: r.bool(6), blocker: r.bool(7),
                 labelIDs: r.uuids(8), remindAt: r.date(9), remindedAt: r.date(10), ruleID: r.uuid(11), originDay: LocalDate(r.text(12))!, snoozedUntil: r.date(13), createdAt: r.date(14)!, touchedAt: r.date(15)!, order: r.real(16))
    }

    /// `filter` picks cards; their tasks come in one more query, not one per card.
    private func load(_ filter: String, _ values: [Database.Value] = [], order: String = "c.pinned DESC, c.sort DESC", page: String = "") throws -> [CardWithTasks] {
        let cards = try db.query("SELECT \(Self.cardColumns) FROM cards c WHERE \(filter) ORDER BY \(order) \(page)", values, row: card)
        let tasks = try db.query("SELECT \(Self.taskColumns) FROM tasks t WHERE t.card_id IN (SELECT c.id FROM cards c WHERE \(filter) ORDER BY \(order) \(page)) ORDER BY t.sort, t.rid", values, row: task)
        let byCard = Dictionary(grouping: tasks, by: \.cardID)
        return cards.map { CardWithTasks($0, byCard[$0.id] ?? []) }
    }

    private static let live = "c.archived = 0 AND c.trashed_at IS NULL"

    public func board(from day: LocalDate) throws -> [CardWithTasks] { try load("\(Self.live) AND c.kind != 'summary' AND (c.day IS NULL OR c.pinned = 1 OR c.day >= ?)", [.text(day.description)]) }
    public func cards(in days: ClosedRange<LocalDate>) throws -> [CardWithTasks] {
        try load("c.trashed_at IS NULL AND c.day BETWEEN ? AND ?", [.text(days.lowerBound.description), .text(days.upperBound.description)], order: "c.day, c.sort")
    }
    public func card(_ id: UUID) throws -> CardWithTasks? { try load("c.id = ?", [.uuid(id)]).first }
    public func archive(limit: Int, offset: Int) throws -> [CardWithTasks] {
        try load("c.archived = 1 AND c.trashed_at IS NULL", order: "COALESCE(c.day, '') DESC, c.sort DESC", page: "LIMIT \(limit) OFFSET \(offset)")
    }
    public func completed(from: Date, to: Date) throws -> [TaskItem] {
        try db.query("SELECT \(Self.taskColumns) FROM tasks t JOIN cards c ON c.id = t.card_id WHERE t.done_at >= ? AND t.done_at < ? AND c.trashed_at IS NULL ORDER BY t.done_at", [.date(from), .date(to)], row: task)
    }
    public func summaries() throws -> [CardWithTasks] { try load("c.kind = 'summary' AND c.trashed_at IS NULL", order: "c.created_at DESC") }
    public func cards(label: UUID, hidden: Bool) throws -> [CardWithTasks] {
        let like = Database.Value.text("%\(label.uuidString)%")
        return try load("\(hidden ? "1" : Self.live) AND (c.label_ids LIKE ? OR c.lane_label_id = ? OR c.id IN (SELECT card_id FROM tasks WHERE label_ids LIKE ?))", [like, .uuid(label), like])
    }
    public func finishedCards(before day: LocalDate) throws -> [UUID] {
        try db.query("SELECT id FROM cards c WHERE c.archived = 1 AND c.pinned = 0 AND c.day < ? AND NOT EXISTS (SELECT 1 FROM tasks WHERE card_id = c.id AND done_at IS NULL AND rule_id IS NULL)", [.text(day.description)]) { $0.uuid(0)! }
    }
    public func trash() throws -> [CardWithTasks] { try load("c.trashed_at IS NOT NULL", order: "c.trashed_at DESC") }

    public func openTasks(before day: LocalDate) throws -> [DatedTask] {
        try db.query("SELECT \(Self.taskColumns), c.day FROM tasks t JOIN cards c ON c.id = t.card_id WHERE t.done_at IS NULL AND c.day < ? AND c.trashed_at IS NULL ORDER BY t.sort", [.text(day.description)]) {
            DatedTask(day: LocalDate($0.text(17))!, task: task($0))
        }
    }

    public func tasks(rule: UUID) throws -> [TaskItem] { try db.query("SELECT \(Self.taskColumns) FROM tasks t WHERE t.rule_id = ?", [.uuid(rule)], row: task) }
    public func tasks(label: UUID) throws -> [TaskItem] { try db.query("SELECT \(Self.taskColumns) FROM tasks t WHERE t.label_ids LIKE ?", [.text("%\(label.uuidString)%")], row: task) }
    public func days(using text: String, since day: LocalDate) throws -> [LocalDate] {
        try db.query("SELECT DISTINCT origin_day FROM tasks WHERE text = ? COLLATE NOCASE AND rule_id IS NULL AND origin_day >= ?", [.text(text), .text(day.description)]) { LocalDate($0.text(0))! }
    }

    public func withReminders() throws -> [TaskItem] {
        try db.query("SELECT \(Self.taskColumns) FROM tasks t JOIN cards c ON c.id = t.card_id WHERE t.remind_at IS NOT NULL AND t.done_at IS NULL AND c.trashed_at IS NULL ORDER BY t.remind_at", row: task)
    }

    public func search(_ text: String, limit: Int) throws -> [CardWithTasks] {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return [] }
        // Every word has to be somewhere on the card. The index needs three letters; shorter words are looked for directly.
        let filter = words.map { w in
            w.count >= 3 ? "(c.rid IN (SELECT rowid FROM cards_fts WHERE cards_fts MATCH ?) OR c.id IN (SELECT card_id FROM tasks WHERE rid IN (SELECT rowid FROM tasks_fts WHERE tasks_fts MATCH ?)))"
                         : "(c.title LIKE ? OR c.id IN (SELECT card_id FROM tasks WHERE text LIKE ?))"
        }.joined(separator: " AND ")
        let values = words.flatMap { w -> [Database.Value] in
            let v = Database.Value.text(w.count >= 3 ? "\"\(w.replacingOccurrences(of: "\"", with: "\"\""))\"" : "%\(w.filter { $0 != "%" && $0 != "_" })%")
            return [v, v]
        }
        return try load("c.trashed_at IS NULL AND \(filter)", values, order: "c.archived, COALESCE(c.day, '9') DESC, c.sort DESC", page: "LIMIT \(limit)")
    }

    public func labels() throws -> [TaskLabel] { try db.query("SELECT json FROM labels") { try decoder.decode(TaskLabel.self, from: $0.data(0)) }.sorted { ($0.order, $0.name) < ($1.order, $1.name) } }
    public func rules() throws -> [Rule] { try db.query("SELECT json FROM rules ORDER BY rowid") { try decoder.decode(Rule.self, from: $0.data(0)) } }
    public func value(_ key: String) throws -> Data? { try db.query("SELECT value FROM kv WHERE key = ?", [.text(key)]) { $0.data(0) }.first }

    public func everything() throws -> Archive {
        let cards = try load("1")
        return Archive(cards: cards.map(\.card), tasks: cards.flatMap(\.tasks), labels: try labels(), rules: try rules(), settings: try value("settings"), templates: try value("templates"), times: try value("times"))
    }

    // MARK: Writing

    @discardableResult public func apply(_ changes: [Change]) throws -> [Change] {
        guard !changes.isEmpty else { return [] }
        return try db.transaction {
            var undo: [Change] = []
            for change in changes { undo.insert(contentsOf: try inverse(of: change), at: 0); try write(change) }
            return undo
        }
    }

    private func inverse(of change: Change) throws -> [Change] {
        switch change {
        case .saveCard(let c): return [try card(c.id).map { .saveCard($0.card) } ?? .deleteCard(c.id)]
        case .deleteCard(let id): return try card(id).map { [.saveCard($0.card)] + $0.tasks.map { .saveTask($0) } } ?? []
        case .saveTask(let t): return [try task(t.id).map { .saveTask($0) } ?? .deleteTask(t.id)]
        case .deleteTask(let id): return try task(id).map { [.saveTask($0)] } ?? []
        case .saveLabel(let l): return [try labels().first { $0.id == l.id }.map { .saveLabel($0) } ?? .deleteLabel(l.id)]
        case .deleteLabel(let id): return try labels().first { $0.id == id }.map { [.saveLabel($0)] } ?? []
        case .saveRule(let r): return [try rules().first { $0.id == r.id }.map { .saveRule($0) } ?? .deleteRule(r.id)]
        case .deleteRule(let id): return try rules().first { $0.id == id }.map { [.saveRule($0)] } ?? []
        case .setValue(let key, _): return [.setValue(key, try value(key))]
        }
    }

    public func task(_ id: UUID) throws -> TaskItem? { try db.query("SELECT \(Self.taskColumns) FROM tasks t WHERE t.id = ?", [.uuid(id)], row: task).first }

    private func write(_ change: Change) throws {
        switch change {
        case .saveCard(let c):
            try upsert("cards", ["id", "kind", "day", "lane_label_id", "title", "body", "label_ids", "pinned", "archived", "trashed_at", "color", "sort", "created_at", "updated_at"],
                       [.uuid(c.id), .text(c.kind.rawValue), .string(c.day?.description), .uuid(c.laneLabelID), .text(c.title), .text(c.body), .uuids(c.labelIDs), .bool(c.pinned), .bool(c.archived), .date(c.trashedAt),
                        .string(c.color?.rawValue), .real(c.order), .date(c.createdAt), .date(c.updatedAt)])
        case .saveTask(let t):
            try upsert("tasks", ["id", "card_id", "parent_id", "text", "done_at", "priority", "priority_manual", "blocker", "label_ids", "remind_at", "reminded_at", "rule_id", "origin_day", "snoozed_until", "created_at", "touched_at", "sort"],
                       [.uuid(t.id), .uuid(t.cardID), .uuid(t.parentID), .text(t.text), .date(t.doneAt), .int(t.priority.rawValue), .bool(t.priorityIsManual), .bool(t.blocker), .uuids(t.labelIDs), .date(t.remindAt),
                        .date(t.remindedAt), .uuid(t.ruleID), .text(t.originDay.description), .date(t.snoozedUntil), .date(t.createdAt), .date(t.touchedAt), .real(t.order)])
        case .saveLabel(let l): try upsert("labels", ["id", "json"], [.uuid(l.id), .blob(try encoder.encode(l))])
        case .saveRule(let r): try upsert("rules", ["id", "json"], [.uuid(r.id), .blob(try encoder.encode(r))])
        case .setValue(let key, let data?): try upsert("kv", ["key", "value"], [.text(key), .blob(data)])
        case .deleteCard(let id): try db.run("DELETE FROM cards WHERE id = ?", [.uuid(id)])
        case .deleteTask(let id): try db.run("DELETE FROM tasks WHERE id = ?", [.uuid(id)])
        case .deleteLabel(let id): try db.run("DELETE FROM labels WHERE id = ?", [.uuid(id)])
        case .deleteRule(let id): try db.run("DELETE FROM rules WHERE id = ?", [.uuid(id)])
        case .setValue(let key, nil): try db.run("DELETE FROM kv WHERE key = ?", [.text(key)])
        }
    }

    private func upsert(_ table: String, _ columns: [String], _ values: [Database.Value]) throws {
        let set = columns.dropFirst().map { "\($0) = excluded.\($0)" }.joined(separator: ", ")
        try db.run("INSERT INTO \(table)(\(columns.joined(separator: ", "))) VALUES (\(columns.map { _ in "?" }.joined(separator: ", "))) ON CONFLICT(\(columns[0])) DO UPDATE SET \(set)", values)
    }
}
