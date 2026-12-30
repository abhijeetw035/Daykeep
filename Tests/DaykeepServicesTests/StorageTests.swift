import DaykeepDomain
import Foundation
import Testing
@testable import DaykeepServices

let cal = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Kolkata")!; return c }()
let today = LocalDate("2026-12-17")!
let now = today.at(TimeOfDay(10)!, calendar: cal)

func tempHome() -> AppPaths { AppPaths(home: FileManager.default.temporaryDirectory.appending(path: "daykeep-test-\(UUID())")) }
func dayCard(_ day: LocalDate = today, title: String = "") -> Card { Card(kind: .day, day: day, title: title, createdAt: now) }
func item(_ text: String, in card: Card, done: Date? = nil) -> TaskItem { TaskItem(cardID: card.id, text: text, doneAt: done, originDay: card.day ?? today, createdAt: now) }

@Suite struct RepositoryTests {
    @Test func everyFieldSurvives() async throws {
        let repo = try SQLiteRepository(url: nil), l = UUID()
        let c = Card(kind: .day, day: today, laneLabelID: l, title: "T", body: "B\nB", labelIDs: [l, UUID()], pinned: true, archived: false, color: .mint, order: 3.5, createdAt: now, updatedAt: now.addingTimeInterval(0.1234567))
        let t = TaskItem(cardID: c.id, parentID: UUID(), text: "Don't \"quote\" 🎉", doneAt: now, priority: .high, priorityIsManual: true, blocker: true, labelIDs: [l], remindAt: now, remindedAt: now, ruleID: UUID(), originDay: today.adding(days: -3), snoozedUntil: now, createdAt: now, touchedAt: now, order: 7)
        let r = Rule(text: "r", frequency: .weekly([.monday, .friday]), time: TimeOfDay(9, 5), priority: .low, blocker: true, labelIDs: [l], start: today, lastMade: today), label = TaskLabel(id: l, name: "work", color: .sage, countsAsWork: false, keywords: ["a"])
        try await repo.apply([.saveCard(c), .saveTask(t), .saveRule(r), .saveLabel(label), .setValue("k", Data([1, 2]))])
        #expect(try await repo.card(c.id) == CardWithTasks(c, [t]))
        #expect(try await repo.rules() == [r])
        #expect(try await repo.labels() == [label])
        #expect(try await repo.value("k") == Data([1, 2]))
    }

    @Test func undoRestoresExactly() async throws {
        let repo = try SQLiteRepository(url: nil), c = dayCard(), t = item("a", in: c), u = item("b", in: c), l = TaskLabel(name: "x", color: .fog)
        try await repo.apply([.saveCard(c), .saveTask(t), .saveTask(u), .saveLabel(l)])
        let before = try await repo.everything()
        var renamed = t; renamed.rename("changed", at: now)
        let undo = try await repo.apply([.saveTask(renamed), .deleteLabel(l.id), .setValue("n", Data([1])), .saveTask(item("new", in: c)), .deleteCard(c.id)])
        #expect(try await repo.card(c.id) == nil)
        let redo = try await repo.apply(undo)
        #expect(try await repo.everything() == before)
        try await repo.apply(redo)
        #expect(try await repo.card(c.id) == nil)
        #expect(try await repo.labels().isEmpty)
    }

    @Test func aFailedChangeSavesNothing() async throws {
        let repo = try SQLiteRepository(url: nil), c = dayCard()
        await #expect(throws: StorageError.self) { try await repo.apply([.saveCard(c), .saveTask(item("orphan", in: dayCard()))]) }
        #expect(try await repo.card(c.id) == nil)
    }

