import Foundation

/// Numbered steps. A new version adds a step; a released step is never edited.
enum Schema {
    static let steps = [
        // `rid` is fixed, unlike a hidden rowid, so the search index stays right after VACUUM.
        """
        CREATE TABLE cards(rid INTEGER PRIMARY KEY, id TEXT NOT NULL UNIQUE, kind TEXT NOT NULL, day TEXT, lane_label_id TEXT, title TEXT NOT NULL, body TEXT NOT NULL,
          label_ids TEXT NOT NULL, pinned INTEGER NOT NULL, archived INTEGER NOT NULL, trashed_at REAL, color TEXT, sort REAL NOT NULL, created_at REAL NOT NULL, updated_at REAL NOT NULL);
        CREATE TABLE tasks(rid INTEGER PRIMARY KEY, id TEXT NOT NULL UNIQUE, card_id TEXT NOT NULL REFERENCES cards(id) ON DELETE CASCADE, parent_id TEXT, text TEXT NOT NULL, done_at REAL,
          priority INTEGER NOT NULL, priority_manual INTEGER NOT NULL, blocker INTEGER NOT NULL, label_ids TEXT NOT NULL, remind_at REAL, reminded_at REAL, rule_id TEXT,
          origin_day TEXT NOT NULL, snoozed_until REAL, created_at REAL NOT NULL, touched_at REAL NOT NULL, sort REAL NOT NULL);
        CREATE TABLE labels(id TEXT PRIMARY KEY, json BLOB NOT NULL);
        CREATE TABLE rules(id TEXT PRIMARY KEY, json BLOB NOT NULL);
        CREATE TABLE kv(key TEXT PRIMARY KEY, value BLOB NOT NULL);
        CREATE INDEX cards_day ON cards(day, lane_label_id);
        CREATE INDEX cards_state ON cards(archived, trashed_at);
        CREATE INDEX tasks_card ON tasks(card_id);
        CREATE INDEX tasks_open ON tasks(origin_day) WHERE done_at IS NULL;
        CREATE INDEX tasks_done ON tasks(done_at) WHERE done_at IS NOT NULL;
        CREATE INDEX tasks_remind ON tasks(remind_at) WHERE remind_at IS NOT NULL AND done_at IS NULL;
        CREATE VIRTUAL TABLE cards_fts USING fts5(title, body, content='cards', content_rowid='rid', tokenize='trigram');
        CREATE VIRTUAL TABLE tasks_fts USING fts5(text, content='tasks', content_rowid='rid', tokenize='trigram');
        CREATE TRIGGER cards_ai AFTER INSERT ON cards BEGIN INSERT INTO cards_fts(rowid, title, body) VALUES (new.rid, new.title, new.body); END;
        CREATE TRIGGER cards_ad AFTER DELETE ON cards BEGIN INSERT INTO cards_fts(cards_fts, rowid, title, body) VALUES ('delete', old.rid, old.title, old.body); END;
        CREATE TRIGGER cards_au AFTER UPDATE OF title, body ON cards BEGIN
          INSERT INTO cards_fts(cards_fts, rowid, title, body) VALUES ('delete', old.rid, old.title, old.body);
          INSERT INTO cards_fts(rowid, title, body) VALUES (new.rid, new.title, new.body); END;
        CREATE TRIGGER tasks_ai AFTER INSERT ON tasks BEGIN INSERT INTO tasks_fts(rowid, text) VALUES (new.rid, new.text); END;
        CREATE TRIGGER tasks_ad AFTER DELETE ON tasks BEGIN INSERT INTO tasks_fts(tasks_fts, rowid, text) VALUES ('delete', old.rid, old.text); END;
        CREATE TRIGGER tasks_au AFTER UPDATE OF text ON tasks BEGIN
          INSERT INTO tasks_fts(tasks_fts, rowid, text) VALUES ('delete', old.rid, old.text);
          INSERT INTO tasks_fts(rowid, text) VALUES (new.rid, new.text); END;
        """,
    ]

    static func migrate(_ db: Database) throws {
        let version = try db.query("PRAGMA user_version", row: { $0.int(0) }).first ?? 0
        guard version <= steps.count else { throw StorageError.sqlite(code: 0, message: "This data was saved by a newer Daykeep. Please update the app.") }
        for (i, step) in steps.enumerated().dropFirst(version) {
            try db.transaction { try db.execute(step); try db.execute("PRAGMA user_version = \(i + 1)") }
        }
    }
}
