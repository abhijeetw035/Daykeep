import DaykeepDomain
import Foundation

/// The questions Daykeep asks. Answers are checked here, so nothing odd gets any further.
public struct AIAssistant: Sendable {
    let provider: any AIProvider, today: LocalDate
    public init(provider: any AIProvider, today: LocalDate) { self.provider = provider; self.today = today }

    /// What a task says about when it is and what it belongs to.
    public struct Reading: Equatable, Sendable { public var date: LocalDate?, time: TimeOfDay?, label: String?, text: String? }

    private struct RawReading: Decodable { var kind: String?; var date: String?, time: String?, label: String?, text: String?, when: String? }
    private struct RawTasks: Decodable { struct Item: Decodable { var text: String?, priority: String?, date: String?, time: String?, label: String? }; var tasks: [Item] }
    private struct RawSteps: Decodable { var steps: [String] }
    private struct RawText: Decodable { var text: String }

    var when: String { "Today is \(today.weekday.long) \(today). Dates are yyyy-MM-dd and times are 24-hour HH:mm. Use null for anything the text doesn't say; never guess." }

    /// - Parameters:
    ///   - makesWork: nothing is labelled for work yet, so a work task may ask for a new "work" label.
    ///   - dating: the day and time will be used, so the words for them may leave the text.
    ///   - rewording: also ask for a tidier version of the text.
    public func read(_ text: String, labels: [TaskLabel], makesWork: Bool = false, dating: Bool = true, rewording: Bool = false) async throws -> Reading {
        let raw = try await ask(RawReading.self, """
        You read one to-do item and answer with JSON: {"date": string or null, "time": string or null, "when": string or null, "kind": "work", "personal" or null, "label": string or null\(rewording ? ", \"text\": string" : "")}. \(when) "when" is the exact words of the item that say the date or time, copied letter for letter, or null. \
        \(Self.kinds) Decide "kind" first. "label" is the best fit from this list, or null if none clearly fits: \(Self.describe(labels)). A work task never gets a label that isn't for work. A general label such as "others" is only for personal things nothing else fits.\
        \(rewording ? " \"text\" is the same item with its spelling and grammar corrected, short and clear, in the same language. Keep its meaning, names, numbers and links, \(dating ? "but leave out the words in \"when\"" : "and any words about when it is"). Add nothing. If it is fine already, repeat it." : "")
        """, text)
        var out = Reading(date: day(raw.date), time: time(raw.time), label: Self.fitting(raw.label, raw.kind, labels, makesWork: makesWork))
        if !dating { out.date = nil; out.time = nil }
        // What was turned into a day or time leaves the text, as it does when you type it. If the day made no sense, the words stay.
        let used = out.date != nil || out.time != nil, plain = used ? Self.without(raw.when, text) : text
        if rewording, used || !dating || (raw.date == nil && raw.time == nil), let new = Self.reworded(plain, raw.text) { out.text = used ? undated(Self.without(raw.when, new), out) : new }
        else if plain != text { out.text = plain }
        return out
    }

    public func tasks(from text: String, labels: [TaskLabel]) async throws -> [ParsedInput] {
        let raw = try await ask(RawTasks.self, """
        You turn messy notes into a to-do list and answer with JSON: {"tasks": [{"text": string, "priority": "high", "mid", "low" or null, "date": string or null, "time": string or null, "label": string or null}]}. \
        Each task is one short action in the writer's own words and language. Leave out anything that isn't an action. \(when) \(Self.kinds) "label" comes from this list or is null: \(Self.describe(labels)). A work task never gets a label that isn't for work.
        """, text)
        return raw.tasks.prefix(50).compactMap { item in
            guard let text = Self.line(item.text) else { return nil }
            var p = ParsedInput()
            p.text = text; p.priority = Self.priority(item.priority); p.due = day(item.date); p.time = time(item.time)
            if let l = known(item.label, labels) { p.labels = [l] }
            return p
        }
    }

