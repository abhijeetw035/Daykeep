import DaykeepDomain
import Foundation

/// The questions Daykeep asks. Answers are checked here, so nothing odd gets any further.
public struct AIAssistant: Sendable {
    let provider: any AIProvider, today: LocalDate, now: TimeOfDay
    public init(provider: any AIProvider, today: LocalDate, now: TimeOfDay = TimeOfDay(Date())) { self.provider = provider; self.today = today; self.now = now }

    /// What a task says about when it is and what it belongs to.
    public struct Reading: Equatable, Sendable { public var date: LocalDate?, time: TimeOfDay?, label: String?, text: String? }

    private struct RawReading: Decodable { var kind: String?; var date: String?, time: String?, label: String?, text: String?, when: String? }
    private struct RawTasks: Decodable { struct Item: Decodable { var text: Loose?, priority: Loose?, date: Loose?, time: Loose?, label: Loose?; var `repeat`: Loose? }; var tasks: [Item] }
    private struct RawSteps: Decodable { var steps: [String] }

    /// Small models are bad at counting days, so they get a calendar.
    var when: String {
        let days = (0...13).map { n in let d = today.adding(days: n); return "\(d.weekday.short) \(d)\(n == 0 ? " (today)" : n == 1 ? " (tomorrow)" : "")" }.joined(separator: ", ")
        return "Now it is \(today.weekday.long) \(today), \(Self.clock(now)). Calendar: \(days). Take dates from this calendar; a weekday means the next one. Dates are yyyy-MM-dd and times are 24-hour HH:mm. An hour without am or pm is the likely one: a meeting at 3 is 15:00. \"In 2 hours\" counts from now. Use null for anything the text doesn't say; never guess."
    }
    static func clock(_ t: TimeOfDay) -> String { "\(t.hour < 10 ? "0" : "")\(t.hour):\(t.minute < 10 ? "0" : "")\(t.minute)" }

    /// - Parameters:
    ///   - makesWork: nothing is labelled for work yet, so a work task may ask for a new "work" label.
    ///   - dating: the day and time will be used, so the words for them may leave the text.
    ///   - rewording: also ask for a tidier version of the text.
    public func read(_ text: String, labels: [TaskLabel], makesWork: Bool = false, dating: Bool = true, rewording: Bool = false) async throws -> Reading {
        let raw = try await ask(RawReading.self, """
        You read one to-do item and answer with JSON: {"date": string or null, "time": string or null, "when": string or null, "kind": "work", "personal" or null, "label": string or null\(rewording ? ", \"text\": string" : "")}. \(when) "when" is the exact words of the item that say the date or time, copied letter for letter, or null. \
        \(Self.kinds) Decide "kind" first. "label" is the best fit from this list, or null if none clearly fits: \(Self.describe(labels)). A work task never gets a label that isn't for work. A general label such as "others" is only for personal things nothing else fits.\
        \(rewording ? " \"text\" is the same item with its spelling and grammar corrected, short and clear, in the same language. Keep its meaning, names, numbers and links, \(dating ? "but leave out the words in \"when\"" : "and any words about when it is"). Add nothing. If it is fine already, repeat it." : "")
        """, text, rewording ? .object(["date": .maybe, "time": .maybe, "when": .maybe, "kind": .maybe(.one(of: ["work", "personal"])), "label": .maybe, "text": .text])
            : .object(["date": .maybe, "time": .maybe, "when": .maybe, "kind": .maybe(.one(of: ["work", "personal"])), "label": .maybe]))
        var out = Reading(date: day(raw.date), time: time(raw.time), label: Self.fitting(raw.label, raw.kind, labels, makesWork: makesWork))
        if !dating { out.date = nil; out.time = nil }
        // What was turned into a day or time leaves the text, as it does when you type it. If the day made no sense, the words stay.
        let used = out.date != nil || out.time != nil, plain = used ? Self.without(raw.when, text) : text
        if rewording, used || !dating || (raw.date == nil && raw.time == nil), let new = Self.reworded(plain, raw.text) { out.text = used ? undated(Self.without(raw.when, new), out) : new }
        else if plain != text { out.text = plain }
        return out
    }

