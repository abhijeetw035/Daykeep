import Foundation

public struct AppSettings: Equatable, Codable, Sendable {
    public enum Theme: String, Codable, CaseIterable, Sendable { case system, light, dark }

    public var theme = Theme.system
    /// Which dark theme to use whenever Daykeep is dark. An unknown name, from a newer version, reads as `night`.
    public enum DarkTheme: String, Codable, CaseIterable, Sendable { case night, pitch, graphite, ocean, plum, forest }
    public var darkTheme = DarkTheme.night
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
    /// Not used since 3.3. Kept so an address you saved isn't lost.
    public var issueBase = ""
    /// Opens quick add from any app. `nil` turns it off.
    public var quickAdd: Hotkey? = .quickAdd

    /// Empty while AI is off. The key itself is in a file of its own.
    public var aiModel = ""
    /// Whose AI it is. `nil` until a key has been added.
    public var aiService: AIService?
    /// Only for `AIService.other`.
    public var aiAddress = ""
    public var aiTimes = true
    public var aiLabels = true
    /// An ignored reminder rings again, three times at most.
    public var ringAgain = false
    /// Empty is the Mac's usual sound.
    public var sound = ReminderSound.standard
    /// When to offer the weekly review. `nil` is never.
    public var reviewDay: Weekday?
    public var reviewAt = TimeOfDay(16)!
    /// Say how long things took in Standup and Review.
    public var showsTime = true
    /// Menu shortcuts you changed, by command.
    public var shortcuts: [String: Hotkey] = [:]

    /// Off at first, because it changes what you wrote.
    public var aiWording = false

    public var showsStandup = true
    public var standupAt = TimeOfDay(9, 30)!
    /// Cards without a colour of their own take one from their most urgent task.
    public var colorsByPriority = false
    /// These two cards are worked out, not stored, so their colours are kept here.
    public var leftOverColor = CardColor.coral
    public var standupColor = CardColor.dusk
    /// Days a card stays in Trash. 0 keeps it until you empty Trash.
    public var trashDays = 30
    /// Finished days older than this move from Archive to Trash. 0 keeps them forever.
    public var archiveDays = 0

    private enum CodingKeys: String, CodingKey { case ringAgain, sound, reviewDay, reviewAt, showsTime, shortcuts, showsStandup, standupAt, colorsByPriority, leftOverColor, standupColor, trashDays, archiveDays, deleteAfterYears, aiModel, aiService, aiAddress, aiTimes, aiLabels, aiWording, theme, darkTheme, weekStart, autoPriority, keywords, escalate, archiveAfterDays, notifications, morningOn, morningAt, eveningOn, eveningAt, summaryDays, issueBase, quickAdd }

    public init() {}

    // Settings saved by an older version keep working: anything missing takes its default.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ value: inout T) { if let v = try? c.decode(T.self, forKey: key) { value = v } }
        read(.theme, &theme); read(.darkTheme, &darkTheme); read(.weekStart, &weekStart); read(.autoPriority, &autoPriority); read(.keywords, &keywords); read(.escalate, &escalate)
        read(.archiveAfterDays, &archiveAfterDays); read(.notifications, &notifications); read(.morningOn, &morningOn); read(.morningAt, &morningAt)
        read(.eveningOn, &eveningOn); read(.eveningAt, &eveningAt); read(.summaryDays, &summaryDays); read(.issueBase, &issueBase)
        read(.ringAgain, &ringAgain); read(.sound, &sound); read(.reviewAt, &reviewAt); read(.showsTime, &showsTime); read(.shortcuts, &shortcuts)
        reviewDay = try? c.decodeIfPresent(Weekday.self, forKey: .reviewDay)
        read(.showsStandup, &showsStandup); read(.standupAt, &standupAt); read(.colorsByPriority, &colorsByPriority); read(.leftOverColor, &leftOverColor); read(.standupColor, &standupColor); read(.trashDays, &trashDays)
        var years = 0; read(.deleteAfterYears, &years); archiveDays = years * 365 // before 3.0 it was set in years
        read(.archiveDays, &archiveDays)
        read(.aiModel, &aiModel); read(.aiAddress, &aiAddress); aiService = (try? c.decodeIfPresent(AIService.self, forKey: .aiService)) ?? (aiModel.isEmpty ? nil : .groq) /* the only one before 4.0 */; read(.aiTimes, &aiTimes); read(.aiLabels, &aiLabels); read(.aiWording, &aiWording)
        if c.contains(.quickAdd) { quickAdd = try? c.decode(Hotkey.self, forKey: .quickAdd) }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(theme, forKey: .theme); try c.encode(darkTheme, forKey: .darkTheme); try c.encode(weekStart, forKey: .weekStart); try c.encode(autoPriority, forKey: .autoPriority); try c.encode(keywords, forKey: .keywords); try c.encode(escalate, forKey: .escalate)
        try c.encode(archiveAfterDays, forKey: .archiveAfterDays); try c.encode(notifications, forKey: .notifications); try c.encode(morningOn, forKey: .morningOn); try c.encode(morningAt, forKey: .morningAt)
        try c.encode(eveningOn, forKey: .eveningOn); try c.encode(eveningAt, forKey: .eveningAt); try c.encode(summaryDays, forKey: .summaryDays); try c.encode(issueBase, forKey: .issueBase)
        try c.encode(ringAgain, forKey: .ringAgain); try c.encode(sound, forKey: .sound); try c.encodeIfPresent(reviewDay, forKey: .reviewDay); try c.encode(reviewAt, forKey: .reviewAt); try c.encode(showsTime, forKey: .showsTime); try c.encode(shortcuts, forKey: .shortcuts)
        try c.encode(showsStandup, forKey: .showsStandup); try c.encode(standupAt, forKey: .standupAt); try c.encode(colorsByPriority, forKey: .colorsByPriority); try c.encode(leftOverColor, forKey: .leftOverColor); try c.encode(standupColor, forKey: .standupColor)
        try c.encode(trashDays, forKey: .trashDays); try c.encode(archiveDays, forKey: .archiveDays)
        try c.encode(aiModel, forKey: .aiModel); try c.encodeIfPresent(aiService, forKey: .aiService); try c.encode(aiAddress, forKey: .aiAddress); try c.encode(aiTimes, forKey: .aiTimes); try c.encode(aiLabels, forKey: .aiLabels); try c.encode(aiWording, forKey: .aiWording)
        try c.encode(quickAdd, forKey: .quickAdd) // written even when nil, so "off" isn't read as "missing"
    }

    public var priorityEngine: PriorityEngine { PriorityEngine(keywords: keywords, enabled: autoPriority) }
}

/// The sounds a reminder can make. All but the first two come with the app.
public enum ReminderSound: String, Codable, CaseIterable, Sendable {
    case standard, silent, bell, chime, marimba, drop
    public var title: String { self == .standard ? "Mac default" : self == .silent ? "No sound" : rawValue.capitalized }
    /// The file in the app, for sounds that have one.
    public var file: String? { self == .standard || self == .silent ? nil : "\(rawValue).caf" }
}
