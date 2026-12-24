import Foundation

/// An issue number is part of the task's text: "Fix the login timeout #482".
public enum IssueNumber {
    /// The text without a number at its end, and that number. "Start on issue #12" keeps it, because the sentence needs it.
    public static func split(_ text: String) -> (text: String, number: String?) {
        guard let m = text.firstMatch(of: /^(.*\S)\s+#(\d+)$/) else { return (text, nil) }
        let last = m.1.split(separator: " ").last.map { $0.lowercased() } ?? ""
        return ["issue", "issues", "pr", "ticket", "the", "of", "for", "on", "to", "and", "with", "in"].contains(last) ? (text, nil) : (String(m.1), String(m.2))
    }

    /// Sets, replaces or (with `nil`) removes the number at the end.
    public static func set(_ number: String?, in text: String) -> String { split(text).text + (number.map { " #\($0)" } ?? "") }
}