    public func tasks(from text: String, labels: [TaskLabel]) async throws -> [ParsedInput] {
        var all: [ParsedInput] = []
        for part in Self.parts(text) {
            let raw = try await ask(RawTasks.self, """
            You turn messy notes into a to-do list and answer with JSON: {"tasks": [{"text": string, "date": string or null, "time": string or null, "repeat": string or null, "label": string or null, "priority": "high", "low" or null}]}. \
            Each task is one short action in the writer's own words and language, without the words for its date, time or repeat. Go through every line and miss none. Leave out only what isn't an action. \(Self.repeats) \(when) \(Self.kinds) "label" comes from this list or is null: \(Self.describe(labels)). A work task never gets a label that isn't for work.
            """, part, .object(["tasks": .list(.object(["text": .text, "date": .maybe, "time": .maybe, "repeat": .maybe, "label": .maybe, "priority": .maybe(.one(of: ["high", "low"]))]))]))
            all += raw.tasks.compactMap { item in
                guard let text = Self.line(item.text?.text) else { return nil }
                var p = ParsedInput()
                p.text = text; p.priority = Self.priority(item.priority?.text); p.due = day(item.date?.text); p.time = likely(time(item.time?.text), in: part)
                if let o = Self.often(item.repeat?.text, on: p.due ?? today) { p.frequency = o.frequency; p.time = p.time ?? o.time }
                if let l = known(item.label?.text, labels) { p.labels = [l] }
                return settled(p)
            }
        }
        return all
    }

