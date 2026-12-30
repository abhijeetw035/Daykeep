import DaykeepDomain
import Foundation

public enum AIError: Error, Equatable {
    case badKey, unknownKey, badAddress, noModels, busy, noCredit, offline, tooSlow, badAnswer, badModel, server(Int)

    /// - Parameter name: whose AI it is, such as "Claude".
    public func message(_ name: String) -> String {
        switch self {
        case .badKey: "\(name) didn’t accept this key. Copy it again and paste it in Settings → AI."
        case .unknownKey: "Daykeep can’t tell whose key this is. Choose the service above."
        case .badAddress: "That address doesn’t work. It starts with https:// or http://localhost and usually ends in /v1."
        case .noModels: "\(name) has no model this key can use for chat."
        case .busy: "\(name) is busy, or your key’s limit is used up for now. Try again in a minute."
        case .noCredit: "\(name) says there is no credit left on your account."
        case .offline: "Couldn’t reach \(name). Check your internet connection."
        case .tooSlow: "\(name) took too long to answer. A smaller model is faster."
        case .badAnswer: "The answer made no sense, so nothing was changed. Try again or choose another model."
        case .badModel: "\(name) can’t use that model for this. Choose another one in Settings → AI."
        case .server(let code): "\(name) had a problem (\(code))."
        }
    }
}

/// Something that answers a question with a JSON object. Another service only needs these two methods.
public protocol AIProvider: Sendable {
    /// Models that can chat. Throws `badKey` when the key is wrong.
    func models() async throws -> [String]
    func answer(system: String, user: String) async throws -> Data
}

/// Which AI to use, with which key.
public struct AISetup: Equatable, Sendable {
    public var service: AIService, address: String, key: String, model: String
    public init(service: AIService, address: String = "", key: String, model: String = "") { self.service = service; self.address = service == .other ? address : service.address; self.key = key; self.model = model }
    public var provider: any AIProvider { service == .claude ? ClaudeProvider(self) : OpenAIProvider(self) }
}

/// Sends requests and turns what goes wrong into words people understand.
struct AIClient: Sendable {
    /// No cache or cookies on disk. Thinking models can take a while, so up to 45 seconds.
    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 45; c.timeoutIntervalForResource = 45; c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()
    let setup: AISetup, headers: [String: String], session: URLSession

    func get(_ path: String) async throws -> Data { try await send(try request(path)) }
    func post(_ path: String, _ body: [String: Any]) async throws -> Data {
        var r = try request(path)
        r.httpMethod = "POST"; r.setValue("application/json", forHTTPHeaderField: "Content-Type"); r.httpBody = try JSONSerialization.data(withJSONObject: body)
        return try await send(r)
    }

    private func request(_ path: String) throws -> URLRequest {
        guard let url = URL(string: "\(setup.address)/\(path)") else { throw AIError.badAddress }
        var r = URLRequest(url: url)
        for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
        return r
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let data: Data, response: URLResponse
        do { (data, response) = try await session.data(for: request) }
        catch let e as URLError {
            if e.code == .cancelled { throw CancellationError() }
            throw e.code == .timedOut ? AIError.tooSlow : AIError.offline
        }
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200..<300: return data
        // Gemini and xAI say 400 for a wrong key, so the text decides.
        case 400, 422: throw String(decoding: data.prefix(2000), as: UTF8.self).range(of: "api key", options: .caseInsensitive) != nil ? AIError.badKey : AIError.badAnswer
        case 401, 403: throw AIError.badKey
        case 402: throw AIError.noCredit
        case 404: throw AIError.badModel
        case 429, 529: throw AIError.busy
        case let code: throw AIError.server(code)
        }
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do { return try JSONDecoder().decode(type, from: data) } catch { throw AIError.badAnswer }
    }

    /// The JSON object in an answer. Some models put words or ``` around it.
    static func object(in text: String) throws -> Data {
        guard let a = text.firstIndex(of: "{"), let b = text.lastIndex(of: "}"), a < b else { throw AIError.badAnswer }
        return Data(text[a...b].utf8)
    }
}

