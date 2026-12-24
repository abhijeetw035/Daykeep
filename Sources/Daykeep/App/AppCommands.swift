import AppKit
import DaykeepServices
import SwiftUI

struct AppCommands: Commands {
    let container: AppContainer
    @Environment(\.openWindow) private var openWindow
    private var nav: Navigator { container.navigator }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Task") { container.showWindow(); nav.compose() }.keyboardShortcut("n")
            Button("New Card") { if let s = container.store { container.showWindow(); nav.show(.board); nav.editing = s.newNote() } }.keyboardShortcut("n", modifiers: [.command, .shift])
            Button("Quick Add…") { container.quickAdd() }
            Divider()
            Button("Focus") { container.showWindow(); nav.show(.board); nav.showsFocus = true }.keyboardShortcut("f", modifiers: [.command, .shift])
            Button("Brain Dump…") { container.showWindow(); nav.editing = nil; nav.sheet = .brainDump }.keyboardShortcut("d", modifiers: [.command, .shift]).disabled(container.store?.ai?.isOn != true)
            Button("Copy Standup") { copyStandup() }.keyboardShortcut("c", modifiers: [.command, .shift])
        }
        CommandGroup(replacing: .importExport) {
            Button("Import…") { container.importFile() }
            Button("Export…") { container.exportFile() }
            Button("Back Up Now") { Task { await container.backUp(tell: true) } }
        }
        CommandGroup(replacing: .undoRedo) {
            Button("Undo \(container.store?.undoName ?? "")") { if !Self.text(\.canUndo, Selector(("undo:"))) { container.store?.undo() } }.keyboardShortcut("z")
            Button("Redo \(container.store?.redoName ?? "")") { if !Self.text(\.canRedo, Selector(("redo:"))) { container.store?.redo() } }.keyboardShortcut("z", modifiers: [.command, .shift])
        }
        CommandGroup(after: .textEditing) { Button("Find…") { container.showWindow(); nav.find() }.keyboardShortcut("f") }
        CommandGroup(replacing: .sidebar) {
            ForEach(Array([("Board", Page.board), ("Week", .week), ("Scheduled", .scheduled), ("Review", .review), ("Archive", .archive)].enumerated()), id: \.offset) { i, item in
                Button(item.0) { container.showWindow(); nav.show(item.1) }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)")))
            }
            Divider()
            if let store = container.store { AppearanceMenu().environment(store) }
            Button(nav.hidesSidebar ? "Show Sidebar" : "Hide Sidebar") { nav.hidesSidebar.toggle() }.keyboardShortcut("s", modifiers: [.command, .control])
        }
        CommandGroup(replacing: .help) {
            Button("Daykeep Help") { openWindow(id: "help") }.keyboardShortcut("?")
            Button("Keyboard Shortcuts") { nav.helpPage = "10-shortcuts"; openWindow(id: "help") }
            Button("What You Can Type") { nav.helpPage = "02-typing"; openWindow(id: "help") }
        }
    }

    private func copyStandup() {
        guard let store = container.store else { return }
        Task { let live = await store.standup().text; StandupCard.copy(store.standupEdit ?? live); store.notice = Notice(text: "Standup copied", canUndo: false) }
    }

    /// While typing, ⌘Z belongs to the text field.
    private static func text(_ can: KeyPath<UndoManager, Bool>, _ action: Selector) -> Bool {
        guard let view = NSApp.keyWindow?.firstResponder as? NSTextView, view.undoManager?[keyPath: can] == true else { return false }
        return NSApp.sendAction(action, to: nil, from: nil)
    }
}
