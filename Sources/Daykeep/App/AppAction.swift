import AppKit
import DaykeepDomain
import DaykeepServices
import SwiftUI

/// Everything with a menu item, so the menus, the command palette and Settings share one list.
enum AppAction: String, CaseIterable, Identifiable {
    case palette, newTask, newCard, find, focus, timer, ask, brainDump, copyStandup, weeklyReview, board, week, scheduled, review, archive, previousWeek, nextWeek, sidebar

    var id: Self { self }
    var title: String {
        switch self {
        case .palette: "Command palette"; case .newTask: "New task"; case .newCard: "New card"; case .find: "Search"; case .focus: "Focus"; case .timer: "Start or stop the timer"
        case .ask: "Ask AI"; case .brainDump: "Brain dump"; case .copyStandup: "Copy standup"; case .weeklyReview: "Weekly review"; case .board: "Board"; case .week: "Week"; case .scheduled: "Scheduled"; case .review: "Review"; case .archive: "Archive"
        case .previousWeek: "Previous week"; case .nextWeek: "Next week"; case .sidebar: "Hide or show the sidebar"
        }
    }
    var icon: String {
        switch self {
        case .palette: "command"; case .newTask: "plus"; case .newCard: "rectangle.badge.plus"; case .find: "magnifyingglass"; case .focus: "scope"; case .timer: "timer"; case .ask: "wand.and.stars"; case .brainDump: "sparkle"; case .copyStandup: "doc.on.doc"
        case .weeklyReview, .review: "checkmark"; case .board: "square.grid.2x2"; case .week: "calendar"; case .scheduled: "bell"; case .archive: "archivebox"; case .previousWeek: "chevron.left"; case .nextWeek: "chevron.right"; case .sidebar: "sidebar.left"
        }
    }

    private static let shifted = Hotkey.command | Hotkey.shift
    var standard: Hotkey? {
        func k(_ key: String, _ m: Int = Hotkey.command) -> Hotkey { Hotkey(keyCode: 0, modifiers: m, key: key) }
        return switch self {
        case .palette: k("K"); case .newTask: k("N"); case .newCard: k("N", Self.shifted); case .find: k("F"); case .focus: k("F", Self.shifted); case .timer: k("T", Self.shifted); case .ask: k("A", Self.shifted); case .brainDump: k("D", Self.shifted); case .copyStandup: k("C", Self.shifted)
        case .weeklyReview: nil; case .board: k("1"); case .week: k("2"); case .scheduled: k("3"); case .review: k("4"); case .archive: k("5")
        case .previousWeek: k("←"); case .nextWeek: k("→"); case .sidebar: k("S", Hotkey.command | Hotkey.control)
        }
    }

    /// Yours, or the usual one. An empty key means none.
    func hotkey(_ s: AppSettings) -> Hotkey? { (s.shortcuts[rawValue] ?? standard).flatMap { $0.key.isEmpty ? nil : $0 } }
    func shortcut(_ s: AppSettings?) -> KeyboardShortcut? { hotkey(s ?? AppSettings())?.menuShortcut }

    /// Keys every Mac app uses for something else.
    private static let reserved = ["⌘Z", "⇧⌘Z", "⌘,", "⌘Q", "⌘W", "⌘H", "⌘M", "⌘C", "⌘V", "⌘X", "⌘A", "⇧⌘?", "⌘?", "⌘Space", "⌘Tab"]

    /// Why this key can't be used, or `nil` if it can.
    func problem(with key: Hotkey, _ s: AppSettings) -> String? {
        if Self.reserved.contains(key.name) { return "\(key.name) already does something in every app." }
        if key.name == s.quickAdd?.name { return "\(key.name) is quick add." }
        return Self.allCases.first { $0 != self && $0.hotkey(s)?.name == key.name }.map { "\(key.name) is already “\($0.title)”." }
    }

    @MainActor func isAvailable(_ store: DaykeepStore?) -> Bool { self == .brainDump || self == .ask ? store?.ai?.isOn == true : self == .timer ? store?.running != nil || store?.focus.isEmpty == false : true }

    @MainActor func run(_ store: DaykeepStore, _ nav: Navigator) {
        nav.showsPalette = false
        switch self {
        case .palette: nav.showsPalette = true
        case .newTask: nav.compose()
        case .newCard: nav.show(.board); nav.editing = store.newNote()
        case .find: nav.find()
        case .focus: nav.show(.board); nav.showsFocus = true
        case .timer: if store.running != nil { store.stopTimer() } else if let t = store.focus.first { store.startTimer(t.id); store.notice = Notice(text: "Timer started on “\(t.text.prefix(40))”", canUndo: false) }
        case .ask: nav.editing = nil; nav.sheet = .ask("")
        case .brainDump: nav.editing = nil; nav.sheet = .brainDump
        case .copyStandup: Task { let live = await store.standup().text; StandupCard.copy(store.standupEdit ?? live); store.notice = Notice(text: "Standup copied", canUndo: false) }
        case .weeklyReview: nav.editing = nil; nav.sheet = .weekly
        case .board: nav.show(.board); case .week: nav.show(.week); case .scheduled: nav.show(.scheduled); case .review: nav.show(.review); case .archive: nav.show(.archive)
        case .previousWeek: nav.show(.week); nav.weekOffset -= 1
        case .nextWeek: nav.show(.week); nav.weekOffset += 1
        case .sidebar: nav.hidesSidebar.toggle()
        }
    }
}

extension Hotkey {
    static let named: [Int: String] = [49: "Space", 36: "Return", 48: "Tab", 123: "←", 124: "→", 125: "↓", 126: "↑"]

    var menuShortcut: KeyboardShortcut? {
        let special: [String: KeyEquivalent] = ["Space": .space, "Return": .return, "Tab": .tab, "←": .leftArrow, "→": .rightArrow, "↓": .downArrow, "↑": .upArrow]
        guard let k = special[key] ?? key.lowercased().first.map({ KeyEquivalent($0) }) else { return nil }
        let flags: [(Int, EventModifiers)] = [(Self.command, .command), (Self.shift, .shift), (Self.option, .option), (Self.control, .control)]
        return KeyboardShortcut(k, modifiers: flags.reduce(into: []) { if modifiers & $1.0 != 0 { $0.insert($1.1) } })
    }

    /// Each key by itself: "⇧", "⌘", "F".
    var caps: [String] { name.dropLast(key.count).map(String.init) + [key] }

    init(_ event: NSEvent) {
        let flags: [(NSEvent.ModifierFlags, Int)] = [(.command, Self.command), (.shift, Self.shift), (.option, Self.option), (.control, Self.control)]
        self.init(keyCode: Int(event.keyCode), modifiers: flags.reduce(0) { event.modifierFlags.contains($1.0) ? $0 | $1.1 : $0 }, key: Self.named[Int(event.keyCode)] ?? event.characters(byApplyingModifiers: [])?.uppercased() ?? "")
    }
}