/// OpenAI's API, which most services understand.
public struct OpenAIProvider: AIProvider {
    let setup: AISetup, client: AIClient
    public init(_ setup: AISetup) { self.init(setup, session: AIClient.session) }
    init(_ setup: AISetup, session: URLSession) { self.setup = setup; client = AIClient(setup: setup, headers: ["Authorization": "Bearer \(setup.key)"], session: session) }

    private struct ModelList: Decodable { struct Model: Decodable { let id: String, active: Bool?, context_window: Int? }; let data: [Model] }
    private struct Reply: Decodable { struct Choice: Decodable { struct Message: Decodable { let content: String? }; let message: Message }; let choices: [Choice] }

    public func models() async throws -> [String] {
        // OpenRouter shows its list to anyone, so the key is asked about separately.
        if setup.service == .openRouter { _ = try await client.get("key") }
        let list = try AIClient.decode(ModelList.self, from: try await client.get("models"))
        let ids = list.data.filter { $0.active != false && ($0.context_window ?? 8192) >= 8192 }.map { $0.id.hasPrefix("models/") ? String($0.id.dropFirst(7)) : $0.id }
        return Set(ids.filter { Self.chats($0, setup.service) }).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// The lists also have models for speech, pictures, search and so on.
    static func chats(_ id: String, _ service: AIService) -> Bool {
        let id = id.lowercased()
        if ["whisper", "guard", "orpheus", "tts", "embed", "image", "imagine", "audio", "realtime", "transcribe", "moderation", "dall-e", "sora", "video", "veo", "imagen", "live", "ocr", "aqa", "babbage", "davinci", "-instruct-0914"].contains(where: id.contains) { return false }
        return switch service {
        case .openAI: id.hasPrefix("gpt-") || id.hasPrefix("chat") || id.wholeMatch(of: /o\d.*/) != nil
        case .gemini: id.hasPrefix("gemini") || id.hasPrefix("gemma")
        default: true
        }
    }

    public func answer(system: String, user: String) async throws -> Data {
        var body: [String: Any] = ["model": setup.model, "messages": [["role": "system", "content": system], ["role": "user", "content": user]], "response_format": ["type": "json_object"]]
        if setup.service == .groq { body["temperature"] = 0.2 } // others have models that refuse it
        let data: Data
        do { data = try await client.post("chat/completions", body) }
        catch AIError.badAnswer { body["response_format"] = nil; data = try await client.post("chat/completions", body) } // not every model has a JSON mode; the question asks for JSON as well
        guard let text = try AIClient.decode(Reply.self, from: data).choices.first?.message.content else { throw AIError.badAnswer }
        return try AIClient.object(in: text)
    }
}

/// Anthropic's Messages API.
public struct ClaudeProvider: AIProvider {
    let setup: AISetup, client: AIClient
    public init(_ setup: AISetup) { self.init(setup, session: AIClient.session) }
    init(_ setup: AISetup, session: URLSession) { self.setup = setup; client = AIClient(setup: setup, headers: ["x-api-key": setup.key, "anthropic-version": "2026-10-21"], session: session) }

    private struct ModelList: Decodable { struct Model: Decodable { let id: String }; let data: [Model] }
    private struct Reply: Decodable { struct Block: Decodable { let type: String, text: String? }; let content: [Block] }

    /// Newest first, as Anthropic lists them.
    public func models() async throws -> [String] { try AIClient.decode(ModelList.self, from: try await client.get("models?limit=100")).data.map(\.id) }

    public func answer(system: String, user: String) async throws -> Data {
        // Room for thinking as well. It only counts what is used.
        let data = try await client.post("messages", ["model": setup.model, "max_tokens": 8000, "system": system + " Answer with the JSON object only.", "messages": [["role": "user", "content": user]]])
        return try AIClient.object(in: try AIClient.decode(Reply.self, from: data).content.filter { $0.type == "text" }.compactMap(\.text).joined())
    }
}
