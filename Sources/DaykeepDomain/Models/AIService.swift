import Foundation

/// A company whose AI Daykeep can use with your own key. `other` is anything that speaks OpenAI's API, also on this Mac.
public enum AIService: String, Codable, CaseIterable, Sendable {
    case claude, openAI, gemini, groq, openRouter, xAI, mistral, deepSeek, other

    public var name: String {
        switch self { case .claude: "Claude"; case .openAI: "OpenAI"; case .gemini: "Gemini"; case .groq: "Groq"; case .openRouter: "OpenRouter"; case .xAI: "xAI"; case .mistral: "Mistral"; case .deepSeek: "DeepSeek"; case .other: "Other" }
    }

    /// Where requests go. `other` has the address you give it.
    public var address: String {
        switch self {
        case .claude: "https://api.anthropic.com/v1"; case .openAI: "https://api.openai.com/v1"; case .gemini: "https://generativelanguage.googleapis.com/v1beta/openai"; case .groq: "https://api.groq.com/openai/v1"
        case .openRouter: "https://openrouter.ai/api/v1"; case .xAI: "https://api.x.ai/v1"; case .mistral: "https://api.mistral.ai/v1"; case .deepSeek: "https://api.deepseek.com"; case .other: ""
        }
    }

    /// Where to get a key.
    public var keyPage: String? {
        switch self {
        case .claude: "https://platform.claude.com/settings/keys"; case .openAI: "https://platform.openai.com/api-keys"; case .gemini: "https://aistudio.google.com/apikey"; case .groq: "https://console.groq.com/keys"
        case .openRouter: "https://openrouter.ai/keys"; case .xAI: "https://console.x.ai"; case .mistral: "https://console.mistral.ai/api-keys"; case .deepSeek: "https://platform.deepseek.com/api_keys"; case .other: nil
        }
    }

    /// Most keys say whose they are. `nil` when this one doesn't.
    public static func of(key: String) -> AIService? {
        let known: [(String, AIService)] = [("sk-ant-", .claude), ("sk-or-", .openRouter), ("sk-proj-", .openAI), ("sk-svcacct-", .openAI), ("sk-admin-", .openAI), ("gsk_", .groq), ("AIza", .gemini), ("xai-", .xAI)]
        return known.first { key.hasPrefix($0.0) }?.1
    }

    /// A safe address for `other`: https, or this Mac itself. Without a slash at the end.
    public static func checked(address raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines); while s.hasSuffix("/") { s.removeLast() }
        guard let u = URL(string: s), let host = u.host(), !host.isEmpty, u.user() == nil, u.query() == nil else { return nil }
        return u.scheme == "https" || (u.scheme == "http" && ["localhost", "127.0.0.1"].contains(host)) ? s : nil
    }
}