    @Test func queriesPickTheRightCards() async throws {
        let repo = try SQLiteRepository(url: nil), old = dayCard(today.adding(days: -5)), cur = dayCard(), note = Card(kind: .note, title: "Note", createdAt: now)
        var archived = Card(kind: .note, title: "Old note", createdAt: now), trashed = dayCard(today.adding(days: -2)); archived.archived = true; trashed.trashedAt = now
        var ring = item("ring", in: cur); ring.remind(at: now, now: now)
        try await repo.apply([old, cur, note, archived, trashed].map { .saveCard($0) } + [.saveTask(item("late", in: old)), .saveTask(item("done", in: old, done: now)), .saveTask(item("binned", in: trashed)), .saveTask(ring)])
        #expect(Set(try await repo.board(from: today.adding(days: -3)).map(\.id)) == [cur.id, note.id])
        #expect(try await repo.openTasks(before: today).map(\.task.text) == ["late"])
        #expect(try await repo.archive(limit: 10, offset: 0).map(\.id) == [archived.id])
        #expect(try await repo.trash().map(\.id) == [trashed.id])
        #expect(try await repo.withReminders().map(\.text) == ["ring"])
        #expect(try await repo.cards(in: today.adding(days: -6)...today).map(\.id) == [old.id, cur.id])
    }

    @Test func search() async throws {
        let repo = try SQLiteRepository(url: nil), a = dayCard(title: "Release"), b = Card(kind: .note, title: "Groceries", body: "oat milk", createdAt: now)
        var t = item("Fix the QZX rounding bug", in: a)
        try await repo.apply([.saveCard(a), .saveCard(b), .saveTask(t)])
        func find(_ s: String) async throws -> [UUID] { try await repo.search(s, limit: 10).map(\.id) }
        #expect(try await find("round") == [a.id])
        #expect(try await find("bug release") == [a.id])
        #expect(try await find("MILK") == [b.id])
        #expect(try await find("QZ") == [a.id])
        #expect(try await find("milk bug").isEmpty)
        #expect(try await find("\"quo").isEmpty)
        #expect(try await find("%").isEmpty == false)
        t.rename("Something else", at: now); try await repo.apply([.saveTask(t)])
        #expect(try await find("round").isEmpty)
        #expect(try await find("something") == [a.id])
        try await repo.apply([.deleteCard(a.id)]); #expect(try await find("something").isEmpty)
    }
}

@Suite struct DataStoreTests {
    static let v1 = """
    {"n_1":{"id":"n_1","title":"17 Dec","day":"2026-12-17","created":1765900000000,"order":1765900000000,"tasks":[
       {"id":"t_1","text":"Don't slip","done":false,"pri":"high","priManual":true,"created":1765600000000,"carriedFrom":"2026-12-12","labels":["l_1"],"remindAt":1765700000000,"notified":true},
       {"id":"t_2","text":"Finished","done":true,"doneAt":1765950000000,"pri":"low","created":1765900000000,"ruleId":"r_1"}]},
     "n_2":{"id":"n_2","title":"Ideas","body":"text","created":1765000000000,"pinned":true,"color":"mint","tasks":[{"id":"t_3","text":"Dated","done":false,"due":"2026-12-20","created":1765000000000}]},
     "n_3":{"id":"n_3","title":"Week of 7–11 Dec","kind":"summary","body":"Finished: 3","created":1765000000000,"tasks":[]},
     "n_4":{"id":"n_4","title":"Custom","day":"2026-12-10","created":1765000000000,"trashed":true,"tasks":[]}, "bad":{"nonsense":1},
     "meta":{"id":"meta","labels":[{"id":"l_1","name":"work","color":"sage"}],"rules":[{"id":"r_1","text":"Standup","freq":"custom","days":[1,3],"time":"10:25","start":"2026-12-01","lastMade":"2026-12-17"}],"settings":{"archiveDays":7,"morningAt":"08:15"}}}
    """

