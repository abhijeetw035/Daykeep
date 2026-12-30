import DaykeepDomain
import Foundation

public enum AIError: Error, Equatable {
    case badKey, unknownKey, badAddress, noModels, busy, noCredit, offline, tooSlow, tooLong, badAnswer, badModel, server(Int)
    /// The key's limit is used up for so many seconds.
    case limit(Int)
    /// The service doesn't know something in the request, such as a schema.
    case unsupported

    /// - Parameter name: whose AI it is, such as "Claude".
    public func message(_ name: String) -> String {
        switch self {
        case .badKey: "\(name) didn’t accept this key, so paste it again in Settings → AI."
        case .unknownKey: "Daykeep can’t tell whose key this is, so choose the service above."
        case .badAddress: "That address doesn’t work: it starts with https:// or http://localhost and usually ends in /v1."
        case .noModels: "\(name) has no model this key can use for chat."
        case .busy: "\(name) is busy right now, so try again in a minute."
        case .limit(let s): "Your \(name) key’s limit is used up for now, so try again in about \(s < 90 ? "a minute" : s < 5400 ? "\((s + 59) / 60) minutes" : "\((s + 1800) / 3600) hours") or choose another model in Settings → AI."
        case .noCredit: "\(name) says there is no credit left on your account."
        case .offline: "Couldn’t reach \(name), so check your internet connection."
        case .tooSlow: "\(name) took too long to answer; a smaller model is faster."
        case .tooLong: "That is too much at once for this model, so send a smaller part or choose another model in Settings → AI."
        case .badAnswer: "The answer made no sense, so nothing was changed."
        case .badModel, .unsupported: "\(name) can’t use that model for this, so choose another one in Settings → AI."
        case .server(let code): "\(name) had a problem (\(code)), so nothing was changed."
        }
    }
}

/// Something that answers a question with a JSON object. Another service only needs these two methods.
public protocol AIProvider: Sendable {
    /// Models that can chat. Throws `badKey` when the key is wrong.
    func models() async throws -> [String]
    func answer(system: String, user: String, shape: AIShape) async throws -> Data
}

