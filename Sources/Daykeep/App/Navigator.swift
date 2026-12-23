import DaykeepDomain
import Foundation
import Observation

enum Page: Hashable { case board, week, summaries, label(UUID), reminders, repeating, archive, trash }

/// Which page and card are open. Menus, notifications and views all go through it.
@MainActor @Observable final class Navigator {
    var page: Page? = .board { didSet { if page != oldValue { query = "" } } }
    var query = ""
    var searching = false
    var editing: UUID?
    /// Goes up when the cursor should jump to the board's add field.
    private(set) var composerFocus = 0

    func compose() { page = .board; editing = nil; composerFocus += 1 }
    func find() { editing = nil; searching = true }
}