    public func steps(for text: String) async throws -> [String] {
        let steps = try await ask(RawSteps.self, "You break one to-do item into 2 to 7 short, concrete steps in order, in the same language, and answer with JSON: {\"steps\": [string]}.", text).steps.compactMap { Self.line($0) }.prefix(7)
        guard !steps.isEmpty else { throw AIError.badAnswer }
        return Array(steps)
    }

    public func rewrite(standup: String) async throws -> String {
        let text = try await ask(RawText.self, "You rewrite standup notes the way a person would say them: first person, a few short sentences, plain words. Keep every fact and add none. Answer with JSON: {\"text\": string}.", standup).text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw AIError.badAnswer }
        return text
    }

    // MARK: Checking answers

    /// Asks again once if the answer makes no sense, which small models sometimes manage on a second try.
    func ask<T: Decodable>(_ type: T.Type, _ system: String, _ user: String, limit: Int = 12_000) async throws -> T {
        for last in [false, true] {
            do { return try JSONDecoder().decode(type, from: try await provider.answer(system: system, user: String(user.prefix(limit)))) }
            catch where !last && (error is DecodingError || error as? AIError == .badAnswer) { continue }
            catch is DecodingError { throw AIError.badAnswer }
        }
        throw AIError.badAnswer
    }

    private static let kinds = "Work is anything for a job, a client, a team or a project: code, pull requests, reviews, meetings, documents, deploys, invoices. Personal is life outside it: home, shopping, health, family, friends, travel, hobbies."

    /// The label to use, after checking it against what kind of task it is.
    private static func fitting(_ name: String?, _ kind: String?, _ labels: [TaskLabel], makesWork: Bool) -> String? {
        let found = name.map(TaskLabel.clean).flatMap { n in labels.first { $0.name == n } }
        if kind == "work" {
            let work = labels.filter(\.countsAsWork)
            return found?.countsAsWork == true ? found?.name : work.count == 1 ? work[0].name : makesWork ? "work" : nil // with several, it would be a guess
        }
        return kind == "personal" && found?.countsAsWork == true ? nil : found?.name
    }

    static func priority(_ s: String?) -> Priority? { ["high": .high, "mid": .mid, "low": .low][s ?? ""] }

    /// From today to a year ahead. Anything else is a mistake.
    func day(_ s: String?) -> LocalDate? { s.flatMap { LocalDate($0) }.flatMap { (0...366).contains(today.days(until: $0)) ? $0 : nil } }
    func time(_ s: String?) -> TimeOfDay? {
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
    /// The text without the words that said when. All of it if they aren't in there, or if nothing else would be left.
    private static func without(_ when: String?, _ text: String) -> String {
        guard let w = when?.trimmingCharacters(in: .whitespacesAndNewlines), !w.isEmpty, let r = text.range(of: "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: w) + "(?![\\p{L}\\p{N}])", options: [.regularExpression, .caseInsensitive]) else { return text }
        let rest = text.replacingCharacters(in: r, with: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " ,;:"))
        return rest.contains(where: \.isLetter) ? rest : text
    }
    /// A corrected spelling, such as "Tomorrow", that the first pass couldn't find because it was written differently.
    private func undated(_ text: String, _ r: Reading) -> String {
        guard let d = r.date else { return text }
        let p = QuickParser(rules: QuickParser.dates).parse(text, now: today.at(TimeOfDay(0)!))
        return p.due == d && p.text.contains(where: \.isLetter) ? p.text : text
    }
    static func line(_ s: String?, most: Int = 300) -> String? {
        let t = (s ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return t.isEmpty ? nil : String(t.prefix(most))
    }
    static func describe(_ labels: [TaskLabel]) -> String {
        labels.isEmpty ? "(none)" : labels.map { l in "\(l.name) (\(l.countsAsWork ? "for work" : "not for work")\(l.keywords.isEmpty ? "" : "; " + l.keywords.joined(separator: ", ")))" }.joined(separator: "; ")
    }
}