/// The form an answer must have, as a JSON schema. Services that can follow one never leave out a field or invent one.
/// Every field is always there and may be null, as strict services ask.
public struct AIShape: Equatable, Sendable {
    let json: String
    static let text = AIShape(json: #"{"type":"string"}"#), maybe = AIShape(json: #"{"type":["string","null"]}"#), numbers = AIShape(json: #"{"type":"array","items":{"type":"integer"}}"#)
    static func list(_ of: AIShape) -> AIShape { AIShape(json: "{\"type\":\"array\",\"items\":\(of.json)}") }
    static func one(of words: [String]) -> AIShape { AIShape(json: "{\"type\":\"string\",\"enum\":[\(words.map { "\"\($0)\"" }.joined(separator: ","))]}") }
    static func maybe(_ shape: AIShape) -> AIShape { AIShape(json: "{\"anyOf\":[\(shape.json),{\"type\":\"null\"}]}") }
    static func object(_ fields: KeyValuePairs<String, AIShape>) -> AIShape {
        AIShape(json: "{\"type\":\"object\",\"properties\":{\(fields.map { "\"\($0.key)\":\($0.value.json)" }.joined(separator: ","))},\"required\":[\(fields.map { "\"\($0.key)\"" }.joined(separator: ","))],\"additionalProperties\":false}")
    }
    var object: Any { (try? JSONSerialization.jsonObject(with: Data(json.utf8))) ?? [:] }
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
    /// Waits so many seconds. Tests don't.
    var pause: @Sendable (Double) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }
    /// Longer than this isn't waited for; you are told instead.
    static let patience = 25.0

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

    /// A short problem, such as a full minute limit or a lost connection, gets a second try.
    private func send(_ request: URLRequest) async throws -> Data {
        do { return try await once(request).get() }
        catch let again as Again { try await pause(again.after); do { return try await once(request).get() } catch let e as Again { throw e.error } }
    }
    private struct Again: Error { let after: Double, error: AIError }

    private func once(_ request: URLRequest) async throws -> Result<Data, any Error> {
        let data: Data, response: URLResponse
        do { (data, response) = try await session.data(for: request) }
        catch let e as URLError {
            if e.code == .cancelled { throw CancellationError() }
            return .failure(e.code == .networkConnectionLost ? Again(after: 1, error: .offline) : e.code == .timedOut ? AIError.tooSlow : AIError.offline)
        }
        let http = response as? HTTPURLResponse, code = http?.statusCode ?? 0
        if 200..<300 ~= code { return .success(data) }
        let words = String(decoding: data.prefix(3000), as: UTF8.self).lowercased()
        func says(_ s: String...) -> Bool { s.contains(where: words.contains) }
        switch code {
        // Gemini and xAI say 400 for a wrong key, so the text decides.
        case 400, 422: return .failure(says("api key") ? AIError.badKey : says("json_validate_failed", "failed to generate json", "failed_generation") ? .badAnswer : says("context length", "context_length", "too long", "maximum context") ? .tooLong : .unsupported)
        case 401, 403: return .failure(AIError.badKey)
        case 402: return .failure(AIError.noCredit)
        case 404: return .failure(AIError.badModel)
        case 413: return .failure(AIError.tooLong)
        case 429, 529:
            if says("insufficient_quota") { return .failure(AIError.noCredit) }
            guard let wait = http?.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init), wait >= 0 else { return .failure(Again(after: 2, error: .busy)) }
            return .failure(wait <= Self.patience ? Again(after: wait + 0.5, error: .busy) : AIError.limit(Int(wait.rounded(.up))))
        case 500, 502, 503, 504: return .failure(Again(after: 1, error: .server(code)))
        default: return .failure(AIError.server(code))
        }
    }

    // MARK: How to ask for JSON

    /// Which way of asking a model understands, found out by trying. Kept until the app quits.
    private final class Ways: @unchecked Sendable { private let lock = NSLock(); private var known: [String: Int] = [:]; subscript(_ k: String) -> Int { get { lock.withLock { known[k] ?? 0 } } set { lock.withLock { known[k] = newValue } } } }
    private static let ways = Ways()
    /// Sends the request with the best of `forms` the model takes: an exact schema, then any JSON, then plain words.
    func post(_ path: String, _ body: [String: Any], forms: [[String: Any]]) async throws -> Data {
        let name = "\(setup.address) \(setup.model)"
        for i in min(Self.ways[name], forms.count - 1)..<forms.count {
            do { let d = try await post(path, body.merging(forms[i]) { $1 }); Self.ways[name] = i; return d } catch AIError.unsupported { continue }
        }
        throw AIError.badAnswer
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
    init(_ setup: AISetup, session: URLSession, pause: (@Sendable (Double) async throws -> Void)? = nil) { self.setup = setup; var c = AIClient(setup: setup, headers: ["Authorization": "Bearer \(setup.key)"], session: session); if let pause { c.pause = pause }; client = c }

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

    public func answer(system: String, user: String, shape: AIShape) async throws -> Data {
        var body: [String: Any] = ["model": setup.model, "messages": [["role": "system", "content": system], ["role": "user", "content": user]]]
        if setup.service == .groq { body["temperature"] = 0.2 } // others have models that refuse it
        let exact: [String: Any] = ["response_format": ["type": "json_schema", "json_schema": ["name": "answer", "strict": true, "schema": shape.object] as [String: Any]] as [String: Any]]
        let forms = (setup.service == .deepSeek ? [] : [exact]) + [["response_format": ["type": "json_object"]], [:]] // the question asks for JSON as well
        guard let text = try AIClient.decode(Reply.self, from: try await client.post("chat/completions", body, forms: forms)).choices.first?.message.content else { throw AIError.badAnswer }
        return try AIClient.object(in: text)
    }
}

/// Anthropic's Messages API.
public struct ClaudeProvider: AIProvider {
    let setup: AISetup, client: AIClient
    public init(_ setup: AISetup) { self.init(setup, session: AIClient.session) }
    init(_ setup: AISetup, session: URLSession, pause: (@Sendable (Double) async throws -> Void)? = nil) { self.setup = setup; var c = AIClient(setup: setup, headers: ["x-api-key": setup.key, "anthropic-version": "2026-10-21"], session: session); if let pause { c.pause = pause }; client = c }

    private struct ModelList: Decodable { struct Model: Decodable { let id: String }; let data: [Model] }
    private struct Reply: Decodable { struct Block: Decodable { let type: String, text: String? }; let content: [Block] }

    /// Newest first, as Anthropic lists them.
    public func models() async throws -> [String] { try AIClient.decode(ModelList.self, from: try await client.get("models?limit=100")).data.map(\.id) }

    public func answer(system: String, user: String, shape: AIShape) async throws -> Data {
        // Room for thinking as well. It only counts what is used.
        let body: [String: Any] = ["model": setup.model, "max_tokens": 8000, "system": system + " Answer with the JSON object only.", "messages": [["role": "user", "content": user]]]
        let data = try await client.post("messages", body, forms: [["output_config": ["format": ["type": "json_schema", "schema": shape.object] as [String: Any]]], [:]])
        return try AIClient.object(in: try AIClient.decode(Reply.self, from: data).content.filter { $0.type == "text" }.compactMap(\.text).joined())
    }
}
