import Foundation

public struct AppSettings: Equatable, Codable, Sendable {
    public enum Theme: String, Codable, CaseIterable, Sendable { case system, light, dark }

    public var theme = Theme.system
    public var weekStart = Weekday.monday
    public var autoPriority = true
    public var keywords = PriorityKeywords.standard
    public var escalate = true
    /// 0 means never.
    public var archiveAfterDays = 3
    public var notifications = true
    public var morningOn = true
    public var morningAt = TimeOfDay(9, 30)!
    public var eveningOn = true
    public var eveningAt = TimeOfDay(18, 30)!
    public var summaryDays: Set<Weekday> = [.monday, .tuesday, .wednesday, .thursday, .friday]
    /// "#1771" becomes a link to this address plus the number.
    public var issueBase = ""
    /// Opens quick add from any app. `nil` turns it off.
    public var quickAdd: Hotkey? = .quickAdd

    /// Empty while AI is off. The key itself is in the keychain.
    public var aiModel = ""
    public var aiTimes = true
    public var aiLabels = true
    /// Off at first, because it changes what you wrote.
    public var aiWording = false

    public var showsStandup = true
    public var standupAt = TimeOfDay(9, 30)!
    /// Cards without a colour of their own take one from their most urgent task.
    public var colorsByPriority = false
    /// These two cards are worked out, not stored, so their colours are kept here.
    public var leftOverColor = CardColor.coral
    public var standupColor = CardColor.dusk
    /// Finished cards older than this are deleted. 0 keeps them forever.
    public var deleteAfterYears = 0

    private enum CodingKeys: String, CodingKey { case showsStandup, standupAt, colorsByPriority, leftOverColor, standupColor, deleteAfterYears, aiModel, aiTimes, aiLabels, aiWording, theme, weekStart, autoPriority, keywords, escalate, archiveAfterDays, notifications, morningOn, morningAt, eveningOn, eveningAt, summaryDays, issueBase, quickAdd }

    public init() {}

    // Settings saved by an older version keep working: anything missing takes its default.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ value: inout T) { if let v = try? c.decode(T.self, forKey: key) { value = v } }
        read(.theme, &theme); read(.weekStart, &weekStart); read(.autoPriority, &autoPriority); read(.keywords, &keywords); read(.escalate, &escalate)
        read(.archiveAfterDays, &archiveAfterDays); read(.notifications, &notifications); read(.morningOn, &morningOn); read(.morningAt, &morningAt)
        read(.eveningOn, &eveningOn); read(.eveningAt, &eveningAt); read(.summaryDays, &summaryDays); read(.issueBase, &issueBase)
        read(.showsStandup, &showsStandup); read(.standupAt, &standupAt); read(.colorsByPriority, &colorsByPriority); read(.leftOverColor, &leftOverColor); read(.standupColor, &standupColor); read(.deleteAfterYears, &deleteAfterYears)
        read(.aiModel, &aiModel); read(.aiTimes, &aiTimes); read(.aiLabels, &aiLabels); read(.aiWording, &aiWording)
        if c.contains(.quickAdd) { quickAdd = try? c.decode(Hotkey.self, forKey: .quickAdd) }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(theme, forKey: .theme); try c.encode(weekStart, forKey: .weekStart); try c.encode(autoPriority, forKey: .autoPriority); try c.encode(keywords, forKey: .keywords); try c.encode(escalate, forKey: .escalate)
        try c.encode(archiveAfterDays, forKey: .archiveAfterDays); try c.encode(notifications, forKey: .notifications); try c.encode(morningOn, forKey: .morningOn); try c.encode(morningAt, forKey: .morningAt)
        try c.encode(eveningOn, forKey: .eveningOn); try c.encode(eveningAt, forKey: .eveningAt); try c.encode(summaryDays, forKey: .summaryDays); try c.encode(issueBase, forKey: .issueBase)
        try c.encode(showsStandup, forKey: .showsStandup); try c.encode(standupAt, forKey: .standupAt); try c.encode(colorsByPriority, forKey: .colorsByPriority); try c.encode(leftOverColor, forKey: .leftOverColor); try c.encode(standupColor, forKey: .standupColor)
        try c.encode(deleteAfterYears, forKey: .deleteAfterYears)
        try c.encode(aiModel, forKey: .aiModel); try c.encode(aiTimes, forKey: .aiTimes); try c.encode(aiLabels, forKey: .aiLabels); try c.encode(aiWording, forKey: .aiWording)
        try c.encode(quickAdd, forKey: .quickAdd) // written even when nil, so "off" isn't read as "missing"
    }

    public var priorityEngine: PriorityEngine { PriorityEngine(keywords: keywords, enabled: autoPriority) }
}
