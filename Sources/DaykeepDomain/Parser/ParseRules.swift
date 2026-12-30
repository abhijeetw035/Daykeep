import Foundation

private let anyDay = "(monday|tuesday|wednesday|thursday|friday|saturday|sunday|mon|tues?|wed|thu(?:rs?)?|fri|sat|sun)"
private let fullDay = "(monday|tuesday|wednesday|thursday|friday|saturday|sunday)"
private let month = "(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)"

private func weekday(_ s: String) -> Weekday? { Weekday.allCases.first { s.lowercased().hasPrefix($0.short.lowercased()) } }

/// `!h`, `!mid`
struct PriorityRule: ParseRule {
    func apply(to s: inout ParseState) {
        guard let c = s.cut(#"\s!(high|mid|low|h|m|l)(?=\s)"#)?[1]?.lowercased().first else { return }
        s.found.priority = c == "h" ? .high : c == "m" ? .mid : .low
    }
}

/// `@home`. Must start with a letter, so "@5pm" is still a time.
struct LabelRule: ParseRule {
    func apply(to s: inout ParseState) {
        while let name = s.cut(#"\s@(\p{L}[\p{L}\p{N}_-]{0,29})(?=\s)"#)?[1] { add(name, &s) }
        // `#` works for labels that exist. Any other word stays in the task, because it may be a chat channel.
        for name in s.labels { while s.cut("\\s#\(NSRegularExpression.escapedPattern(for: name))(?=\\s)") != nil { add(name, &s) } }
    }

    private func add(_ name: String, _ s: inout ParseState) {
        let clean = TaskLabel.clean(name)
        if !s.found.labels.contains(clean) { s.found.labels.append(clean) }
    }
}

/// "waiting on Sam". The words stay in the task.
struct BlockerRule: ParseRule {
    func apply(to s: inout ParseState) {
        s.found.blocker = s.match(#"\b(waiting (on|for)|blocked (by|on)|pending (from|on)|depends on)\b"#) != nil
    }
}

/// "every weekday", "every mon and wed", "monthly", "every 2 weeks", "last friday of the month", "3 days after done"
struct RepeatRule: ParseRule {
    private static let days = "\(anyDay)(?:(?:\\s*,\\s*(?:and\\s+)?|\\s+and\\s+|\\s*&\\s*|\\s+)\(anyDay))*"
    private static let places = ["first": 1, "1st": 1, "second": 2, "2nd": 2, "third": 3, "3rd": 3, "fourth": 4, "4th": 4, "last": -1]

    private func list(_ s: String) -> [Weekday] { Array(Set(s.lowercased().replacingOccurrences(of: " and ", with: " ").split { !$0.isLetter }.compactMap { weekday(String($0)) })).sorted() }

