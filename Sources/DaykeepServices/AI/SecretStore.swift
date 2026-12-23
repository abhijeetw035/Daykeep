import Foundation
import Security

public protocol SecretStoring: Sendable {
    func read() -> String?
    func save(_ secret: String?) throws
}

public struct KeychainError: LocalizedError {
    let status: OSStatus
    public var errorDescription: String? { SecCopyErrorMessageString(status, nil) as String? ?? "Keychain error \(status)" }
}

/// Keeps the key in the login keychain, never in Daykeep's data or its backups.
public struct Keychain: SecretStoring {
    private var item: [CFString: Any] { [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "api-key"] }
    private let service: String
    public init(service: String = "com.daykeep.app.groq") { self.service = service }

    public func read() -> String? {
        var out: CFTypeRef?
        guard SecItemCopyMatching(item.merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 } as CFDictionary, &out) == errSecSuccess else { return nil }
        return (out as? Data).map { String(decoding: $0, as: UTF8.self) }
    }

    public func save(_ secret: String?) throws {
        SecItemDelete(item as CFDictionary)
        guard let secret else { return }
        let status = SecItemAdd(item.merging([kSecValueData: Data(secret.utf8), kSecAttrLabel: "Daykeep Groq key"]) { $1 } as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }
}
