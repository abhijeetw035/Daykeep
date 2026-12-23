import DaykeepDomain
import Foundation

/// One database copy and one readable JSON file per week, keeping the last eight of each.
public struct BackupService: Sendable {
    public let folder: URL
    static let keep = 8
    public init(folder: URL) { self.folder = folder }

    /// v1 used `daykeep-week-of-`; a different name keeps each app from tidying away the other's files.
    private static let prefix = "daykeep2-week-of-"

    @discardableResult public func backUp(_ repository: SQLiteRepository, today: LocalDate) async throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let base = folder.appending(path: "\(Self.prefix)\(today.startOfWeek())"), copy = base.appendingPathExtension("sqlite"), partial = base.appendingPathExtension("partial")
        try? FileManager.default.removeItem(at: partial)
        try await repository.copy(to: partial)
        // Swapped in only when complete, so a failed backup never replaces a good one.
        _ = try FileManager.default.replaceItemAt(copy, withItemAt: partial)
        try await repository.everything().json().write(to: base.appendingPathExtension("json"), options: .atomic)
        for ext in ["sqlite", "json"] { for old in files(ext).dropFirst(Self.keep) { try? FileManager.default.removeItem(at: old) } }
        return copy
    }

    /// Newest first.
    func files(_ ext: String) -> [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return all.filter { $0.lastPathComponent.hasPrefix(Self.prefix) && $0.pathExtension == ext }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    public var lastBackup: Date? { files("sqlite").first.flatMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate } }
}
