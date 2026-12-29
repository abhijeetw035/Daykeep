import DaykeepDomain
import Foundation
import Observation

enum Page: Hashable { case board, week, scheduled, review, label(UUID), archive, trash }

/// Which page and card are open. Menus, notifications and views all go through it.
@MainActor @Observable final class Navigator {
    enum Sheet: Identifiable {
        case brainDump, ask(String), leftOver, weekly, label(TaskLabel), template(Template)
        var id: String { switch self { case .brainDump: "dump"; case .ask: "ask"; case .leftOver: "left"; case .weekly: "weekly"; case .label(let l): l.id.uuidString; case .template(let t): t.id.uuidString } }
    }

    var page: Page = .board { didSet { if page != oldValue { stopSearching() } } }
    var query = ""
    private(set) var searching = false
    var sheet: Sheet?
    var showsFocus = false
    var showsPalette = false
    /// Weeks from the current one on the Week page.
    var weekOffset = 0
    var hidesSidebar = false
    /// The window is too narrow for the full sidebar and all the buttons.
    var compact = false
    var editing: UUID? { didSet { if editing == nil { back = byKeyboard ? oldValue : nil; byKeyboard = false } } }
    /// The card that is open right now. Its place on the page stays empty.
    var raised: UUID?
    /// Opened with Return, so the keyboard goes back to the card afterwards.
    var byKeyboard = false
    var back: UUID?
    var helpPage: String?
    /// Goes up when the cursor should jump to the board's add field.
    private(set) var composerFocus = 0
    private(set) var searchFocus = 0

    func compose() { page = .board; stopSearching(); editing = nil; composerFocus += 1 }
    func find() { editing = nil; sheet = nil; searching = true; searchFocus += 1 }
    func stopSearching() { searching = false; query = "" }
    func show(_ p: Page) { stopSearching(); editing = nil; page = p }
}
