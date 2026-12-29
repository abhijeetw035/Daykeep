import Foundation

public protocol SecretStoring: Sendable {
    func read() -> String?
    func save(_ secret: String?) throws
}

/// Keeps the key in a file only your Mac account can read, outside Daykeep's data and backups.
/// Not in the keychain: without a paid Apple certificate, macOS ties an entry to one exact build and asks for the password after every update.
public struct KeyFile: SecretStoring {
    let url: URL
    public init(folder: URL) { url = folder.appending(path: "groq-key") }

    public func read() -> String? {
        guard let s = try? String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        return s
    }

    public func save(_ secret: String?) throws {
        let files = FileManager.default
        guard let secret else { if files.fileExists(atPath: url.path) { try files.removeItem(at: url) }; return }
        // Private from the first moment: made empty with the right permissions, then filled, then moved into place.
        let new = url.deletingLastPathComponent().appending(path: "groq-key.new")
        try? files.removeItem(at: new)
        guard files.createFile(atPath: new.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { throw CocoaError(.fileWriteUnknown) }
        let h = try FileHandle(forWritingTo: new); try h.write(contentsOf: Data(secret.utf8)); try h.close()
        guard rename(new.path, url.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
        var values = URLResourceValues(); values.isExcludedFromBackup = true // not in Time Machine either
        var file = url; try? file.setResourceValues(values)
    }
}
