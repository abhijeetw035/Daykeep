import Foundation

public enum AIError: Error, Equatable {
    case badKey, busy, offline, tooSlow, badAnswer, server(Int)

    public var message: String {
        switch self {
        case .badKey: "This key isn’t valid. Copy it again from console.groq.com/keys and paste it in Settings → AI."
        case .busy: "Groq’s limit for your key is used up for now. Try again in a minute."
        case .offline: "Couldn’t reach Groq. Check your internet connection."
        case .tooSlow: "Groq took too long to answer."
        case .badAnswer: "The answer made no sense, so nothing was changed. Try again or choose another model."
        case .server(let code): "Groq had a problem (\(code))."
        }
    }
}

/// Something that answers a question with a JSON object. Another provider only needs these two methods.
public protocol AIProvider: Sendable {
    func models() async throws -> [String]
    func answer(system: String, user: String) async throws -> Data
}

/// Groq's OpenAI-compatible API.
public struct GroqProvider: AIProvider {
    private static let base = URL(string: "https://api.groq.com/openai/v1/")!
    /// No cache or cookies on disk, and never more than ten seconds.
    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 10; c.timeoutIntervalForResource = 10; c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()

    let key: String, model: String, session: URLSession
    public init(key: String, model: String) { self.init(key: key, model: model, session: Self.session) }
    init(key: String, model: String, session: URLSession) { self.key = key; self.model = model; self.session = session }

    private struct ModelList: Decodable { struct Model: Decodable { let id: String, active: Bool?, context_window: Int? }; let data: [Model] }
    private struct Reply: Decodable { struct Choice: Decodable { struct Message: Decodable { let content: String? }; let message: Message }; let choices: [Choice] }

    /// Models that can chat. The list also has speech, transcription and safety models.
    public func models() async throws -> [String] {
        let list = try Self.decode(ModelList.self, from: try await send(URLRequest(url: Self.base.appending(path: "models"))))
        return list.data.filter { m in
            m.active != false && (m.context_window ?? 8192) >= 8192 && !["whisper", "guard", "orpheus", "tts"].contains { m.id.lowercased().contains($0) }
        }.map(\.id).sorted()
    }

    public func answer(system: String, user: String) async throws -> Data {
        var r = URLRequest(url: Self.base.appending(path: "chat/completions"))
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": model, "temperature": 0.2, "response_format": ["type": "json_object"],
            "messages": [["role": "system", "content": system], ["role": "user", "content": user]],
        ] as [String: Any])
        guard let text = try Self.decode(Reply.self, from: try await send(r)).choices.first?.message.content else { throw AIError.badAnswer }
        return Data(text.utf8)
    }

    private func send(_ request: URLRequest) async throws -> Data {
        var request = request
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        let data: Data, response: URLResponse
        do { (data, response) = try await session.data(for: request) }
        catch let e as URLError {
            if e.code == .cancelled { throw CancellationError() }
            throw e.code == .timedOut ? AIError.tooSlow : AIError.offline
        }
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200..<300: return data
        case 401, 403: throw AIError.badKey
        case 429: throw AIError.busy
        case 400, 422: throw AIError.badAnswer // Groq answers 400 when the model fails to write JSON
        case let code: throw AIError.server(code)
        }
    }

    private static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do { return try JSONDecoder().decode(type, from: data) } catch { throw AIError.badAnswer }
    }
}
