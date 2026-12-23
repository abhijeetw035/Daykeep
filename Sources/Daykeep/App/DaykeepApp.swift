import AppKit
import DaykeepServices
import SwiftUI

@main struct DaykeepApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("Daykeep", id: "main") { MainWindow().environment(delegate.container).environment(delegate.container.navigator) }
            .windowStyle(.hiddenTitleBar).defaultSize(width: 1180, height: 800)
            .commands { AppCommands(container: delegate.container) }
        Settings { SettingsView().environment(delegate.container) }
    }
}

struct MainWindow: View {
    @Environment(AppContainer.self) private var container
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Group {
            if let store = container.store { RootView().environment(store) }
            else if let failure = container.failure { ContentUnavailableView("Daykeep couldn’t open your data", systemImage: "externaldrive.badge.xmark", description: Text(failure)).padding(40) }
            else { ProgressView().frame(minWidth: 620, minHeight: 440) }
        }.onAppear { container.showWindow = { [openWindow] in openWindow(id: "main"); NSApp.activate() } }
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    let container = AppContainer()

    func applicationDidFinishLaunching(_: Notification) {
        Task { await container.open() }
        // The day can change at midnight, on waking, or when the clock or time zone changes.
        for name in [.NSCalendarDayChanged, .NSSystemClockDidChange, .NSSystemTimeZoneDidChange] as [Notification.Name] {
            NotificationCenter.default.addObserver(self, selector: #selector(timeChanged), name: name, object: nil)
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(timeChanged), name: NSWorkspace.didWakeNotification, object: nil)
    }

    @objc nonisolated private func timeChanged() { Task { @MainActor in await container.timeChanged() } }

    /// Closing the window leaves the menu bar item and reminders running.
    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows visible: Bool) -> Bool { if !visible { container.showWindow() }; return true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        sender.keyWindow?.makeFirstResponder(nil) // saves a field that is still being edited
        Task { await container.shutDown(); sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }
}
