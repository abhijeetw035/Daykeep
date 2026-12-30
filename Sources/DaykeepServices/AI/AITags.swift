import DaykeepDomain
import Foundation

/// Something of your Board that AI may see. Only what the tags name is ever sent.
public enum AITag: Hashable, Sendable {
    case today, day(LocalDate), leftOver, card(UUID), standup, repeats, everything, task(UUID), rule(UUID)
}

/// What the tags let AI see, worked out on your Mac.
public struct AISight: Sendable {
    var tasks: [AIAssistant.Listed] = [], notes: [(title: String, text: String)] = [], standup: String?, names: [String] = []
}

extension DaykeepStore {
    public func name(_ tag: AITag) -> String {
        switch tag {
        case .today: "Today"
        case .day(let d): DayFormat.relative(d, today: today)
        case .leftOver: "Left over"
        case .card(let id): board.first { $0.id == id }.map { title(of: $0) } ?? "A card"
        case .standup: "Standup"
        case .repeats: "Repeats"
        case .everything: "All open tasks"
        case .task(let id): openTasks.first { $0.1.id == id }?.1.text ?? "A task"
        case .rule(let id): rules.first { $0.id == id }?.text ?? "A repeat"
        }
    }

    private func title(of c: CardWithTasks) -> String {
        let t = c.card.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? c.open.first?.text ?? c.card.body.split(separator: "\n").first.map(String.init) ?? "Note" : t
    }

    /// Every open task with its day: Left over first, then today, later days and notes.
    private var openTasks: [(LocalDate?, TaskItem)] {
        backlog.flatMap(\.tasks).map { ($0.originDay, $0) } + board.filter { $0.card.day.map { $0 >= today } ?? true }.flatMap { c in c.open.map { (c.card.day, $0) } }
    }
    private var noteCards: [CardWithTasks] { board.filter { $0.card.day == nil } }

    /// What the plus button offers. Cards that don't exist aren't in it.
    public var tagChoices: [AITag] {
        let days = Set(board.compactMap(\.card.day)).filter { $0 > today }.sorted().map(AITag.day)
        return [.today] + (backlog.isEmpty ? [] : [.leftOver]) + days + noteCards.map { .card($0.id) } + [.standup] + (rules.isEmpty ? [] : [.repeats]) + [.everything]
    }

    private func tasks(_ tag: AITag) -> [(LocalDate?, TaskItem)] {
        switch tag {
        case .today: openTasks.filter { $0.0 == today && !isLeftOver($0.1) }
        case .day(let d): openTasks.filter { $0.0 == d && !isLeftOver($0.1) }
        case .leftOver: openTasks.filter { isLeftOver($0.1) }
        case .card(let id): board.first { $0.id == id }.map { c in c.open.map { (c.card.day, $0) } } ?? []
        case .everything: openTasks
        case .task(let id): openTasks.filter { $0.1.id == id }
        case .standup, .repeats, .rule: []
        }
    }
    private func isLeftOver(_ t: TaskItem) -> Bool { backlog.contains { $0.tasks.contains { $0.id == t.id } } }
    private func rules(_ tag: AITag) -> [Rule] {
        switch tag { case .repeats, .everything: rules; case .rule(let id): rules.filter { $0.id == id }; default: [] }
    }

    /// Exactly what is sent for these tags, and nothing else of the Board.
    func sight(_ tags: [AITag]) async -> AISight {
        var s = AISight(names: tags.map { name($0) }), seen: Set<UUID> = []
        func names(_ ids: [UUID]) -> [String] { labels.filter { ids.contains($0.id) }.map(\.name) }
        for tag in tags { for (day, t) in tasks(tag) where seen.insert(t.id).inserted { s.tasks.append(AIAssistant.Listed(id: t.id, text: t.text, day: day, priority: t.priority, labels: names(t.labelIDs), waiting: t.blocker, rule: t.ruleID)) } }
        for tag in tags { for r in rules(tag) where seen.insert(r.id).inserted { s.tasks.append(AIAssistant.Listed(id: r.id, text: r.text, day: nil, priority: r.priority ?? .mid, labels: names(r.labelIDs), waiting: false, often: RuleEngine.describe(r.frequency, time: r.time))) } }
        for c in noteCards where tags.contains(.card(c.id)) || tags.contains(.everything) {
            let text = c.card.body.trimmingCharacters(in: .whitespacesAndNewlines); if !text.isEmpty { s.notes.append((title(of: c), String(text.prefix(2000)))) }
        }
        if tags.contains(.standup) { s.standup = await standupNotes() }
        return s
    }

