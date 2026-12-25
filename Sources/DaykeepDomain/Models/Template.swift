import Foundation

/// A saved list of tasks. Lines are typed like any task, and dates are worked out when it is used.
public struct Template: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public var name: String
    /// One task per line. A line that starts with a space, a tab or "-" is a step of the one above.
    public var text: String
    public init(id: UUID = UUID(), name: String, text: String = "") { self.id = id; self.name = name; self.text = text }

    public struct Line: Equatable, Sendable { public let text: String, isStep: Bool }
    public var lines: [Line] {
        text.split(whereSeparator: \.isNewline).compactMap { raw in
            let step = raw.first.map { " \t-".contains($0) } ?? false, t = raw.trimmingCharacters(in: CharacterSet(charactersIn: " \t-"))
            return t.isEmpty ? nil : Line(text: t, isStep: step)
        }
    }

    /// What is typed after the slash: "Release day" is `/release-day`.
    public var command: String { Self.clean(name) }
    static func clean(_ s: String) -> String { s.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: "-") }

    /// The template a typed "/name" means.
    public static func named(_ typed: String, in all: [Template]) -> Template? {
        let t = typed.trimmingCharacters(in: .whitespaces)
        return t.hasPrefix("/") ? all.first { $0.command == clean(String(t.dropFirst())) } : nil
    }

    /// The ones to offer while "/re" is being typed.
    public static func matching(_ typed: String, in all: [Template]) -> [Template] {
        guard typed.hasPrefix("/") else { return [] }
        let q = clean(String(typed.dropFirst()))
        return all.filter { q.isEmpty || $0.command.contains(q) }.sorted { ($0.command.hasPrefix(q) ? 0 : 1, $0.name) < ($1.command.hasPrefix(q) ? 0 : 1, $1.name) }
    }

    /// Makes one from a card, keeping what can be typed: priority, labels and times. Days are left out.
    public init(name: String, tasks: [TaskItem], labels: [TaskLabel], lane: UUID?, calendar: Calendar) {
        func line(_ t: TaskItem) -> String {
            var s = t.text
            if t.priorityIsManual { s += " !" + String(t.priority.name.prefix(1)) }
            for l in labels where t.labelIDs.contains(l.id) && l.id != lane { s += " @\(l.name)" }
            if let r = t.remindAt { s += " at \(TimeOfDay(r, calendar: calendar).short)" }
            return s
        }
        let tops = tasks.filter { t in t.parentID == nil || !tasks.contains { $0.id == t.parentID } }
        self.init(name: name, text: tops.flatMap { t in [line(t)] + tasks.filter { $0.parentID == t.id }.map { "  " + line($0) } }.joined(separator: "\n"))
    }
}