    /// Long notes are asked about in pieces, cut between lines, so nothing at the end is lost.
    static func parts(_ text: String, most: Int = 6000) -> [String] {
        var out: [String] = [], part = ""
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            var rest = String(line)
            if !part.isEmpty, part.count + rest.count > most { out.append(part); part = "" }
            while rest.count > most { out.append(String(rest.prefix(most))); rest = String(rest.dropFirst(most)) }
            part += (part.isEmpty ? "" : "\n") + rest
        }
        return out + (part.contains { !$0.isWhitespace } ? [part] : [])
    }

    /// A time that has gone by today, with no day given, means tomorrow.
    func settled(_ p: ParsedInput) -> ParsedInput {
        var p = p
        if p.due == nil, p.frequency == nil, let t = p.time, t <= now { p.due = today.adding(days: 1) }
        return p
    }

    public func steps(for text: String) async throws -> [String] {
        let steps = try await ask(RawSteps.self, "You break one to-do item into 2 to 7 short, concrete steps in order, in the same language, and answer with JSON: {\"steps\": [string]}.", text, .object(["steps": .list(.text)])).steps.compactMap { Self.line($0) }.prefix(7)
        guard !steps.isEmpty else { throw AIError.badAnswer }
        return Array(steps)
    }

    private struct RawStandup: Decodable { var done: Loose?, next: Loose?, blocked: Loose? }

    /// How a standup sounds. Used by "Write my standup", "Make it natural" and the chat.
    static let standupRules = """
    You write what a person says out loud in their standup, from facts about their tasks. It has to sound like a person talking and take about 15 seconds. Answer with JSON: {"done": string, "next": string, "blocked": string}.
    - "done" is what is done, "next" is what is not done yet, "blocked" is what holds them up. Use "" for a part with nothing in it. Without markdown.
    - Two to four short sentences in all, at most 45 words, unless they ask for more.
    - Say how many of the same thing there are, such as "four Invoices PRs". For a single one never say "one": say "the Search PR", or "the Search one" after other PRs. Don't name every task: join small ones, and leave out tiny ones, such as updating a list. At most three things in one sentence, then start a new one.
    - No PR or ticket numbers, unless they are in the facts under "Blocked" or in square brackets.
    - Say what really happened, with the task's own verb: "Fix review comments" is "fixed the review comments", "Review Tom's PR" is "reviewed Tom's PR", "Check the logs" is "checked the logs". What they ONLY went through is never finished, built or done: say "went through the Search one". A task without a verb, such as "Settings page", is finished.
    - What is blocked has to sound blocked: say "I'm blocked on ...", then what it is waiting for.
    - Use the day word from the facts once, at the start of its part. Don't start two sentences the same way.
    - Use the person's own words for their work, and their language. Never make anything up. If they also say something, such as "shorter" or "more casual", that comes first: shorter leaves out the small things, casual sounds like chatting with friends.
    Example facts:
    Done, say "Yesterday":
    - finished 3 PRs about Invoices
    - finished 2 PRs about Reports
    - finished the PR about Settings page
    - ONLY went through, did not finish: the PR about Search
    - Fix review comments

    Not done yet, say "Today":
    - Test on staging

    Blocked:
    - PR #77 Backup, waiting for Ana's answer
    Example answer: {"done": "Yesterday I finished three Invoices PRs, two Reports PRs and the settings page one. I also fixed the review comments and went through the Search PR.", "next": "Today I'm testing on staging.", "blocked": "I'm blocked on the Backup PR, #77. It's waiting for Ana's answer."}
    With nothing blocked, "blocked" is "No blockers."
    """

    /// Asks at most twice: again only if the answer breaks a rule, and then the better one counts. There is always something to show.
    /// - Returns: nothing if it had to be shorter and can't be.
    public func standup(_ brief: StandupBrief) async throws -> String? {
        var best: (answer: Spoken, weight: Int)?, hint = ""
        for _ in 0..<2 {
            do {
                let data = try await provider.answer(system: Self.standupRules, user: brief.facts + hint, shape: .object(["done": .text, "next": .text, "blocked": .text]))
                guard let raw = try? JSONDecoder().decode(RawStandup.self, from: data) else { throw AIError.badAnswer }
                func part(_ l: Loose?) -> String { Self.clean(l?.text ?? "") }
                let answer = brief.trimmed(Spoken(done: part(raw.done), next: part(raw.next), blocked: part(raw.blocked)))
                guard !(part(raw.done) + part(raw.next) + part(raw.blocked)).isEmpty else { throw AIError.badAnswer }
                let problems = brief.problems(answer), weight = problems.reduce(0) { $0 + $1.weight }
                if weight < best?.weight ?? .max { best = (answer, weight) }
                if problems.isEmpty { break }
                hint = "\n\nYour last answer was: \(answer.text)\nWrite it again and fix this: \(problems.map(\.words).joined(separator: "; "))."
            } catch AIError.badAnswer { continue } catch { if let best { return best.answer.text }; throw error }
        }
        if let before = brief.before, brief.wantsShorter, StandupBrief.words((best?.answer ?? brief.fallback).text) > StandupBrief.shorter(than: before) { return nil }
        return (best?.answer ?? brief.fallback).text
    }

    private struct RawText: Decodable { var text: Loose? }
    /// Another version of a text it wrote, such as a message. Asked again once if "shorter" isn't.
    public func reword(_ text: String, _ wish: String) async throws -> String? {
        let shorter = StandupBrief.asksShorter(wish), most = StandupBrief.shorter(than: text); var hint = ""
        for _ in 0..<2 {
            let raw = try await ask(RawText.self, "You rewrite a text the way they ask, in its own language, and answer with JSON: {\"text\": string}. Keep its facts, names and numbers and add none. Plain text, without markdown or quotes around it." + (shorter ? " It must have at most \(most) words." : " It must be clearly different from before."), "The text:\n\(text)\n\nThey say: \(wish)\(hint)", .object(["text": .text]))
            let new = Self.clean(raw.text?.text ?? ""); guard !new.isEmpty else { throw AIError.badAnswer }
            if !shorter || StandupBrief.words(new) <= most { return new }
            hint = "\n\nYour last answer had \(StandupBrief.words(new)) words. It needs at most \(most)."
        }
        return nil
    }

    // MARK: Checking answers

    /// Asks again once if the answer makes no sense, which small models sometimes manage on a second try.
    func ask<T: Decodable>(_ type: T.Type, _ system: String, _ user: String, _ shape: AIShape) async throws -> T {
        for last in [false, true] {
            do { return try JSONDecoder().decode(type, from: try await provider.answer(system: system, user: user, shape: shape)) }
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

    static let repeats = "\"repeat\" is only for something that comes back, and is written in English in one of these ways: every day, every weekday, every friday, every mon and wed, every 3 days, every 2 weeks on friday, every month on the 5th, last friday of the month. Mon to fri is every weekday; alternate fridays is every 2 weeks on friday. If it comes back in another way, such as every year, write their words."
    /// How often something comes back, and whether the words say on which day. "weekly" alone doesn't.
    struct Often: Equatable { var frequency: Rule.Frequency, time: TimeOfDay?, isClear: Bool }
    /// "every friday" as Daykeep reads it when you type it. Without a day in the words, `day` decides.
    /// - Parameter own: these are the user's own words, where "friday" alone is one day and not a repeat.
    static func often(_ s: String?, on day: LocalDate, own: Bool = false) -> Often? {
        guard var words = line(s, most: 2000) else { return nil }
        if !own { words = words.replacingOccurrences(of: "(?i)^(?=(?:mon|tues?|wed(?:nes)?|thu(?:rs)?|fri|sat(?:ur)?|sun)(?:day)?s?\\b)", with: "every ", options: .regularExpression) }
        // Other ways AI writes the same.
        for (from, to) in [("(?i)\\b(?:weekly|every week) on (?!the\\b)", "every "), ("(?i)\\beach (?!month\\b)", "every "), ("(?i)\\b(sun|mon|tues|wednes|thurs|fri|satur)days\\b", "$1day")] { words = words.replacingOccurrences(of: from, with: to, options: .regularExpression) }
        func read(_ d: LocalDate) -> ParsedInput { QuickParser().parse("x " + words, now: d.at(TimeOfDay(0)!)) }
        guard let f = read(day).frequency else { return nil }
        return Often(frequency: f, time: read(day).time, isClear: read(day.adding(days: 1)).frequency == f)
    }
    static func frequency(_ s: String?, on day: LocalDate) -> Rule.Frequency? { often(s, on: day)?.frequency }

    static func priority(_ s: String?) -> Priority? { ["high": .high, "urgent": .high, "mid": .mid, "medium": .mid, "low": .low][s?.lowercased() ?? ""] }

    /// From today to a year ahead. Anything else is a mistake.
    func day(_ s: String?) -> LocalDate? { s.flatMap { LocalDate($0) }.flatMap { (0...366).contains(today.days(until: $0)) ? $0 : nil } }
    /// "14:00", "14:00:00" or "2pm".
    func time(_ s: String?) -> TimeOfDay? {
        guard let s = Self.line(s) else { return nil }
        let parts = s.split(separator: ":").map { Int($0) }
        if parts.count >= 2, let h = parts[0], let m = parts[1] { return TimeOfDay(h, m) }
        return s.contains { $0.isLetter } ? QuickParser().parse("x at " + s, now: today.at(TimeOfDay(0)!)).time : nil
    }
    /// "at 5" is five in the afternoon, unless they speak of the morning. Small models get this wrong now and then.
    func likely(_ t: TimeOfDay?, in words: String) -> TimeOfDay? {
        guard let t, (1...6).contains(t.hour), words.range(of: "(?i)\\d\\s?a\\.?m\\b|\\b(morning|early|dawn|night|subah|savere)\\b", options: .regularExpression) == nil,
              words.range(of: "(?<![\\d:.])\(t.hour)\(t.minute == 0 ? "" : "[:.]\(t.minute < 10 ? "0" : "")\(t.minute)")(?![\\d]|[:.]\\d)", options: .regularExpression) != nil else { return t }
        return TimeOfDay(t.hour + 12, t.minute)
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
    /// Without the signs some models use for bold text, headings and lists, which would show up as they are.
    static func clean(_ s: String) -> String {
        var t = s
        for (from, to) in [("\\*\\*([^*\\n]+)\\*\\*", "$1"), ("(?m)^\\s{0,3}#{1,6}\\s+", ""), ("(?m)^\\s*[-*]\\s+", "• "), ("\\n{3,}", "\n\n")] { t = t.replacingOccurrences(of: from, with: to, options: .regularExpression) }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// Without "Sure!" in front: the answer comes first.
    static func straight(_ s: String) -> String {
        let t = s.replacingOccurrences(of: "(?i)^(?:(?:sure|sure thing|got it|of course|certainly|absolutely|great question|okay|ok|alright)[!,.:]+\\s*)+(?=\\S)", with: "", options: .regularExpression)
        return t.count == s.count ? s : t.prefix(1).uppercased() + t.dropFirst()
    }
    static func line(_ s: String?, most: Int = 300) -> String? {
        let t = (s ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return t.isEmpty ? nil : String(t.prefix(most))
    }
    /// Names and which are for work. Your keywords stay on your Mac.
    static func describe(_ labels: [TaskLabel]) -> String {
        labels.isEmpty ? "(none)" : labels.map { l in "\(l.name) (\(l.countsAsWork ? "for work" : "not for work"))" }.joined(separator: "; ")
    }
}

/// A value in an answer, whatever type the model gave it. One odd field must not spoil the rest.
struct Loose: Decodable {
    var text: String?, numbers: [Int] = []
    init(from d: any Decoder) throws {
        guard let v = try? d.singleValueContainer(), !v.decodeNil() else { return }
        if let s = try? v.decode(String.self) { text = ["null", "none"].contains(s.lowercased()) ? nil : s; numbers = s.split { !$0.isNumber }.compactMap { Int($0) } }
        else if let n = try? v.decode(Double.self) { if let i = Int(exactly: n) { text = "\(i)"; numbers = [i] } }
        else if let all = try? v.decode([Loose].self) { numbers = all.flatMap(\.numbers); text = all.first?.text }
    }
}
