import DaykeepDomain
import Foundation

/// The questions Daykeep asks. Answers are checked here, so nothing odd gets any further.
public struct AIAssistant: Sendable {
    let provider: any AIProvider, today: LocalDate
    public init(provider: any AIProvider, today: LocalDate) { self.provider = provider; self.today = today }

    /// What a task says about when it is and what it belongs to.
    public struct Reading: Equatable, Sendable { public var date: LocalDate?, time: TimeOfDay?, label: String?, text: String? }

    private struct RawReading: Decodable { var date: String?, time: String?, label: String?, text: String? }
    private struct RawTasks: Decodable { struct Item: Decodable { var text: String?, priority: String?, date: String?, time: String?, label: String? }; var tasks: [Item] }
    private struct RawSteps: Decodable { var steps: [String] }
    private struct RawText: Decodable { var text: String }

    private var when: String { "Today is \(today.weekday.long) \(today). Dates are yyyy-MM-dd and times are 24-hour HH:mm. Use null for anything the text doesn't say; never guess." }

    /// - Parameter rewording: also ask for a tidier version of the text.
    public func read(_ text: String, labels: [TaskLabel], rewording: Bool = false) async throws -> Reading {
        let raw = try await ask(RawReading.self, """
        You read one to-do item and answer with JSON: {"date": string or null, "time": string or null, "label": string or null\(rewording ? ", \"text\": string" : "")}. \(when) \
        "label" is the best fit from this list, or null if none clearly fits: \(Self.describe(labels)).\
        \(rewording ? " \"text\" is the same item with its spelling and grammar corrected, short and clear, in the same language. Keep its meaning, names, numbers, links and any words about when it is. Add nothing. If it is fine already, repeat it." : "")
        """, text)
        return Reading(date: day(raw.date), time: time(raw.time), label: known(raw.label, labels), text: rewording ? Self.reworded(text, raw.text) : nil)
    }

    public func tasks(from text: String, labels: [TaskLabel]) async throws -> [ParsedInput] {
        let raw = try await ask(RawTasks.self, """
        You turn messy notes into a to-do list and answer with JSON: {"tasks": [{"text": string, "priority": "high", "mid", "low" or null, "date": string or null, "time": string or null, "label": string or null}]}. \
        Each task is one short action in the writer's own words and language. Leave out anything that isn't an action. \(when) "label" comes from this list or is null: \(Self.describe(labels)).
        """, text)
        return raw.tasks.prefix(50).compactMap { item in
            guard let text = Self.line(item.text) else { return nil }
            var p = ParsedInput()
            p.text = text; p.priority = ["high": .high, "mid": .mid, "low": .low][item.priority ?? ""]; p.due = day(item.date); p.time = time(item.time)
            if let l = known(item.label, labels) { p.labels = [l] }
            return p
        }
    }

    public func steps(for text: String) async throws -> [String] {
        let steps = try await ask(RawSteps.self, "You break one to-do item into 2 to 7 short, concrete steps in order, in the same language, and answer with JSON: {\"steps\": [string]}.", text).steps.compactMap(Self.line).prefix(7)
        guard !steps.isEmpty else { throw AIError.badAnswer }
        return Array(steps)
    }

    public func rewrite(standup: String) async throws -> String {
        let text = try await ask(RawText.self, "You rewrite standup notes the way a person would say them: first person, a few short sentences, plain words. Keep every fact and add none. Answer with JSON: {\"text\": string}.", standup).text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw AIError.badAnswer }
        return text
    }

    // MARK: Checking answers

    private func ask<T: Decodable>(_ type: T.Type, _ system: String, _ user: String) async throws -> T {
        let data = try await provider.answer(system: system, user: String(user.prefix(12_000)))
        do { return try JSONDecoder().decode(type, from: data) } catch { throw AIError.badAnswer }
    }

    /// From today to a year ahead. Anything else is a mistake.
    private func day(_ s: String?) -> LocalDate? { s.flatMap { LocalDate($0) }.flatMap { (0...366).contains(today.days(until: $0)) ? $0 : nil } }
    private func time(_ s: String?) -> TimeOfDay? {
        guard let parts = s?.split(separator: ":").map({ Int($0) }), parts.count >= 2, let h = parts[0], let m = parts[1] else { return nil }
        return TimeOfDay(h, m)
    }
    private func known(_ s: String?, _ labels: [TaskLabel]) -> String? { s.map(TaskLabel.clean).flatMap { n in labels.contains { $0.name == n } ? n : nil } }
    /// `nil` if nothing changed, or if the answer lost something that has to stay: a number, link, issue or @name.
    private static func reworded(_ old: String, _ new: String?) -> String? {
        guard let new = line(new), new != old, new.count <= old.count * 2 + 20 else { return nil }
        let keep = old.split(whereSeparator: \.isWhitespace).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?()\"'")) }.filter { $0.contains { $0.isNumber || "#@/".contains($0) } }
        return keep.allSatisfy(new.contains) ? new : nil
    }
    private static func line(_ s: String?) -> String? {
        let t = (s ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return t.isEmpty ? nil : String(t.prefix(300))
    }
    private static func describe(_ labels: [TaskLabel]) -> String { labels.isEmpty ? "(none)" : labels.map { $0.keywords.isEmpty ? $0.name : "\($0.name) (\($0.keywords.joined(separator: ", ")))" }.joined(separator: "; ") }
}
