import DaykeepDomain
import Foundation

/// A copy you can go back to.
public struct BackupFile: Identifiable, Equatable, Sendable {
    public let url: URL, day: LocalDate, isWeekly: Bool, saved: Date
    public var id: URL { url }
}

/// One database copy and one readable JSON file per week, and a database copy for each of the last days.
public struct BackupService: Sendable {
    public let folder: URL
    static let keep = 8, keepDays = 7
    public init(folder: URL) { self.folder = folder }

    /// v1 used `daykeep-week-of-`; a different name keeps each app from tidying away the other's files.
    private static let prefix = "daykeep2-week-of-", dayPrefix = "daykeep2-day-"

    @discardableResult public func backUp(_ repository: SQLiteRepository, today: LocalDate) async throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let base = folder.appending(path: "\(Self.prefix)\(today.startOfWeek())"), copy = base.appendingPathExtension("sqlite"), partial = base.appendingPathExtension("partial")
        try? FileManager.default.removeItem(at: partial)
        try await repository.copy(to: partial)
        // Swapped in only when complete, so a failed backup never replaces a good one.
        _ = try FileManager.default.replaceItemAt(copy, withItemAt: partial)
        let daily = folder.appending(path: "\(Self.dayPrefix)\(today).sqlite"), next = folder.appending(path: "\(Self.dayPrefix)\(today).partial")
        try? FileManager.default.removeItem(at: next)
        try FileManager.default.copyItem(at: copy, to: next)
        _ = try FileManager.default.replaceItemAt(daily, withItemAt: next)
        for old in files("sqlite", Self.dayPrefix).dropFirst(Self.keepDays) { try? FileManager.default.removeItem(at: old) }
        try await repository.everything().json().write(to: base.appendingPathExtension("json"), options: .atomic)
        for ext in ["sqlite", "json"] { for old in files(ext).dropFirst(Self.keep) { try? FileManager.default.removeItem(at: old) } }
        return copy
    }

    /// Newest first.
    func files(_ ext: String, _ prefix: String = prefix) -> [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return all.filter { $0.lastPathComponent.hasPrefix(prefix) && $0.pathExtension == ext }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    /// Kept in the same folder, the last three.
    public func keepBeforeRestore(_ json: Data) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try json.write(to: folder.appending(path: "daykeep2-before-restore-\(Int(Date().timeIntervalSince1970)).json"), options: .atomic)
        for old in files("json", "daykeep2-before-restore-").dropFirst(3) { try? FileManager.default.removeItem(at: old) }
    }

    /// Everything that can be restored, newest first.
    public var all: [BackupFile] {
        [(Self.dayPrefix, false), (Self.prefix, true)].flatMap { prefix, weekly in
            files("sqlite", prefix).compactMap { u in
                guard let day = LocalDate(String(u.deletingPathExtension().lastPathComponent.dropFirst(prefix.count))) else { return nil }
                return BackupFile(url: u, day: day, isWeekly: weekly, saved: (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast)
            }
        }.sorted { ($0.saved, $0.isWeekly ? 1 : 0) > ($1.saved, $1.isWeekly ? 1 : 0) }
    }

    /// Reads a backup without touching the file.
    public func read(_ file: BackupFile) async throws -> Archive {
        let temp = FileManager.default.temporaryDirectory.appending(path: "daykeep-restore-\(UUID()).sqlite")
        defer { for s in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(at: URL(filePath: temp.path + s)) } }
        try FileManager.default.copyItem(at: file.url, to: temp)
        let r = try SQLiteRepository(url: temp), a = try await r.everything()
        await r.close()
        return a
    }

    public var lastBackup: Date? { files("sqlite").first.flatMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate } }
}
