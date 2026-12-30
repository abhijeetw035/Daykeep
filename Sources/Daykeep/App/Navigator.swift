import DaykeepDomain
import DaykeepServices
import Foundation
import Observation

enum Page: Hashable { case board, week, scheduled, review, label(UUID), archive, trash }

/// Which page and card are open. Menus, notifications and views all go through it.
@MainActor @Observable final class Navigator {
    enum Sheet: Identifiable {
        case leftOver, weekly, label(TaskLabel), template(Template)
        var id: String { switch self { case .leftOver: "left"; case .weekly: "weekly"; case .label(let l): l.id.uuidString; case .template(let t): t.id.uuidString } }
    }

    var page: Page = .board { didSet { if page != oldValue { stopSearching() } } }
    var query = ""
    private(set) var searching = false
    var sheet: Sheet?
    var showsFocus = false
    var showsPalette = false
    /// The AI panel. Closed at first, then as you left it.
    var showsAI = false { didSet { if showsAI != oldValue { saved?.set(showsAI, forKey: "showsAI") } } }
    let chat = AIChat()
    /// Goes up when the cursor should jump to the panel's field.
    private(set) var chatFocus = 0
    /// The last jump the panel answered, so opening the app with the panel open doesn't take the cursor.
    @ObservationIgnored var chatFocused = 0
    @ObservationIgnored private let saved: UserDefaults?
    /// The finished days at the bottom of the Board are open.
    var showsEarlier = false
    /// Weeks from the current one on the Week page.
    var weekOffset = 0
    var hidesSidebar = false
    /// Only its steps (under 900, 1000, 1200 or wider), so resizing doesn't redraw everything all the time.
    var width: CGFloat = 1400
    /// The panel lies over the page instead of beside it.
    var overlaysAI: Bool { width < 1000 }
    /// Too narrow for the full sidebar and all the buttons.
    var compact: Bool { width < 900 || showsAI && !overlaysAI && width < 1200 }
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

    init(saved: UserDefaults? = nil) { self.saved = saved; showsAI = saved?.bool(forKey: "showsAI") ?? false }

    /// Opens the AI panel with the cursor in its field.
    func openAI(dumping: Bool = false) { editing = nil; sheet = nil; if dumping { chat.dumping = true }; showsAI = true; chatFocus += 1 }

    func compose() { page = .board; stopSearching(); editing = nil; composerFocus += 1 }
    func find() { editing = nil; sheet = nil; searching = true; searchFocus += 1 }
    func stopSearching() { searching = false; query = "" }
    func show(_ p: Page) { stopSearching(); editing = nil; page = p }
}
