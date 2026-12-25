import Foundation

/// A command that changes many tasks at once: "move all @work to friday", "move left over to tomorrow", "archive done".
public enum BulkCommand: Equatable, Sendable {
    public enum Scope: Equatable, Sendable { case leftOver, day(LocalDate), label(String), all }
    case move(Scope, to: LocalDate), finish(Scope), archiveDone

    public static func parse(_ raw: String, now: Date, calendar: Calendar, labels: [String]) -> BulkCommand? {
        let text = raw.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " "), today = LocalDate(now, calendar: calendar)
        if ["archive done", "archive finished", "archive all done", "archive done cards"].contains(text) { return .archiveDone }
        func day(_ s: Substring) -> LocalDate? {
            let p = QuickParser().parse(String(s), now: now, calendar: calendar)
            return p.text.isEmpty || p.text == "on" ? p.due : nil
        }
        func scope(_ s: Substring) -> Scope? {
            var words = s.split(separator: " ").map(String.init)
            let everything = words.first.map { ["all", "everything", "every"].contains($0) } ?? false
            if everything { words.removeFirst() }
            if words.first == "from" || words.first == "in" { words.removeFirst() }
            let rest = words.joined(separator: " ")
            if rest.isEmpty || rest == "tasks" { return everything ? .all : nil }
            if ["left over", "leftover", "leftovers", "backlog"].contains(rest) { return .leftOver }
            if let c = rest.first, "@#".contains(c) { let l = TaskLabel.clean(rest); return labels.contains(l) ? .label(l) : nil }
            return day(rest[...]).map { .day($0) }
        }
        if let m = text.firstMatch(of: /^move (.+) to (.+)$/), let s = scope(m.1), let d = day(m.2), d >= today { return .move(s, to: d) }
        if let m = text.firstMatch(of: /^(?:finish|tick|complete) (.+)$/), let s = scope(m.1) { return .finish(s) }
        return nil
    }
}