    @Test func v1ComesOverOnce() async throws {
        let paths = tempHome(); try FileManager.default.createDirectory(at: paths.support, withIntermediateDirectories: true)
        try Data(Self.v1.utf8).write(to: paths.support.appending(path: "data.json"))
        let (repo, events) = try await DataStore.open(paths, calendar: cal)
        #expect(events == [.importedV1(cards: 5, tasks: 3)])
        let all = try await repo.everything(), day = try #require(all.cards.first { $0.day == today }), tasks = all.tasks.filter { $0.cardID == day.id }, label = try #require(all.labels.first)
        #expect(day.title == "" && day.kind == .day && tasks.map(\.text) == ["Don't slip", "Finished"])
        #expect(tasks[0].originDay == LocalDate("2026-12-12") && tasks[0].priorityIsManual && tasks[0].labelIDs == [label.id] && tasks[0].remindedAt != nil && tasks[1].done && tasks[1].ruleID == all.rules[0].id)
        #expect(all.rules[0].frequency == .weekly([.monday, .wednesday]) && all.rules[0].time == TimeOfDay(10, 25))
        #expect(all.cards.contains { $0.kind == .summary } && all.cards.contains { $0.title == "Custom" && $0.trashedAt != nil } && all.cards.contains { $0.title == "Ideas" && $0.pinned && $0.color == .mint })
        #expect(all.tasks.first { $0.text == "Dated" }.flatMap { t in all.cards.first { $0.id == t.cardID }?.day } == LocalDate("2026-12-20"))
        let settings = try JSONDecoder().decode(AppSettings.self, from: try #require(try await repo.value("settings")))
        #expect(settings.archiveAfterDays == 7 && settings.morningAt == TimeOfDay(8, 15))
        #expect(FileManager.default.fileExists(atPath: paths.support.appending(path: "data.v1.json").path))
        await repo.close()
        #expect(try await DataStore.open(paths, calendar: cal).1.isEmpty)
    }

    @Test func damageIsRestoredFromTheLatestBackup() async throws {
        let paths = tempHome(), (repo, _) = try await DataStore.open(paths, calendar: cal), backups = BackupService(folder: paths.backups)
        try await repo.apply([.saveCard(dayCard(title: "first"))]); try await backups.backUp(repo, today: today.adding(days: -7))
        try await repo.apply([.saveCard(dayCard(title: "second"))]); try await backups.backUp(repo, today: today)
        await repo.close()
        for s in ["-wal", "-shm"] { try? FileManager.default.removeItem(atPath: paths.database.path + s) }
        try Data(repeating: 7, count: 8192).write(to: paths.database)
        // Left alone, with nothing new next to it, however often it is tried.
        let before = try FileManager.default.contentsOfDirectory(atPath: paths.support.path)
        for _ in 0..<2 { do { _ = try await DataStore.open(paths, calendar: cal); Issue.record("opened") } catch let e as DataStore.Unreadable { #expect(e.file == paths.database && e.backup?.url.lastPathComponent == "daykeep2-week-of-2026-12-14.sqlite") } }
        #expect(try Data(contentsOf: paths.database) == Data(repeating: 7, count: 8192) && FileManager.default.contentsOfDirectory(atPath: paths.support.path) == before && !paths.isNew)
        let (fixed, events) = try await DataStore.recover(paths, calendar: cal)
        #expect(events == [.restored(from: "daykeep2-week-of-2026-12-14.sqlite")])
        #expect(Set(try await fixed.everything().cards.map(\.title)) == ["first", "second"])
        #expect(try await fixed.search("second", limit: 5).count == 1)
        #expect(try FileManager.default.contentsOfDirectory(atPath: paths.support.path).contains("daykeep.unreadable-\(LocalDate(Date())).sqlite") && Data(contentsOf: paths.support.appending(path: "daykeep.unreadable-\(LocalDate(Date())).sqlite")) == Data(repeating: 7, count: 8192))
    }

    /// Damaged in the middle, with changes still waiting in the -wal file: not a byte may change.
    @Test func aHalfDamagedFileIsLeftAlone() async throws {
        let paths = tempHome(); #expect(paths.isNew)
        do { let (repo, _) = try await DataStore.open(paths, calendar: cal); try await repo.apply((0..<400).map { .saveCard(dayCard(title: "card \($0) \(String(repeating: "x", count: 200))")) }); await repo.close() }
        var bytes = try Data(contentsOf: paths.database); for i in stride(from: 4096 * 3, to: bytes.count, by: 4096) { bytes.replaceSubrange(i..<(i + 200), with: Data(repeating: 9, count: 200)) }; try bytes.write(to: paths.database)
        await #expect(throws: DataStore.Unreadable.self) { try await DataStore.open(paths, calendar: cal) }
        #expect(try Data(contentsOf: paths.database) == bytes && !paths.isNew)
        try Data().write(to: paths.database); await #expect(throws: DataStore.Unreadable.self) { try await DataStore.open(paths, calendar: cal) }; #expect(try Data(contentsOf: paths.database).isEmpty)
        let (_, events) = try await DataStore.recover(paths, calendar: cal); #expect(events == [.restored(from: nil)])
    }

    /// Twice on one day: both files are kept, with their -wal files.
    @Test func unreadableFilesNeverReplaceEachOther() async throws {
        let paths = tempHome(), day = LocalDate(Date()); try FileManager.default.createDirectory(at: paths.support, withIntermediateDirectories: true)
        for n in [UInt8(1), 2] {
            for s in ["", "-wal"] { try Data(repeating: n, count: 5000).write(to: URL(filePath: paths.database.path + s)) }
            let (repo, _) = try await DataStore.recover(paths, calendar: cal); await repo.close()
        }
        for (name, n) in [("", UInt8(1)), ("-2", 2)] { for s in ["", "-wal"] { #expect(try Data(contentsOf: paths.support.appending(path: "daykeep.unreadable-\(day)\(name).sqlite\(s)")) == Data(repeating: n, count: 5000)) } }
    }

    @Test func anUnreadableVersion1FileIsLeftAlone() async throws {
        let paths = tempHome(); try FileManager.default.createDirectory(at: paths.support, withIntermediateDirectories: true)
        let old = paths.support.appending(path: "data.json"); try Data("not json".utf8).write(to: old)
        await #expect(throws: DataStore.Unreadable.self) { try await DataStore.open(paths, calendar: cal) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: paths.support.path) == ["data.json"] && String(contentsOf: old, encoding: .utf8) == "not json" && !paths.isNew)
        let (_, events) = try await DataStore.recover(paths, calendar: cal); #expect(events == [.restored(from: nil)])
        #expect(try String(contentsOf: paths.support.appending(path: "data.unreadable-\(LocalDate(Date())).json"), encoding: .utf8) == "not json")
    }

    @Test func backupsKeepEightWeeksAndLeaveV1FilesAlone() async throws {
        let paths = tempHome(), (repo, _) = try await DataStore.open(paths, calendar: cal), backups = BackupService(folder: paths.backups)
        try FileManager.default.createDirectory(at: paths.backups, withIntermediateDirectories: true)
        let v1 = paths.backups.appending(path: "daykeep-week-of-2026-01-05.json"); try Data("{}".utf8).write(to: v1)
        for w in 0..<10 { try await backups.backUp(repo, today: today.adding(days: -7 * w)) }
        try await backups.backUp(repo, today: today)
        #expect(backups.files("sqlite").count == 8 && backups.files("json").count == 8 && FileManager.default.fileExists(atPath: v1.path) && backups.lastBackup != nil)
    }

    @Test func importReusesLabelsByName() async throws {
        let repo = try SQLiteRepository(url: nil), mine = TaskLabel(name: "work", color: .coral)
        try await repo.apply([.saveLabel(mine)])
        for _ in 0..<2 { try await repo.apply(Archive.read(Data(Self.v1.utf8), calendar: cal).merging(into: repo.labels())) }
        let all = try await repo.everything()
        #expect(all.labels == [mine] && all.tasks.count == 3 && all.tasks.first { $0.text == "Don't slip" }?.labelIDs == [mine.id])
        #expect(try Archive.read(all.json()) == all)
        #expect(throws: (any Error).self) { try Archive.read(Data("[1]".utf8)) }
        #expect(throws: StorageError.notADaykeepFile) { try Archive.read(Data("{\"a\":1}".utf8)) }
    }
}
