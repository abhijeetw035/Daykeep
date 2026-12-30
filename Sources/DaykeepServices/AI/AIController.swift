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
    @ObservationIgnored private let make: @Sendable (AISetup) -> any AIProvider
    @ObservationIgnored private var key: String?
    /// The Keychain can take a moment, so it is read beside the start and never holds up the window.
    @ObservationIgnored private var loading: Task<Void, Never>?

    public init(store: DaykeepStore, secrets: any SecretStoring, make: @escaping @Sendable (AISetup) -> any AIProvider = { $0.provider }) {
        self.store = store; self.secrets = secrets; self.make = make
        if !store.settings.aiModel.isEmpty {
            hasKey = true
            loading = Task { [weak self] in
                let found = await Task.detached { secrets.read() }.value
                guard let self, self.loading != nil else { return } // another key was added meanwhile
                self.key = found; self.hasKey = found != nil; self.loading = nil
            }
        }
    }

    public var isOn: Bool { hasKey && !store.settings.aiModel.isEmpty }
    /// "Claude", "Groq" and so on, for messages.
    public var name: String { store.settings.aiService.map { $0 == .other ? URL(string: store.settings.aiAddress)?.host() ?? "the AI" : $0.name } ?? "the AI" }
    private var setup: AISetup? { key.flatMap { k in store.settings.aiService.map { AISetup(service: $0, address: store.settings.aiAddress, key: k, model: store.settings.aiModel) } } }
    var assistant: AIAssistant? { isOn ? setup.map { AIAssistant(provider: make($0), today: store.today, now: TimeOfDay(store.now, calendar: store.clock.calendar)) } : nil }

    /// Waits until the key is there.
    func ready() async -> AIAssistant? { await loading?.value; return assistant }

    /// Tries the key by asking for the list of models. It is only saved if that works.
    /// - Parameter chosen: the service, if you chose one. Otherwise the key itself says.
    public func connect(_ new: String, service chosen: AIService? = nil, address: String = "") async throws {
        var new = new.trimmingCharacters(in: .whitespacesAndNewlines), at = ""
        guard let service = chosen ?? AIService.of(key: new) else { throw AIError.unknownKey }
        if service == .other { guard let a = AIService.checked(address: address) else { throw AIError.badAddress }; at = a; if new.isEmpty { new = "none" } } // a model on this Mac needs no key
        let found: [String]
        do { found = try await make(AISetup(service: service, address: at, key: new)).models() } catch AIError.badModel where service == .other { throw AIError.badAddress }
        guard let usual = Self.usual(found) else { throw AIError.noModels }
        let secrets = secrets, kept = new; try await Task.detached { try secrets.save(kept) }.value; loading = nil
        let same = store.settings.aiService == service && found.contains(store.settings.aiModel)
        key = new; hasKey = true; models = found
        store.updateSettings { [at] in $0.aiService = service; $0.aiAddress = at; if !same { $0.aiModel = usual } }
    }

    /// The model to start with: a small, quick one, and the newest of those. You can choose another.
    static func usual(_ all: [String]) -> String? {
        for kind in ["haiku", "flash", "mini", "gpt-oss-120b", "gpt-oss-20b", "small"] {
            let fit = all.filter { $0.lowercased().contains(kind) && !["preview", "lite", "exp"].contains(where: $0.lowercased().contains) }
            if let best = fit.max(by: { version($0).lexicographicallyPrecedes(version($1)) }) { return best }
        }
        return all.first
    }
    /// "claude-haiku-5-5" is newer than "claude-haiku-4-5-20251001".
    private static func version(_ id: String) -> [Int] { id.split { !$0.isNumber }.compactMap { Int($0) }.filter { $0 < 1000 } }

    public func loadModels() async { await loading?.value; if models.isEmpty, let setup { models = (try? await make(setup).models()) ?? [] } }

    public func disconnect() throws {
        try secrets.save(nil); loading = nil
        key = nil; hasKey = false; models = []
        store.updateSettings { $0.aiModel = ""; $0.aiService = nil; $0.aiAddress = "" }
    }

    /// Runs one request and passes on what goes wrong, for the panel, which shows it in the conversation.
    func ask<T: Sendable>(_ body: (AIAssistant) async throws -> T) async throws -> T {
        guard let assistant = await ready() else { throw AIError.badKey }
        return try await body(assistant)
    }

    /// Runs one request the user asked for. A failure shows why, and changes nothing.
    public func run<T: Sendable>(_ what: String, _ body: (AIAssistant) async throws -> T) async -> T? {
        guard busy == nil else { return nil }
        busy = what
        defer { busy = nil }
        guard let assistant = await ready() else { return nil }
        do { return try await body(assistant) } catch is CancellationError { return nil } catch {
            store.notice = Notice(text: (error as? AIError)?.message(name) ?? error.localizedDescription, canUndo: false)
            return nil
        }
    }
}
