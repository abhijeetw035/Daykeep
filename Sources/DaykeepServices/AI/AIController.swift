import DaykeepDomain
import Foundation
import Observation

/// Whether AI is on, and with which key and model. Off until a key has been added.
@MainActor @Observable public final class AIController {
    public private(set) var models: [String] = []
    public private(set) var hasKey = false
    /// What is being worked on, to show while waiting.
    public private(set) var busy: String?
    @ObservationIgnored private let store: DaykeepStore
    @ObservationIgnored private let secrets: any SecretStoring
    @ObservationIgnored private let make: @Sendable (String, String) -> any AIProvider
    @ObservationIgnored private var key: String?

    public init(store: DaykeepStore, secrets: any SecretStoring = Keychain(), make: @escaping @Sendable (String, String) -> any AIProvider = { GroqProvider(key: $0, model: $1) }) {
        self.store = store; self.secrets = secrets; self.make = make
        // The keychain is only opened when AI has been set up.
        if !store.settings.aiModel.isEmpty { key = secrets.read(); hasKey = key != nil }
    }

    public var isOn: Bool { hasKey && !store.settings.aiModel.isEmpty }
    var assistant: AIAssistant? { isOn ? key.map { AIAssistant(provider: make($0, store.settings.aiModel), today: store.today) } : nil }

    /// Tries the key by asking for the list of models. It is only saved if that works.
    public func connect(_ new: String) async throws {
        let new = new.trimmingCharacters(in: .whitespacesAndNewlines)
        let found = try await make(new, "").models()
        guard let first = found.first else { throw AIError.badAnswer }
        try secrets.save(new)
        key = new; hasKey = true; models = found
        if !found.contains(store.settings.aiModel) { store.updateSettings { $0.aiModel = first } }
    }

    public func loadModels() async { if models.isEmpty, let key { models = (try? await make(key, "").models()) ?? [] } }

    public func disconnect() throws {
        try secrets.save(nil)
        key = nil; hasKey = false; models = []
        store.updateSettings { $0.aiModel = "" }
    }

    /// Runs one request the user asked for. A failure shows why, and changes nothing.
    public func run<T: Sendable>(_ what: String, _ body: (AIAssistant) async throws -> T) async -> T? {
        guard let assistant, busy == nil else { return nil }
        busy = what
        defer { busy = nil }
        do { return try await body(assistant) } catch is CancellationError { return nil } catch {
            store.notice = Notice(text: (error as? AIError)?.message ?? error.localizedDescription, canUndo: false)
            return nil
        }
    }
}