    /// Patterns with a number or a place in the month. They come first, because "every 2 weeks" starts like others.
    private func counted(_ s: inout ParseState) -> Bool {
        if let g = s.cut(#"\s(\d{1,3}|an?|the)\s(days?|weeks?)\s(?:after|once)\s(?:it(?:’|')?s\s|it is\s)?(?:done|finished|completed)(?=[\s,])"#) {
            let n = (Int(g[1]!) ?? 1) * (g[2]!.lowercased().hasPrefix("w") ? 7 : 1)
            s.found.frequency = .afterDone(days: min(max(n, 1), 365)); return true
        }
        if let g = s.cut("\\severy\\s(other|\\d{1,3})\\s?(days?|weeks?)(?:\\son\\s(\(Self.days)))?(?=[\\s,])") {
            let n = min(max(g[1]!.lowercased() == "other" ? 2 : Int(g[1]!) ?? 1, 1), 365)
            if g[2]!.lowercased().hasPrefix("d") { s.found.frequency = n == 1 ? .daily : .everyDays(n) }
            else { let days = g[3].map(list) ?? [s.today.weekday]; s.found.frequency = n == 1 ? .weekly(days) : .everyWeeks(min(n, 52), days) }
            return true
        }
        if let g = s.cut("\\s(?:every\\sother|(?:every\\s)?alternate)\\s\(anyDay)s?(?=[\\s,])") { s.found.frequency = .everyWeeks(2, [weekday(g[1]!)!]); return true }
        if let g = s.cut("\\s(?:every\\s|on\\s)?(?:the\\s)?(first|1st|second|2nd|third|3rd|fourth|4th|last)\\s\(anyDay)\\sof\\s(?:the|every|each)\\smonth\\b")
            ?? s.cut("\\s(?:every\\smonth|monthly)\\son\\s(?:the\\s)?(first|1st|second|2nd|third|3rd|fourth|4th|last)\\s\(anyDay)(?=[\\s,])") {
            s.found.frequency = .monthlyWeekday(Self.places[g[1]!.lowercased()]!, weekday(g[2]!)!); return true
        }
        if let d = s.cut(#"\s(?:on\s)?(?:the\s)?(\d{1,2})(?:st|nd|rd|th)\sof\s(?:every|each)\smonth\b"#)?[1].flatMap({ Int($0) }), (1...31).contains(d) { s.found.frequency = .monthly(day: d); return true }
        if s.cut(#"\s(?:every month|monthly) on the last day\b"#) != nil || s.cut(#"\s(?:on )?the last day of (?:the|every|each) month\b"#) != nil { s.found.frequency = .monthly(day: 31); return true }
        return false
    }

    func apply(to s: inout ParseState) {
        if counted(&s) { return }
        if s.cut(#"\s(every ?day|daily)\b"#) != nil { s.found.frequency = .daily }
        else if s.cut(#"\s(every ?weekday|weekdays|every mon(?:day)?\s?(?:to|-|–|through)\s?fri(?:day)?)\b"#) != nil { s.found.frequency = .weekdays }
        else if s.cut(#"\s(weekly|every week)\b"#) != nil { s.found.frequency = .weekly([s.today.weekday]) }
        else if let d = s.cut(#"\s(?:monthly|every month)\s+on\s+(?:the\s+)?(\d{1,2})(?:st|nd|rd|th)?(?=\s)"#)?[1].flatMap({ Int($0) }), (1...31).contains(d) { s.found.frequency = .monthly(day: d) }
        else if s.cut(#"\s(monthly|every month)\b"#) != nil { s.found.frequency = .monthly(day: s.today.day) }
        else if let list = s.cut("\\severy\\s+(\(Self.days))s?\\b")?[1] {
            s.found.frequency = .weekly(self.list(list))
        }
    }
}

/// "in 30 min", "in 2 hours". Days and weeks are dates.
struct DelayRule: ParseRule {
    func apply(to s: inout ParseState) {
        guard let g = s.cut(#"\sin\s(\d{1,3})\s?(minutes?|mins?|m|hours?|hrs?|h|days?|d|weeks?|w)(?=\s)"#), let n = Int(g[1]!) else {
            if s.cut(#"\sin half an hour\b"#) != nil { s.found.delay = 1800 } else if s.cut(#"\sin an hour\b"#) != nil { s.found.delay = 3600 }
            return
        }
        switch g[2]!.lowercased().first {
        case "d": s.found.due = s.today.adding(days: n)
        case "w": s.found.due = s.today.adding(days: n * 7)
        case "h": s.found.delay = Double(n) * 3600
        default: s.found.delay = Double(n) * 60
        }
    }
}

/// "tomorrow", "next friday", "15 dec"
struct DateRule: ParseRule {
    /// With the ways it is often misspelt: "tommorow", "tomorow", "tommorrow", "tomarrow".
    private static let tomorrow = "(?:tom+[oa]r+ow|tomorro|tmrw|tmr)"

    func apply(to s: inout ParseState) {
        guard s.found.due == nil else { return }
        let today = s.today
        if s.cut(#"\stonight\b"#) != nil { s.found.due = today; s.found.time = TimeOfDay(20) }
        else if s.cut(#"\stoday\b"#) != nil { s.found.due = today }
        else if s.cut("\\s(?:the )?day after \(Self.tomorrow)\\b") != nil { s.found.due = today.adding(days: 2) }
        else if s.cut("\\s\(Self.tomorrow)\\b") != nil { s.found.due = today.adding(days: 1) }
        else if s.cut(#"\snext week\b"#) != nil { s.found.due = today.adding(days: 7) }
        else if let g = s.cut("\\s(on|by|next|this)\\s+\(anyDay)(?=[\\s,])") { s.found.due = next(weekday(g[2]!)!, after: today, skipToday: g[1]!.lowercased() == "next") }
        else if let g = s.cut("\\s\(fullDay)(?=[\\s,])") { s.found.due = next(weekday(g[1]!)!, after: today, skipToday: false) }
        else if let g = s.cut("\\s(?:on |by )?(\\d{1,2})(?:st|nd|rd|th)?\\s?\(month)(?:\\s(20\\d\\d))?(?=[\\s,])") { s.found.due = date(g[1]!, g[2]!, g[3], today) }
        // "may 5 people come" isn't a date, so May and March need the day first.
        else if let g = s.cut("\\s(?:on |by )?(?!mar|may)\(month)\\s(\\d{1,2})(?:st|nd|rd|th)?(?=[\\s,])") { s.found.due = date(g[2]!, g[1]!, nil, today) }
    }

    private func next(_ day: Weekday, after today: LocalDate, skipToday: Bool) -> LocalDate {
        let gap = (day.rawValue - today.weekday.rawValue + 7) % 7
        return today.adding(days: gap == 0 && skipToday ? 7 : gap)
    }

    /// A day from the last month stays in the past, and the hint says so. Anything older means next year.
    private func date(_ day: String, _ name: String, _ year: String?, _ today: LocalDate) -> LocalDate? {
        guard let m = DayFormat.months.firstIndex(where: { name.lowercased().hasPrefix($0.lowercased()) }), let d = Int(day) else { return nil }
        if let year { return LocalDate(year: Int(year)!, month: m + 1, day: d) }
        guard let date = LocalDate(year: today.year, month: m + 1, day: d) else { return nil }
        if date < today.adding(days: -30) { return LocalDate(year: today.year + 1, month: m + 1, day: d) }
        // In January, "28 dec" is last week, not eleven months away.
        if today.days(until: date) > 335, let last = LocalDate(year: today.year - 1, month: m + 1, day: d) { return last }
        return date
    }
}

/// "4pm", "11.00 AM", "at 11.30", "17:30", "half past 3", "noon", "2pm-3pm"
struct TimeRule: ParseRule {
    private let clock = #"(\d{1,2})(?:[:.](\d{2}))?"#

    func apply(to s: inout ParseState) {
        if range(&s) || words(&s) { return }
        // With am or pm there is no doubt.
        if let g = s.cut("\\s(?:at\\s+|@\\s?)?\(clock)\\s?([ap])\\.?m\\b\\.?") {
            if let h = Int(g[1]!), (1...12).contains(h) { s.found.time = TimeOfDay(h % 12 + (g[3]!.lowercased() == "p" ? 12 : 0), Int(g[2] ?? "0")!) }
            return
        }
        // "17h30", "at 17h"
        if let g = s.cut(#"\s(?:at\s+|@\s?)?(\d{1,2})h(\d{2})(?=\s)"#) ?? s.cut(#"\s(?:at\s+|@\s?)(\d{1,2})h()(?=\s)"#) { s.found.time = TimeOfDay(Int(g[1]!)!, Int(g[2]!) ?? 0); return }
        // "at 11.30", "at 9:15", and a bare "9:15"
        if let g = s.cut(#"\s(?:at\s+|@\s?)(\d{1,2})[:.](\d{2})(?=[\s,])"#) ?? s.cut(#"\s(\d{1,2}):(\d{2})(?=[\s,])"#) { s.found.time = guess(g[1]!, Int(g[2]!)!, s); return }
        // "at 8" only at the end: "look at 3 PRs" isn't a time.
        if let g = s.cut(#"\s(?:at\s+|@\s?)(\d{1,2})(?=\s*[,.]?\s*$)"#) { s.found.time = guess(g[1]!, 0, s) }
    }

    /// The reminder is at the start, and the range stays readable in the task.
    private func range(_ s: inout ParseState) -> Bool {
        guard let g = s.match("\\s(?:from\\s+)?\(clock)\\s?([ap]m)?\\s?(?:-|–|to)\\s?\(clock)\\s?([ap]m)?(?=[\\s,])"), g[3] != nil || g[6] != nil || (g[2] != nil && g[5] != nil),
              let start = Int(g[1]!), let end = Int(g[4]!) else { return false }
        let minute = Int(g[2] ?? "0")!
        guard let half = (g[3] ?? g[6])?.lowercased() else { s.found.time = guess(g[1]!, minute, s); return true }
        guard (1...12).contains(start) else { return false }
        // "11-1pm" starts in the morning.
        let pm = half == "pm" && !(g[3] == nil && start % 12 > end % 12)
        s.found.time = TimeOfDay(start % 12 + (pm ? 12 : 0), minute)
        return true
    }

    private func words(_ s: inout ParseState) -> Bool {
        if s.cut(#"\s(?:at\s+)?(noon|midday)\b"#) != nil { s.found.time = TimeOfDay(12); return true }
        if s.cut(#"\s(?:at\s+)?midnight\b"#) != nil { s.found.time = TimeOfDay(0); return true }
        guard let g = s.cut(#"\s(?:at\s+)?(half past|quarter past|quarter to)\s+(\d{1,2})(?:\s?([ap])m)?(?=\s)"#), var h = Int(g[2]!), (1...12).contains(h) else { return false }
        let kind = g[1]!.lowercased(), minute = kind == "half past" ? 30 : kind == "quarter past" ? 15 : 45
        if kind == "quarter to" { h = h == 1 ? 12 : h - 1 }
        if let half = g[3]?.lowercased() { s.found.time = TimeOfDay(h % 12 + (half == "p" ? 12 : 0), minute) } else { s.found.time = guess(String(h), minute, s) }
        return true
    }

    /// No am or pm. "17:30" and "09:15" are 24-hour times. Otherwise: words like "dinner" decide, then
    /// for today the next time that hour comes round, and for other days working hours.
    private func guess(_ hour: String, _ minute: Int, _ s: ParseState) -> TimeOfDay? {
        guard let h = Int(hour), let literal = TimeOfDay(h, minute) else { return nil }
        guard (1...12).contains(h), !hour.hasPrefix("0") else { return literal }
        let am = TimeOfDay(h % 12, minute)!, pm = TimeOfDay(h % 12 + 12, minute)!
        if s.match(#"\b(dinner|evening|night|party)\b"#) != nil || s.found.time == TimeOfDay(20) { return h == 12 ? am : pm }
        if s.match(#"\b(breakfast|morning)\b"#) != nil { return am }
        let isToday = s.found.frequency == nil && (s.found.due == nil || s.found.due == s.today)
        guard isToday else { return h >= 8 && h < 12 ? am : pm }
        let now = TimeOfDay(s.now, calendar: s.calendar)
        return am > now ? am : pm > now ? pm : am
    }
}
