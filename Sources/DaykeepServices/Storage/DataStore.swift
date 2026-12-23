import DaykeepDomain
import Foundation

/// Where Daykeep keeps things. Set `DAYKEEP_HOME` to run against a separate folder.
public struct AppPaths: Sendable {
    public let support: URL, backups: URL
    public init(support: URL, backups: URL) { self.support = support; self.backups = backups }
    public init(home: URL) { self.init(support: home.appending(path: "Support"), backups: home.appending(path: "Backups")) }

    public static var isOverridden: Bool { ProcessInfo.processInfo.environment["DAYKEEP_HOME"] != nil }
    public static var standard: AppPaths {
        if let home = ProcessInfo.processInfo.environment["DAYKEEP_HOME"] { return AppPaths(home: URL(filePath: home)) }
        return AppPaths(support: .applicationSupportDirectory.appending(path: "Daykeep"), backups: .documentsDirectory.appending(path: "Daykeep Backups"))
    }
    public var database: URL { support.appending(path: "daykeep.sqlite") }
    var v1Data: URL { support.appending(path: "data.json") }
    /// The version 1 file, or the copy kept when it was imported.
    public var oldData: URL? { [support.appending(path: "data.v1.json"), v1Data].first { FileManager.default.fileExists(atPath: $0.path) } }
}

/// Opens the data at launch: repairs it from a backup if it is damaged, and brings v1 data over once.
public enum DataStore {
    public enum Event: Equatable, Sendable {
        case importedV1(cards: Int, tasks: Int)
        case restored(from: String?)
        case v1Unreadable
    }

    public static func open(_ paths: AppPaths, calendar: Calendar = .current) async throws -> (SQLiteRepository, [Event]) {
        try FileManager.default.createDirectory(at: paths.support, withIntermediateDirectories: true)
        var events: [Event] = [], repository: SQLiteRepository
        do { repository = try SQLiteRepository(url: paths.database) }
        catch StorageError.damaged {
            try setAside(paths.database)
            let backup = BackupService(folder: paths.backups).files("sqlite").first { (try? SQLiteRepository(url: $0)) != nil }
            if let backup { try FileManager.default.copyItem(at: backup, to: paths.database) }
            repository = try SQLiteRepository(url: paths.database)
            events.append(.restored(from: backup?.lastPathComponent))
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

    /// Damaged data is moved, never deleted. The -wal and -shm files belong with it.
    private static func setAside(_ file: URL) throws {
        let stamp = Int(Date().timeIntervalSince1970)
        for suffix in ["", "-wal", "-shm"] {
            let from = URL(filePath: file.path + suffix)
            if FileManager.default.fileExists(atPath: from.path) { try FileManager.default.moveItem(at: from, to: URL(filePath: "\(file.deletingPathExtension().path).damaged-\(stamp).sqlite\(suffix)")) }
        }
    }
}
