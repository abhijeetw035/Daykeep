import Foundation

public enum Priority: Int, Codable, Comparable, CaseIterable, Sendable {
    case low = 1, mid, high
    public static func < (a: Priority, b: Priority) -> Bool { a.rawValue < b.rawValue }
    public var name: String { ["low", "mid", "high"][rawValue - 1] }
    /// What clicking the priority dot moves to.
    public var next: Priority { self == .low ? .mid : self == .mid ? .high : .low }
}

public enum CardColor: String, Codable, CaseIterable, Sendable {
    case coral, peach, sand, mint, sage, fog, storm, dusk, blossom, clay, chalk, white, lime

    /// The 12 to choose from. The stored names are from version 1, so old cards keep a matching colour. `storm` is only on cards made before 1.3 and looks like `fog`.
    public static let choices: [CardColor] = [.white, .sand, .coral, .dusk, .mint, .fog, .peach, .lime, .sage, .blossom, .clay, .chalk]

    public var name: String {
        switch self {
        case .white: "White"; case .sand: "Yellow"; case .coral: "Pink"; case .dusk: "Lavender"; case .mint: "Green"; case .fog, .storm: "Blue"
        case .peach: "Peach"; case .lime: "Lime"; case .sage: "Teal"; case .blossom: "Rose"; case .clay: "Sand"; case .chalk: "Grey"
        }
    }
}

/// How a card looks: its highest open priority, or done.
public enum CardTone: Equatable, Sendable {
    case plain, open(Priority), done

    public init(_ tasks: [TaskItem]) {
        if tasks.isEmpty { self = .plain }
        else if let top = tasks.filter({ !$0.done }).map(\.priority).max() { self = .open(top) }
        else { self = .done }
    }
}

public struct Card: Identifiable, Equatable, Codable, Sendable {
    public enum Kind: String, Codable, Sendable { case day, note, summary }

    public let id: UUID
    public var kind: Kind
    public var day: LocalDate?
    /// The label this day card belongs to. `nil` is the General lane.
    public var laneLabelID: UUID?
    public var title: String
    public var body: String
    public var labelIDs: [UUID]
    public var pinned: Bool
    public var archived: Bool
    public var trashedAt: Date?
    /// `nil` follows the priority.
    public var color: CardColor?
    public var order: Double
    public let createdAt: Date
    public var updatedAt: Date

    public init(id: UUID = UUID(), kind: Kind, day: LocalDate? = nil, laneLabelID: UUID? = nil, title: String = "", body: String = "",
                labelIDs: [UUID] = [], pinned: Bool = false, archived: Bool = false, trashedAt: Date? = nil, color: CardColor? = nil,
                order: Double? = nil, createdAt: Date, updatedAt: Date? = nil) {
        self.id = id; self.kind = kind; self.day = day; self.laneLabelID = laneLabelID; self.title = title; self.body = body
        self.labelIDs = labelIDs; self.pinned = pinned; self.archived = archived; self.trashedAt = trashedAt; self.color = color
        self.order = order ?? createdAt.timeIntervalSince1970; self.createdAt = createdAt; self.updatedAt = updatedAt ?? createdAt
    }

    public var hasNoText: Bool {
        (kind == .day || title.trimmingCharacters(in: .whitespaces).isEmpty) && body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public struct TaskItem: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public private(set) var cardID: UUID
    public private(set) var parentID: UUID?
    public private(set) var text: String
    public private(set) var doneAt: Date?
    public private(set) var priority: Priority
    public private(set) var priorityIsManual: Bool
    public private(set) var blocker: Bool
    public private(set) var labelIDs: [UUID]
    public private(set) var remindAt: Date?
    public private(set) var remindedAt: Date?
    public private(set) var ruleID: UUID?
    /// The day it was first planned for. Backlog age counts from here, even after a move.
    public private(set) var originDay: LocalDate
    public private(set) var snoozedUntil: Date?
    public let createdAt: Date
    public private(set) var touchedAt: Date
    public var order: Double

    public init(id: UUID = UUID(), cardID: UUID, parentID: UUID? = nil, text: String, doneAt: Date? = nil, priority: Priority = .mid,
                priorityIsManual: Bool = false, blocker: Bool = false, labelIDs: [UUID] = [], remindAt: Date? = nil, remindedAt: Date? = nil,
                ruleID: UUID? = nil, originDay: LocalDate, snoozedUntil: Date? = nil, createdAt: Date, touchedAt: Date? = nil, order: Double? = nil) {
        self.id = id; self.cardID = cardID; self.parentID = parentID; self.text = text; self.doneAt = doneAt; self.priority = priority
        self.priorityIsManual = priorityIsManual; self.blocker = blocker; self.labelIDs = labelIDs; self.remindAt = remindAt
        self.remindedAt = remindedAt; self.ruleID = ruleID; self.originDay = originDay; self.snoozedUntil = snoozedUntil
        self.createdAt = createdAt; self.touchedAt = touchedAt ?? createdAt; self.order = order ?? createdAt.timeIntervalSince1970
    }

    public var done: Bool { doneAt != nil }
    /// From a repeat that comes back by date, so an unfinished one is just missed.
    public func isMissable(_ waiting: Set<UUID>) -> Bool { ruleID.map { !waiting.contains($0) } ?? false }

    public mutating func complete(at now: Date) { doneAt = now; touchedAt = now }
    public mutating func reopen(at now: Date) { doneAt = nil; touchedAt = now }
    public mutating func rename(_ new: String, at now: Date) { text = new; touchedAt = now }
    public mutating func setPriority(_ p: Priority, at now: Date) { priority = p; priorityIsManual = true; touchedAt = now }
    /// Only applies while nobody has chosen a priority by hand.
    public mutating func suggestPriority(_ p: Priority) { if !priorityIsManual { priority = p } }
    public mutating func setBlocker(_ on: Bool, at now: Date) { blocker = on; touchedAt = now }
    public mutating func setLabels(_ ids: [UUID]) { labelIDs = ids }
    public mutating func remind(at date: Date?, now: Date) { remindAt = date; remindedAt = nil; touchedAt = now }
    public mutating func markReminded(at now: Date) { remindedAt = now }
    public mutating func snoozeStale(until date: Date) { snoozedUntil = date }
    public mutating func keep(at now: Date) { touchedAt = now }
    public mutating func link(rule: UUID?) { ruleID = rule }
    /// Makes it a step of another task, or a task of its own.
    public mutating func setParent(_ id: UUID?) { parentID = id }

    /// Changes the card without touching anything else, when two cards are joined.
    public mutating func changeCard(_ id: UUID) { cardID = id }

    /// Moves the task to another card. A reminder keeps its clock time and shifts by whole calendar
    /// days, so it doesn't drift by an hour when the clocks change.
    public mutating func move(to card: UUID, from old: LocalDate?, to new: LocalDate?, now: Date, calendar: Calendar = .current) {
        cardID = card; touchedAt = now
        if let r = remindAt, let new {
            let days = (old ?? LocalDate(r, calendar: calendar)).days(until: new)
            remindAt = calendar.date(byAdding: .day, value: days, to: r); remindedAt = nil
        }
    }
}

public struct TaskLabel: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public var name: String
    public var color: CardColor
    /// Tasks with this label appear in the standup.
    public var countsAsWork: Bool
    /// Words that send a task to this label's lane.
    public var keywords: [String]
    /// Its tasks get a card of their own each day. Off unless you turn it on, so a day is one card.
    public var hasLane: Bool
    public var order: Double

