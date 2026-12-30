import Foundation

/// What a standup is about, worked out before AI writes it: which day it was, how many of the same, and what was only looked at.
/// AI gets these facts and no PR numbers, so it can't read them out or count wrong.
public struct StandupBrief: Equatable, Sendable {
    public struct Item: Equatable, Sendable {
        /// "Invoices" for a pull request, or the task's own words, without numbers.
        public var text: String, day: String, isPR = false, count = 1
        /// "PR #320 Search (understand it)" and "Check the format" weren't finished or built.
        public var lookedAt = false
        /// Said in brackets, so the task's own words don't tell what was done.
        public var byNote = false
        public var numbers: [String] = []
        /// What it is about, to find it again in the answer.
        public var topic: String
    }

    public var done: [Item] = [], next: [Item] = [], blockers: [String] = []
    /// What else they said about it, such as "make it shorter".
    public var wish: String?
    /// The words it gave before, when the wish is about those.
    public var before: String?
    /// Notes without "Done", "Next" or "Blockers", such as a text of your own.
    public var free: String?

    public var isEmpty: Bool { done.isEmpty && next.isEmpty && blockers.isEmpty && free == nil }
    public var wantsNumbers: Bool { Self.has(#"\b(numbers?|ids)\b"#, wish ?? "") && !Self.has(#"\b(no|without|remove|skip|leave out|drop|hide)\b[^.]*\bnumbers?\b"#, wish ?? "") }
    public var wantsShorter: Bool { Self.asksShorter(wish ?? "") }
    public static func asksShorter(_ s: String) -> Bool { has(#"\b(shorter|short|briefer|brief|fewer words|cut it down)\b"#, s) }
    /// Two words less isn't shorter. A fifth is.
    public static func shorter(than before: String) -> Int { max(1, words(before) * 4 / 5) }
    public static func words(_ s: String) -> Int { s.split(whereSeparator: \.isWhitespace).count }
    public var wantsMore: Bool { Self.has(#"\b(longer|more detail|in detail|detailed|everything|every task|all tasks|full)\b"#, wish ?? "") }

    /// Pasted into the chat: "Done" and "Next" each on a line of their own.
    public static func isPasted(_ text: String) -> Bool { let h = text.split(separator: "\n").compactMap { heading($0) }; return h.contains(.done) && h.contains(.next) }

    private enum Part { case done, next, blockers }
    private static func heading(_ line: Substring) -> Part? {
        switch line.lowercased().filter(\.isLetter) { case "done": .done; case "next": .next; case "blockers", "blocked", "blocker": .blockers; default: nil }
    }

    /// - Parameter day: how the day a task was done is said, such as "Yesterday". It gets the task's text.
    public init(_ notes: String, wish: String? = nil, before: String? = nil, day: (String) -> String) {
        self.before = before
        var part: Part?, lines: [(Part, String)] = [], bullets = false, gap = false, rest: [String] = []
        for raw in notes.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { gap = true; continue }
            let bullet = line.hasPrefix("•") || line.hasPrefix("- ") || line.hasPrefix("* ")
            if rest.isEmpty, let h = Self.heading(raw) { part = h; gap = false; continue }
            // Under the list they may ask something: "How will you say this?"
            if !rest.isEmpty || (part != nil && gap && !bullet && (bullets || part == .blockers)) { rest.append(line); continue }
            bullets = bullets || bullet; gap = false
            if let part { lines.append((part, bullet ? String(line.dropFirst()).trimmingCharacters(in: .whitespaces) : line)) }
        }
        self.wish = ([wish ?? ""] + rest).joined(separator: " ").nonEmpty
        guard part != nil else { free = Self.plain(notes).nonEmpty; return }
        for (p, line) in lines where !["none", "nothing ticked off yet", "nothing planned", "nothing", "no blockers"].contains(line.lowercased().trimmingCharacters(in: .punctuationCharacters)) {
            switch p {
            case .done: if !Self.isPreparing(line) { done.append(Self.item(line, day: day(line))) }
            case .next: if !Self.isPreparing(line) { next.append(Self.item(line, day: "Today")) }
            case .blockers: blockers.append(line)
            }
        }
        done = Self.grouped(done); next = Self.grouped(next)
    }

    // MARK: Reading a task

    private static func has(_ p: String, _ s: String) -> Bool { s.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil }
    /// "Get content for the standup" is not work to talk about in it. "Fix the standup card" is.
    static func isPreparing(_ s: String) -> Bool { has(#"^(prepare|prep|get|write|draft|collect|gather|make|do|attend|join|give)\b.*\bstand-?up\b"#, s) || has(#"^(daily )?stand-?up( notes| meeting)?$"#, s) }

    static let number = #"#\d+\b|\b(?:PR|MR|pull request|issue|ticket|bug)\s*#?\d+\b|\b[A-Z]{2,}-\d+\b"#
    /// Without PR and ticket numbers: "Fix the rounding bug #204" is "Fix the rounding bug".
    static func plain(_ s: String) -> String {
        s.replacingOccurrences(of: #"\s*\((?:#\d+[,\s]*(?:and\s)?)+\)"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\b(PR|MR|pull request|issue|ticket|bug)\s*#?\d+\b"#, with: "$1", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\s*(#\d+\b|\b[A-Z]{2,}-\d+\b)"#, with: "", options: .regularExpression)
            .split(separator: "\n", omittingEmptySubsequences: false).map { $0.split(separator: " ").joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " :,-–")) }.joined(separator: "\n")
    }

    /// Looks at what the task is, not whether a word is in it: "Checkout page" and "Fix review comments" are ordinary work.
    static func item(_ line: String, day: String) -> Item {
        let looking = "understand|check|read|review|study|learn|look at|go through"
        var s = line, noted = false
        // A note to yourself: "(understand it)". "(review comments)" says what it is about and stays.
        if let r = s.range(of: "\\s*[(\\[]\\s*(?:just |only |need to |to )?(?:\(looking))(?:\\s+(?:it|this|that|only|first|again|them|the pr|the code))*\\s*[)\\]]", options: [.regularExpression, .caseInsensitive]) { s.removeSubrange(r); noted = true }
        let numbers = s.matches(of: /#\d+|\b[A-Z]{2,}-\d+\b/).map { String($0.output) }
        if let r = s.range(of: #"^(?:PR|MR|pull request)\s*#?\d*\s*[:\-–]?\s*"#, options: [.regularExpression, .caseInsensitive]) {
            let about = plain(String(s[r.upperBound...])), name = about.split(separator: ":").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
            return Item(text: name, day: day, isPR: true, lookedAt: noted, byNote: noted, numbers: numbers.isEmpty ? s.matches(of: /\d+/).prefix(1).map { "#\($0.output)" } : numbers, topic: name)
        }
        let text = plain(s), verb = text.range(of: "^(?:\(looking)|investigate|explore)\\s+(?:the |a |an )?(?=\\S)", options: [.regularExpression, .caseInsensitive])
        return Item(text: text, day: day, lookedAt: noted || verb != nil, byNote: noted, numbers: numbers, topic: verb.map { String(text[$0.upperBound...]) } ?? text)
    }

    /// Pull requests about the same thing become one, with how many: "Invoices" and "Invoices export" are 2 about Invoices.
    static func grouped(_ all: [Item]) -> [Item] {
        var out: [Item] = []
        for i in all {
            let a = i.text.lowercased().split(separator: " ")
            if i.isPR, let k = out.firstIndex(where: { let b = $0.text.lowercased().split(separator: " "); return $0.isPR && $0.lookedAt == i.lookedAt && $0.day == i.day && a.isEmpty == b.isEmpty && (a.starts(with: b) || b.starts(with: a)) }) {
                out[k].count += 1; out[k].numbers += i.numbers
                if i.text.count < out[k].text.count { out[k].text = i.text; out[k].topic = i.topic }
            } else { out.append(i) }
        }
        return out
    }

    // MARK: What AI gets

    /// The facts, one on each line.
    public var facts: String {
        if let free { return "Notes:\n\(free)" + said }
        func line(_ i: Item, _ past: Bool) -> String {
            let numbers = wantsNumbers && !i.numbers.isEmpty ? " [\(i.numbers.joined(separator: ", "))]" : ""
            let about = i.text.isEmpty ? "" : " about \(i.text)", what = i.isPR ? (i.count > 1 ? "\(i.count) PRs\(about)" : "the PR\(about)") : i.text
            let how = !i.byNote ? (past && i.isPR ? "finished " : "") : past ? "ONLY went through, did not finish: " : "only go through: "
            return "- \(how)\(what)\(numbers)"
        }
        var parts: [String] = []
        for day in done.map(\.day).reduce(into: [String](), { if !$0.contains($1) { $0.append($1) } }) { parts.append("Done, say \"\(day)\":\n" + done.filter { $0.day == day }.map { line($0, true) }.joined(separator: "\n")) }
        if done.isEmpty { parts.append("Done: nothing") }
        parts.append(next.isEmpty ? "Not done yet: nothing" : "Not done yet, say \"Today\":\n" + next.map { line($0, false) }.joined(separator: "\n"))
        parts.append(blockers.isEmpty ? "Blocked: nothing" : "Blocked:\n" + blockers.map { "- \($0)" }.joined(separator: "\n"))
        return parts.joined(separator: "\n\n") + said
    }
    private var said: String {
        guard let wish else { return "" }
        guard let before else { return "\n\nThey also say: \(wish)" }
        return "\n\nThey now say: \(wish).\nYour last version was:\n\(before)\nWrite a clearly different version that does what they ask, with the same facts." + (wantsShorter ? " It must have at most \(Self.shorter(than: before)) words, so keep only what matters most." : "")
    }

    // MARK: Checking an answer

    /// What an answer gets wrong, the worst first in weight. Empty if it keeps to the rules.
    public func problems(_ a: Spoken) -> [(weight: Int, words: String)] {
        var out: [(Int, String)] = []
        let all = a.text, low = all.lowercased(), finishing = "finished|completed|built|fixed|implemented|merged|shipped|closed|wrapped up|done with", looking = "reviewed|reviewing|checked|checking|read|reading|went through|going through|looked|looking|understood|studied|studying|explored|investigated|learned"
        for i in done where i.lookedAt && !i.topic.isEmpty {
            let topic = NSRegularExpression.escapedPattern(for: i.topic.lowercased())
            // The verb that comes last before it is the one that is about it: "I finished Invoices, and went through Search".
            for sentence in a.done.lowercased().split(whereSeparator: { ".!?\n".contains($0) }).map(String.init) {
                guard let at = sentence.range(of: "(?<![a-z])\(topic)(?![a-z])", options: .regularExpression) else { continue }
                let before = String(sentence[..<at.lowerBound]), verbs = before.matches(of: (try? Regex("\\b(?:\(finishing)|\(looking))\\b")) ?? Regex(verbatim: "finished"))
                let wrong = verbs.last.map { Self.has("^(?:\(finishing))$", String(before[$0.range])) } ?? false
                if wrong || Self.has("^[^,;]{0,12}\\b(?:is|was|are|were|got) (?:\(finishing)|done)\\b", String(sentence[at.upperBound...])) { out.append((10, "\"\(i.topic)\" was only looked at, so don't say it is finished")) }
            }
        }
        if free == nil, !done.isEmpty, !done.contains(where: \.lookedAt), Self.has("\\b(?:reviewed|checked|went through|looked at)\\b", a.done) { out.append((8, "nothing there was only looked at or reviewed")) }
        if Self.has("\\bi(?:'ve|’ve| have)? (?:\(finishing))\\b", a.next) { out.append((10, "what is not done yet must not sound finished")) }
        else if Self.has("\\bi (?!need\\b)[a-z]+ed\\b", a.next) { out.append((6, "what is not done yet is still to come: \"I'm starting\", not \"I started\"")) }
        let allowed = Set(blockers.flatMap { $0.matches(of: /#\d+/).map { String($0.output) } })
        if !wantsNumbers, all.matches(of: /#\d+/).contains(where: { !allowed.contains(String($0.output)) }) { out.append((6, "leave out the numbers")) }
        let words = all.split(whereSeparator: \.isWhitespace).count
        if !wantsMore, words > 50 { out.append((3 + (words - 50) / 10, "it has \(words) words, at most 45")) }
        // Nobody says a long row of things in one breath.
        if !wantsMore, let long = all.split(whereSeparator: { ".!?\n".contains($0) }).map({ $0.split(separator: " ").count }).max(), long > 24 { out.append((2, "one sentence has \(long) words, so make it two")) }
        if let before, wantsShorter, words > Self.shorter(than: before) { out.append((20, "it has \(words) words and must have at most \(Self.shorter(than: before))")) }
        for i in done where i.isPR && i.count > 1 && !i.text.isEmpty && !wantsShorter {
            let name = i.text.lowercased(), said = ["two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"], count = i.count - 2 < said.count ? said[i.count - 2] : "\(i.count)"
            if !low.contains(name) { out.append((4, "say the \(i.count) PRs about \(i.text)")) }
            else if !Self.has("\\b(?:\(count)|\(i.count)\(i.count == 2 ? "|both" : ""))\\b", all) { out.append((3, "say how many about \(i.text): \(count)")) }
        }
        for day in Set(done.map(\.day)) where all.allSatisfy({ !$0.isLetter || $0.isASCII }) && !low.contains(day.lowercased().replacingOccurrences(of: "on ", with: "")) { out.append((3, "say \"\(day)\"")) }
        let starts = a.done.split(whereSeparator: { ".!?\n".contains($0) }).map { $0.lowercased().split(separator: " ").prefix(2).joined(separator: " ") }.filter { !$0.isEmpty }
        if Set(starts).count < starts.count { out.append((1, "don't start two sentences the same way")) }
        return out.sorted { $0.0 > $1.0 }.map { (weight: $0.0, words: $0.1) }
    }

    /// Nothing is said about a part that is empty, whatever AI made up for it.
    public func trimmed(_ a: Spoken) -> Spoken {
        guard free == nil else { return a }
        return Spoken(done: done.isEmpty ? "" : a.done, next: next.isEmpty ? "" : a.next, blocked: blockers.isEmpty ? "No blockers." : a.blocked.isEmpty ? "Blocked: \(blockers.joined(separator: ", "))." : a.blocked)
    }

    /// Without AI's words, if it only gave nonsense. Plain, but true.
    public var fallback: Spoken {
        func list(_ all: [Item], _ past: Bool) -> String {
            all.map { i in (i.byNote ? (past ? "went through " : "go through ") : "") + (i.isPR ? (i.count > 1 ? "\(i.count) \(i.text) PRs" : "the \(i.text) PR") : i.text) }.joined(separator: ", ").replacingOccurrences(of: "  ", with: " ")
        }
        let days = done.map(\.day).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        return trimmed(Spoken(done: free ?? days.map { d in "\(d): \(list(done.filter { $0.day == d }, true))." }.joined(separator: " "), next: "Today: \(list(next, false)).", blocked: ""))
    }
}

/// A standup in sentences, in up to three paragraphs.
public struct Spoken: Equatable, Sendable {
    public var done: String, next: String, blocked: String
    public init(done: String, next: String, blocked: String) { self.done = done; self.next = next; self.blocked = blocked }
    public var text: String { [done, next, blocked].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: "\n\n") }
}

private extension String { var nonEmpty: String? { let t = trimmingCharacters(in: .whitespacesAndNewlines); return t.isEmpty ? nil : t } }

extension StandupBuilder {
    /// How a day is said at the standup: "Yesterday", or "On Friday" on a Monday.
    public static func said(_ day: LocalDate, at standup: LocalDate) -> String {
        switch day.days(until: standup) { case ...0: "Today"; case 1: "Yesterday"; default: "On \(day.weekday.long)" }
    }
}
