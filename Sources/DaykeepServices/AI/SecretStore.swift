import Foundation

public protocol SecretStoring: Sendable {
    func read() -> String?
    func save(_ secret: String?) throws
}

/// Keeps the key in the Mac's Keychain.
/// It goes through Apple's own `security` tool: without a paid Apple certificate, macOS ties an entry that Daykeep makes itself to one exact build, and asks for the password after every update.
/// The key is never on a command line, where other programs could read it, only in the pipes to that tool.
public struct Keychain: SecretStoring {
    let service: String
    public init(app: String) { service = app + ".ai-key" }

    public func read() -> String? {
        guard let out = Self.run(["find-generic-password", "-a", "daykeep", "-s", service, "-w"]).out else { return nil }
        let key = out.trimmingCharacters(in: .whitespacesAndNewlines); return key.isEmpty ? nil : key
    }

    public func save(_ secret: String?) throws {
        guard let secret else { _ = Self.run(["delete-generic-password", "-a", "daykeep", "-s", service]); guard read() == nil else { throw CocoaError(.fileWriteUnknown) }; return }
        let hex = Data(secret.utf8).map { String(format: "%02x", $0) }.joined()
        _ = Self.run(["-i"], say: "add-generic-password -U -a daykeep -s \(service) -l \"Daykeep AI key\" -X \(hex)\n")
        guard read() == secret else { throw CocoaError(.fileWriteUnknown) }
    }

    private static func run(_ arguments: [String], say: String? = nil) -> (ok: Bool, out: String?) {
        let p = Process(), out = Pipe(), into = Pipe(); p.executableURL = URL(filePath: "/usr/bin/security"); p.arguments = arguments; p.standardOutput = out; p.standardError = FileHandle.nullDevice; p.standardInput = into
        guard (try? p.run()) != nil else { return (false, nil) }
        if let say { try? into.fileHandleForWriting.write(contentsOf: Data(say.utf8)) }
        try? into.fileHandleForWriting.close()
        let data = try? out.fileHandleForReading.readToEnd(); p.waitUntilExit()
        return p.terminationStatus == 0 ? (true, data.map { String(decoding: $0, as: UTF8.self) }) : (false, nil)
    }
}

/// Before 1.5 the key was in a file. It moves to the Keychain once, and the file goes only when the Keychain gives the same key back.
public struct MovedKey: SecretStoring {
    let new: any SecretStoring, old: KeyFile
    public init(_ new: any SecretStoring, from folder: URL) { self.new = new; old = KeyFile(folder: folder) }

    public func read() -> String? {
        if let key = new.read() { if old.read() == key { try? old.save(nil) }; return key }
        guard let key = old.read() else { return nil }
        if (try? new.save(key)) != nil, new.read() == key { try? old.save(nil) }
        return key
    }
    public func save(_ secret: String?) throws { try new.save(secret); try old.save(nil) }
}

/// The file older versions kept the key in. Only read to move it, and removed after that.
public struct KeyFile: SecretStoring {
    let url: URL
    /// Its name before 1.5, when there was only one service.
    private let old: URL
    public init(folder: URL) { url = folder.appending(path: "ai-key"); old = folder.appending(path: "groq-key") }

    public func read() -> String? {
        [url, old].lazy.compactMap { try? String(contentsOf: $0, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty }
    }

    public func save(_ secret: String?) throws {
        let files = FileManager.default
        guard let secret else { for u in [url, old] where files.fileExists(atPath: u.path) { try files.removeItem(at: u) }; return }
        // Private from the first moment: made empty with the right permissions, then filled, then moved into place.
        let new = url.deletingLastPathComponent().appending(path: "ai-key.new")
        try? files.removeItem(at: new)
        guard files.createFile(atPath: new.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { throw CocoaError(.fileWriteUnknown) }
        let h = try FileHandle(forWritingTo: new); try h.write(contentsOf: Data(secret.utf8)); try h.close()
        guard rename(new.path, url.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
        try? files.removeItem(at: old)
        var values = URLResourceValues(); values.isExcludedFromBackup = true // not in Time Machine either
        var file = url; try? file.setResourceValues(values)
    }
}