    public init(id: UUID = UUID(), name: String, color: CardColor, countsAsWork: Bool = true, keywords: [String] = [], hasLane: Bool = false, order: Double = 0) {
        self.id = id; self.name = name; self.color = color; self.countsAsWork = countsAsWork; self.keywords = keywords; self.hasLane = hasLane; self.order = order
    }

    // Labels saved before 1.2 have no `hasLane`.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(UUID.self, forKey: .id), name: try c.decode(String.self, forKey: .name), color: try c.decode(CardColor.self, forKey: .color), countsAsWork: try c.decode(Bool.self, forKey: .countsAsWork),
                  keywords: try c.decode([String].self, forKey: .keywords), hasLane: try c.decodeIfPresent(Bool.self, forKey: .hasLane) ?? true, order: try c.decode(Double.self, forKey: .order))
    }

    /// Names that are clearly not work, so a new label starts with the right setting.
    public static func looksPersonal(_ name: String) -> Bool { ["others", "other", "misc", "random", "life", "chores", "fun", "home", "personal", "family", "errands", "shopping", "groceries", "gym", "health", "hobby"].contains(name) }

    /// "side-project" is shown as "Side project".
    public var title: String { let s = name.replacingOccurrences(of: "-", with: " "); return s.prefix(1).uppercased() + s.dropFirst() }

    /// Labels are typed as `@name`, so the stored name is what can be typed.
    public static func clean(_ raw: String) -> String {
        String(raw.trimmingCharacters(in: .whitespaces).lowercased().drop { $0 == "@" || $0 == "#" }.map { $0.isWhitespace ? "-" : $0 }.prefix(30))
    }
}

public struct Rule: Identifiable, Equatable, Codable, Sendable {
    public enum Frequency: Equatable, Codable, Sendable {
        case daily, weekdays
        case weekly([Weekday])
        case monthly(day: Int)
        /// Every so many days or weeks, counted from the rule's first day.
        case everyDays(Int), everyWeeks(Int, [Weekday])
        /// "The last Friday of the month". 1 to 4, or -1 for the last.
        case monthlyWeekday(Int, Weekday)
        /// So many days after the last one was ticked. Only one is open at a time.
        case afterDone(days: Int)
    }

    /// The next one comes when this one is done, not on a date.
    public var waitsForDone: Bool { if case .afterDone = frequency { true } else { false } }

    public let id: UUID
    public var text: String
    public var frequency: Frequency
    public var time: TimeOfDay?
    public var priority: Priority?
    public var blocker: Bool
    public var labelIDs: [UUID]
    public var start: LocalDate
    /// The last day a task was made for, so a day never gets two.
    public var lastMade: LocalDate?

    public init(id: UUID = UUID(), text: String, frequency: Frequency, time: TimeOfDay? = nil, priority: Priority? = nil,
                blocker: Bool = false, labelIDs: [UUID] = [], start: LocalDate, lastMade: LocalDate? = nil) {
        self.id = id; self.text = text; self.frequency = frequency; self.time = time; self.priority = priority
        self.blocker = blocker; self.labelIDs = labelIDs; self.start = start; self.lastMade = lastMade
    }
}

public struct CardWithTasks: Identifiable, Equatable, Codable, Sendable {
    public var card: Card
    public var tasks: [TaskItem]
    public var id: UUID { card.id }
    public init(_ card: Card, _ tasks: [TaskItem]) { self.card = card; self.tasks = tasks }
    public var open: [TaskItem] { tasks.filter { !$0.done } }
    public var done: [TaskItem] { tasks.filter(\.done).sorted { $0.doneAt! > $1.doneAt! } }
    /// A missed repeat is just missed, so it doesn't keep an old card around.
    /// `waiting` are repeats that come back only once they are done. Those are never just missed.
    public func onlyMissedRepeatsOpen(waiting: Set<UUID> = []) -> Bool { open.allSatisfy { $0.isMissable(waiting) } }
    public var tone: CardTone { CardTone(tasks) }
}
