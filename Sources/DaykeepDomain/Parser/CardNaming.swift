import Foundation

/// "Add test to the Daykeep card": a task and the card it is for.
/// The word "card", "note" or "list" has to be there, because "add dark mode to Daykeep" is a task of its own.
public enum CardNaming {
    /// - Parameter names: the cards there are. The answer has the place in this list.
    public static func read(_ raw: String, names: [String]) -> (task: String, card: Int)? {
        let text = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard text.range(of: #"(?i)\b(card|note|list)\b"#, options: .regularExpression) != nil else { return nil }
        // The longest name first, so "Daykeep ideas" isn't taken for "Daykeep".
        for (i, name) in names.enumerated().sorted(by: { $0.element.count > $1.element.count }) {
            let clean = name.split(whereSeparator: \.isWhitespace).joined(separator: " "); guard clean.count > 1 else { continue }
            // Two cards with one name: a guess would be wrong half the time.
            guard names.filter({ $0.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased() == clean.lowercased() }).count == 1 else { continue }
            let card = "(?:the |my |a )?[\"'“‘]?\(NSRegularExpression.escapedPattern(for: clean))[\"'”’]? (?:card|note|list)"
            for pattern in ["^(?:please |pls )?(?:(?:can|could) you )?(?:(?:add|put|save|write) )?(.+?) (?:to|in|into|on|onto|under) \(card)(?: please| pls)?[.!?]*$",
                            "^(?:please |pls )?(?:to|in|into|on|under) \(card)[,:]? (?:(?:add|put|save|write) )?(.+?)[.!]*$",
                            "^(?:add|put|save|write) (?:to|in|into|on|onto|under) \(card)[,:]? (.+?)[.!]*$"] {
                guard let r = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive), let m = r.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), let g = Range(m.range(at: 1), in: text), let task = named(String(text[g])) else { continue }
                return (task, i)
            }
        }
        return nil
    }

    /// "this 'test' task" is "test".
    private static func named(_ s: String) -> String? {
        var t = s
        if let m = t.firstMatch(of: /^(?:(?:this|a|an|the|new|one|another|my)\s+)*(?:(?:task|todo|item)\s+)?(?:(?:called|named|as)\s+)?["'“‘](.+)["'”’](?:\s+(?:as\s+)?(?:a\s+)?(?:new\s+)?(?:task|todo|item))?$/.ignoresCase()) { t = String(m.output.1) }
        else {
            t = t.replacingOccurrences(of: #"(?i)^(?:(?:this|a|an|the|new|another)\s+)*(?:task|todo|item)(?:\s*:|\s+(?:called|named))?\s+"#, with: "", options: .regularExpression)
            t = t.replacingOccurrences(of: #"(?i)\s+(?:as\s+)?(?:a\s+)?(?:new\s+)?(?:task|todo)$"#, with: "", options: .regularExpression)
        }
        t = t.trimmingCharacters(in: .whitespaces)
        return t.isEmpty || ["it", "this", "that", "task", "a task", "this task"].contains(t.lowercased()) ? nil : t
    }
}
