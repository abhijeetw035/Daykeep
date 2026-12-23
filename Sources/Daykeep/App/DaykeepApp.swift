import AppKit
import DaykeepServices
import SwiftUI

@main struct DaykeepApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("Daykeep", id: "main") { MainWindow().environment(delegate.container) }
            .windowStyle(.hiddenTitleBar).defaultSize(width: 1180, height: 800)
            .commands { UndoCommands(container: delegate.container) }
    }
}

struct MainWindow: View {
    @Environment(AppContainer.self) private var container
    var body: some View {
        if let store = container.store { RootView().environment(store) }
        else if let failure = container.failure { ContentUnavailableView("Daykeep couldn’t open your data", systemImage: "externaldrive.badge.xmark", description: Text(failure)).padding(40) }
        else { ProgressView().frame(minWidth: 620, minHeight: 440) }
    }
}

/// While typing, ⌘Z belongs to the text field. Otherwise it undoes the last action.
struct UndoCommands: Commands {
    let container: AppContainer
    var body: some Commands {
        CommandGroup(replacing: .undoRedo) {
            Button("Undo \(container.store?.undoName ?? "")") { if !Self.text(\.canUndo, Selector(("undo:"))) { container.store?.undo() } }.keyboardShortcut("z")
            Button("Redo \(container.store?.redoName ?? "")") { if !Self.text(\.canRedo, Selector(("redo:"))) { container.store?.redo() } }.keyboardShortcut("z", modifiers: [.command, .shift])
        }
    }

    private static func text(_ can: KeyPath<UndoManager, Bool>, _ action: Selector) -> Bool {
        guard let view = NSApp.keyWindow?.firstResponder as? NSTextView, view.undoManager?[keyPath: can] == true else { return false }
        return NSApp.sendAction(action, to: nil, from: nil)
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    let container = AppContainer()

    func applicationDidFinishLaunching(_: Notification) {
        container.showWindow = { NSApp.activate(); NSApp.windows.first { $0.identifier?.rawValue.contains("main") == true }?.makeKeyAndOrderFront(nil) }
        Task { await container.open() }
        // The day can change at midnight, on waking, or when the clock or time zone changes.
        for name in [.NSCalendarDayChanged, .NSSystemClockDidChange, .NSSystemTimeZoneDidChange] as [Notification.Name] {
            NotificationCenter.default.addObserver(self, selector: #selector(timeChanged), name: name, object: nil)
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(timeChanged), name: NSWorkspace.didWakeNotification, object: nil)
    }

    @objc nonisolated private func timeChanged() {
        Task { @MainActor in
            container.store?.start(); await container.store?.settled()
            await container.backUp()
            try? await Task.sleep(for: .seconds(5)) // after waking, macOS first shows what it had queued
            await container.reminders?.catchUp()
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        sender.keyWindow?.makeFirstResponder(nil) // saves a field that is still being edited
        Task { await container.shutDown(); sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }
}
