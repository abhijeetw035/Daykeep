import DaykeepDomain
import Foundation

/// Where Daykeep keeps things. Set `DAYKEEP_HOME` to run against a separate folder.
public struct AppPaths: Sendable {
    public let support: URL, backups: URL
    public init(support: URL, backups: URL) { self.support = support; self.backups = backups }
    public init(home: URL) { self.init(support: home.appending(path: "Support"), backups: home.appending(path: "Backups")) }

    public static var isOverridden: Bool { ProcessInfo.processInfo.environment["DAYKEEP_HOME"] != nil }
    /// "Daykeep Test", built by scripts/build-test-copy.sh. It has its own name, data, settings and reminders.
    public static var isTestCopy: Bool {
        #if DAYKEEP_TEST
        true
        #else
        false
        #endif
    }
    public static var standard: AppPaths {
        if let home = ProcessInfo.processInfo.environment["DAYKEEP_HOME"] { return AppPaths(home: URL(filePath: home)) }
        if isTestCopy { return AppPaths(home: .applicationSupportDirectory.appending(path: "Daykeep Test")) }
        return AppPaths(support: .applicationSupportDirectory.appending(path: "Daykeep"), backups: .documentsDirectory.appending(path: "Daykeep Backups"))
    }
    public var database: URL { support.appending(path: "daykeep.sqlite") }
    /// Nothing of Daykeep's is here: no tasks in any version, and none set aside. If that can't be found out, it isn't new.
    public var isNew: Bool {
        guard FileManager.default.fileExists(atPath: support.path) else { return true }
        guard let all = try? FileManager.default.contentsOfDirectory(atPath: support.path) else { return false }
        return !all.contains { $0.hasPrefix("daykeep") || $0.hasPrefix("data") }
    }
    var v1Data: URL { support.appending(path: "data.json") }
    /// The version 1 file, or the copy kept when it was imported.
    public var oldData: URL? { [support.appending(path: "data.v1.json"), v1Data].first { FileManager.default.fileExists(atPath: $0.path) } }
}

/// Opens the data at launch, and brings v1 data over once. A file that can't be read is left exactly as it is until you choose.
public enum DataStore {
    public enum Event: Equatable, Sendable {
        case importedV1(cards: Int, tasks: Int)
        case restored(from: String?)
        case v1Unreadable
    }

    /// There is a file, but it can't be read. It has not been changed.
    public struct Unreadable: Error, Equatable, Sendable { public let file: URL, reason: String, backup: BackupFile? }

    public static func open(_ paths: AppPaths, calendar: Calendar = .current) async throws -> (SQLiteRepository, [Event]) {
        try FileManager.default.createDirectory(at: paths.support, withIntermediateDirectories: true)
        var events: [Event] = []
        let repository: SQLiteRepository
        let size = try? FileManager.default.attributesOfItem(atPath: paths.database.path)[.size] as? Int
        // An empty file would be filled in without a word, as if there had never been any tasks.
        if size == 0 { throw unreadable(paths, "The file is empty.") }
        // The same for a version 1 file, before a new empty file is made next to it.
        if size == nil, FileManager.default.fileExists(atPath: paths.v1Data.path) {
            do { _ = try V1Migrator(calendar: calendar).read(try Data(contentsOf: paths.v1Data)) }
            catch { throw Unreadable(file: paths.v1Data, reason: "It comes from the first web version, and Daykeep doesn’t understand what is in it.", backup: usable(paths)) }
        }
        do { repository = try SQLiteRepository(url: paths.database) }
        catch where FileManager.default.fileExists(atPath: paths.database.path) && size != nil {
            throw unreadable(paths, error as? StorageError == .damaged ? "The file is damaged." : "macOS says: \((error as? StorageError).map { if case .sqlite(_, let m) = $0 { m } else { "\($0)" } } ?? error.localizedDescription).")
        }
        if try await repository.value("v1") == nil, FileManager.default.fileExists(atPath: paths.v1Data.path) {
            do {
                let data = try Data(contentsOf: paths.v1Data), v1 = try V1Migrator(calendar: calendar).read(data)
                let copy = paths.support.appending(path: "data.v1.json")
                if !FileManager.default.fileExists(atPath: copy.path) { try data.write(to: copy, options: .atomic) }
                // All in one transaction: a failure leaves nothing half imported, and it is tried again next time.
                try await repository.apply(v1.merging(into: try await repository.labels()) + [.setValue("settings", v1.settings), .setValue("v1", Data("done".utf8))])
                events.append(.importedV1(cards: v1.cards.count, tasks: v1.tasks.count))
            } catch { events.append(.v1Unreadable) }
        }
        return (repository, events)
    }

    private static func unreadable(_ paths: AppPaths, _ reason: String) -> Unreadable { Unreadable(file: paths.database, reason: reason, backup: usable(paths)) }
    private static func usable(_ paths: AppPaths) -> BackupFile? { BackupService(folder: paths.backups).all.first { (try? SQLiteRepository(url: $0.url)) != nil } }

    /// Only when you chose it: goes on with the latest backup, or with an empty file if there is none. The unreadable file is kept.
    public static func recover(_ paths: AppPaths, calendar: Calendar = .current) async throws -> (SQLiteRepository, [Event]) {
        let backup = usable(paths), files = FileManager.default, new = paths.support.appending(path: "restoring.sqlite")
        // The backup is copied first. If that fails, for example because the disk is full, nothing has been moved yet.
        if let backup { try? files.removeItem(at: new); try files.copyItem(at: backup.url, to: new) }
        try setAside(files.fileExists(atPath: paths.database.path) ? paths.database : paths.v1Data)
        if backup != nil { try files.moveItem(at: new, to: paths.database) }
        let (repository, events) = try await open(paths, calendar: calendar)
        return (repository, events + [.restored(from: backup?.url.lastPathComponent)])
    }

    /// Unreadable data is moved, never deleted or written over, to a name with the date: "daykeep.unreadable-2026-12-29.sqlite".
    /// The -wal and -shm files belong with it.
    private static func setAside(_ file: URL) throws {
        let files = FileManager.default, parts = ["", "-wal", "-shm"], base = "\(file.deletingPathExtension().path).unreadable-\(LocalDate(Date()))", end = file.pathExtension
        let name = ([base] + (2...).lazy.prefix(999).map { "\(base)-\($0)" }).first { b in !parts.contains { files.fileExists(atPath: "\(b).\(end)\($0)") } } ?? "\(base)-\(UUID())"
        for p in parts where files.fileExists(atPath: file.path + p) { try files.moveItem(atPath: file.path + p, toPath: "\(name).\(end)\(p)") }
    }
}
