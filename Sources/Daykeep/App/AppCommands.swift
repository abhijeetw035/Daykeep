import AppKit
import DaykeepServices
import SwiftUI

struct AppCommands: Commands {
    let container: AppContainer
    @Environment(\.openWindow) private var openWindow
    private var nav: Navigator { container.navigator }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            item("New Task", .newTask); item("New Card", .newCard)
            Button("Quick Add…") { container.quickAdd() }
            Divider()
            item("Command Palette…", .palette); item("Focus", .focus); item(container.store?.running == nil ? "Start Timer" : "Stop Timer", .timer); item("Ask AI…", .ask); item("Brain Dump…", .brainDump); item("Copy Standup", .copyStandup); item("Weekly Review…", .weeklyReview)
        }
        CommandGroup(replacing: .importExport) {
            Button("Import…") { container.importFile() }
            Button("Export…") { container.exportFile() }
            Button("Export as Spreadsheet…") { container.exportSpreadsheet() }
            Button("Back Up Now") { Task { await container.backUp(tell: true) } }
        }
        CommandGroup(replacing: .undoRedo) {
            Button("Undo \(container.store?.undoName ?? "")") { if !Self.text(\.canUndo, Selector(("undo:"))) { container.store?.undo() } }.keyboardShortcut("z")
            Button("Redo \(container.store?.redoName ?? "")") { if !Self.text(\.canRedo, Selector(("redo:"))) { container.store?.redo() } }.keyboardShortcut("z", modifiers: [.command, .shift])
        }
        CommandGroup(after: .textEditing) { item("Find…", .find) }
        CommandGroup(replacing: .sidebar) {
            item("Board", .board); item("Week", .week); item("Scheduled", .scheduled); item("Review", .review); item("Archive", .archive)
            Divider()
            if let store = container.store { AppearanceMenu().environment(store) }
item(nav.hidesSidebar ? "Show Sidebar" : "Hide Sidebar", .sidebar)
        }
        CommandGroup(replacing: .help) {
            Button("Daykeep Help") { openWindow(id: "help") }.keyboardShortcut("?")
            Button("Keyboard Shortcuts") { nav.helpPage = "10-shortcuts"; openWindow(id: "help") }
            Button("What You Can Type") { nav.helpPage = "02-typing"; openWindow(id: "help") }
        }
    }

    private func item(_ title: String, _ action: AppAction) -> some View {
        Button(title) { if let s = container.store { container.showWindow(); action.run(s, nav) } }.keyboardShortcut(action.shortcut(container.store?.settings)).disabled(!action.isAvailable(container.store))
    }

    /// While typing, ⌘Z belongs to the text field.
    private static func text(_ can: KeyPath<UndoManager, Bool>, _ action: Selector) -> Bool {
        guard let view = NSApp.keyWindow?.firstResponder as? NSTextView, view.undoManager?[keyPath: can] == true else { return false }
        return NSApp.sendAction(action, to: nil, from: nil)
    }
}