    func taskIDs(_ tag: AITag) -> [UUID] { tasks(tag).map(\.1.id) + rules(tag).map(\.id) }

    /// For the small window of a tag: the lines that are sent for it.
    public func lines(_ tag: AITag) -> [String] {
        if tag == .standup { return ((standupSpoken ? nil : standupEdit) ?? standupNow?.text ?? "").split(separator: "\n").map(String.init) }
        let body: [String] = noteCards.filter { tag == .card($0.id) || tag == .everything }.map(\.card.body).filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return tasks(tag).map(\.1.text) + rules(tag).map { "\($0.text), \(RuleEngine.describe($0.frequency, time: $0.time))" } + body.flatMap { $0.split(separator: "\n").map(String.init) }
    }

    // MARK: Finding what you name

    /// Cards, repeats and tasks you name in what you type, that the tags don't show yet. Worked out on your Mac; nothing is sent for it.
    public func tagsNamed(in text: String, beyond tags: [AITag]) -> [AITag] {
        let low = text.lowercased(); guard !low.trimmingCharacters(in: .whitespaces).isEmpty else { return [] }
        func has(_ p: String) -> Bool { low.range(of: p, options: .regularExpression) != nil }
        var out: [AITag] = []
        func add(_ t: AITag) { if !tags.contains(t), !out.contains(t) { out.append(t) } }
        if Self.isAboutStandup(text) { add(.standup) }
        if tags.contains(.everything) { return out }
        if has(#"\b(all (?:of )?(?:my |the )?(?:open )?(?:tasks|to-?dos)|(?:whole|entire|my) board|everything on (?:my|the) board|(?:my|this|next) week)\b"#) { add(.everything); return out }
        if has(#"\bleft ?overs?\b|\bleft-over\b|\boverdue\b"#), !backlog.isEmpty { add(.leftOver) }
        if has(#"\b(my repeats|my repeating|repeating (?:tasks|things)|what repeats|which .*repeat)\b"#), !rules.isEmpty { add(.repeats) }
        // "What do I have tomorrow?" is about that day's card. "Call Sam tomorrow" isn't.
        if has(#"\b(what|what's|whats|which|show|anything|how many|is there|everything|all|tasks|card|busy|free)\b"#) {
            for case .day(let d) in tagChoices {
                let tomorrow = d == today.adding(days: 1), name = d.weekday.long.lowercased(), near = d <= today.adding(days: 7)
                if (tomorrow && has(#"\b(tomorrow|tmrw|tmr|tomorow|tommorow)\b"#)) || (near && has("\\b\(name)\\b")) { add(.day(d)) }
            }
        }
        for c in noteCards {
            let name = c.card.title.lowercased().trimmingCharacters(in: .whitespaces), exact = NSRegularExpression.escapedPattern(for: name)
            guard name.count > 2, has("(?<![\\p{L}\\p{N}])\(exact)(?![\\p{L}\\p{N}])") else { continue }
            // One ordinary word, such as "Ideas", has to be meant as the card.
            if name.contains(" ") || has("\\b(?:my|the|in|on|from|to|into) \(exact)(?![\\p{L}\\p{N}])") || has("(?<![\\p{L}])\(exact) (?:card|note|list)\\b") { add(.card(c.id)) }
        }
        return out + named(low, shown: Set((tags + out).flatMap { tasks($0).map(\.1.id) + rules($0).map(\.id) }))
    }

    /// Tasks and repeats whose own words are in a short message: "move the dentist to friday".
    private func named(_ low: String, shown: Set<UUID>) -> [AITag] {
        guard low.count <= 240, low.split(separator: "\n").count <= 2 else { return [] } // messy notes are new things
        let said = Self.words(low); guard !said.isEmpty else { return [] }
        let all: [(AITag, UUID, Set<String>)] = openTasks.map { (.task($0.1.id), $0.1.id, Self.words($0.1.text.lowercased())) } + rules.map { (.rule($0.id), $0.id, Self.words($0.text.lowercased())) }
        // How many different things have a word. One that is in many says little.
        var texts: [String: Set<Set<String>>] = [:]; for (_, _, w) in all { for x in w { texts[x, default: []].insert(w) } }
        var out: [AITag] = []
        for word in said.sorted() where (texts[word]?.count ?? 0) > 0 {
            for (tag, _, w) in all where w.contains(word) && !out.contains(tag) && (texts[word]!.count <= 2 || w.intersection(said).count > 1) { out.append(tag) }
        }
        // If what is shown already fits as well, that is what they mean.
        let best = all.filter { shown.contains($0.1) }.map { $0.2.intersection(said).count }.max() ?? 0
        let new = all.filter { a in out.contains(a.0) && !shown.contains(a.1) && a.2.intersection(said).count >= max(best, 1) }.sorted { $0.2.intersection(said).count > $1.2.intersection(said).count }
        return new.count > 4 ? [] : new.map(\.0) // so many is a guess: AI asks instead
    }

    private static let common: Set<String> = Set("""
    the a an and or for with without from into onto about this that these those them they then than when what which who whom why how can could should would will not don dont did does done doing have has had having are was were been being its it's isn you your mine our all any every each some more most much many also just only again back still even very really please pls thanks thank okay like want need lets let get got getting make made makes put set take move moved push pull shift reschedule postpone delay bring delete remove drop cancel stop start finish finished complete completed rename change changed update add new create remind reminder reminders task tasks todo card board list note notes today tonight tomorrow yesterday morning afternoon evening night noon day days week weeks month months year monday tuesday wednesday thursday friday saturday sunday mon tue tues wed thu thur thurs fri sat sun next last first second third one two three four five before after until till high low mid priority urgent important label work home time early late instead call send write check review read fix test ask buy meeting meet pull request good now out off over under here there
    """.split(whereSeparator: \.isWhitespace).map(String.init))
    /// The words that say what something is about, without endings that change: "invoices" and "invoice" are the same.
    static func words(_ s: String) -> Set<String> {
        Set(s.split { !$0.isLetter && !$0.isNumber && $0 != "#" }.map(String.init).compactMap { w in
            if w.contains(where: \.isNumber) { return w.count > 1 && (w.hasPrefix("#") || w.count > 2) ? w.replacingOccurrences(of: "#", with: "") : nil }
            guard w.count > 2, !common.contains(w) else { return nil }
            return w.count > 4 && w.hasSuffix("s") && !w.hasSuffix("ss") ? String(w.dropLast()) : w
        })
    }

    // MARK: The standup

    /// "How do I say this in standup?", but not "standup every weekday at 10".
    public static func isAboutStandup(_ s: String) -> Bool {
        guard s.range(of: #"(?i)\bstand-?\s?up\b"#, options: .regularExpression) != nil else { return false }
        let p = QuickParser().parse(s, now: Date())
        return p.time == nil && p.frequency == nil && s.range(of: #"(?i)^\s*(add|remind|move|delete|remove|rename|finish|cancel|stop|schedule)\b"#, options: .regularExpression) == nil
    }
    /// Asks for words to say, and not a question about what is in it.
    static func wantsStandupWords(_ s: String) -> Bool {
        isAboutStandup(s) && s.range(of: #"(?i)\b(say|saying|tell|write|word|words|phrase|sound|speak|spoken|natural|rewrite|reword|version|draft|prepare|give me|make|put|present|bol\w*|likh\w*)\b|^\s*(my )?(daily )?stand-?up\s*\W*$"#, options: .regularExpression) != nil
    }
    /// After a standup: "shorter", "more casual", "with the numbers".
    static func isFollowUp(_ s: String) -> Bool {
        s.count <= 80 && s.range(of: #"(?i)\b(shorter|longer|short|casual|formal|simpler|simple|again|numbers?|detail(s|ed)?|natural|friendlier|rewrite|reword|rephrase|another (one|version)|in (hindi|english|german|spanish|french|hinglish))\b"#, options: .regularExpression) != nil
            && s.range(of: #"(?i)^\s*(add|remind|move|delete|remove|rename|finish|cancel|stop|schedule)\b"#, options: .regularExpression) == nil
    }
}
