import AppKit
import DaykeepServices
import SwiftUI

@main struct DaykeepApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    init() {
        // macOS keeps a picture of the window, about 15 MB, to show while relaunching. Daykeep opens
        // faster than that helps, and its size and position are remembered separately.
        UserDefaults.standard.register(defaults: ["ApplePersistence": false])
        // Thin scroll bars that show only while scrolling, in every window, also with a mouse connected.
        // For this run of Daykeep only: nothing is saved, and other apps keep the choice made in System Settings.
        var forThisRun = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        forThisRun["AppleShowScrollBars"] = "WhenScrolling"
        UserDefaults.standard.setVolatileDomain(forThisRun, forName: UserDefaults.argumentDomain)
    }

    var body: some Scene {
        Window(AppPaths.isTestCopy ? "Daykeep Test" : "Daykeep", id: "main") { MainWindow().environment(delegate.container).environment(delegate.container.navigator) }
            .windowStyle(.hiddenTitleBar).defaultSize(width: 1180, height: 800)
            .commands { AppCommands(container: delegate.container) }
        Window("Daykeep Help", id: "help") { HelpView().environment(delegate.container.navigator) }.defaultSize(width: 820, height: 600).commandsRemoved()
        Settings { SettingsView().environment(delegate.container) }.windowResizability(.contentSize)
    }
}

struct MainWindow: View {
    @Environment(AppContainer.self) private var container
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @State private var closed = false

    var body: some View {
        Group {
            // SwiftUI keeps a closed window's views in memory, so they are dropped here.
            if closed { Color.clear }
            else if let store = container.store { RootView().environment(store) }
            else if let problem = container.unreadable { UnreadableData(problem: problem) }
            else if let failure = container.failure { ContentUnavailableView("Daykeep couldn’t open your data", systemImage: "externaldrive.badge.xmark", description: Text(failure)).padding(40) }
            else { PlainWindow() }
        }
        .onAppear {
            container.showWindow = { [openWindow] in openWindow(id: "main"); NSApp.activate() }
            container.showSettings = { [openSettings] in NSApp.activate(); openSettings() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { note in
            if Self.isMain(note.object) { closed = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { if Self.isMain($0.object) { closed = false } }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)) { if Self.isMain($0.object), ($0.object as? NSWindow)?.isVisible == true { closed = false } }
    }

    static func isMain(_ window: Any?) -> Bool { (window as? NSWindow)?.identifier?.rawValue.hasPrefix("main") == true }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    let container = AppContainer()

    func applicationWillFinishLaunching(_: Notification) { Saved.applyLook() }

    func applicationDidFinishLaunching(_: Notification) {
        Opening.shared.plan(.standard, atLogin: Opening.startedAtLogin, container.navigator)
        Task { await container.open() }
        // SwiftUI leaves the cursor, or the focus outline, where it was when you click on nothing.
        NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
            MainActor.assumeIsolated { Self.leaveFocus(event) }
            return event
        }
        // The day can change at midnight, on waking, or when the clock or time zone changes.
        for name in [.NSCalendarDayChanged, .NSSystemClockDidChange, .NSSystemTimeZoneDidChange] as [Notification.Name] {
            NotificationCenter.default.addObserver(self, selector: #selector(timeChanged), name: name, object: nil)
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(woke), name: NSWorkspace.didWakeNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(willSleep), name: NSWorkspace.willSleepNotification, object: nil)
    }

    private static func leaveFocus(_ event: NSEvent) {
        guard let w = event.window, MainWindow.isMain(w), let view = w.firstResponder as? NSView, view !== w.contentView else { return }
        // While a field is edited, the focus belongs to a text view that works for it.
        let owner = (view as? NSTextView).flatMap { $0.isFieldEditor ? $0.delegate as? NSView : nil } ?? view
        if !owner.convert(owner.bounds, to: nil).insetBy(dx: -12, dy: -12).contains(event.locationInWindow) { w.makeFirstResponder(nil) }
    }

    @objc nonisolated private func willSleep() { MainActor.assumeIsolated { container.sleptAt = Date() } }
    @objc nonisolated private func woke() { Task { @MainActor in if let at = container.sleptAt { container.sleptAt = nil; container.store?.slept(from: at) }; await container.timeChanged() } }
    @objc nonisolated private func timeChanged() { Task { @MainActor in await container.timeChanged() } }

    /// Notifications may have been turned on or off in System Settings in the meantime.
    func applicationDidBecomeActive(_: Notification) { Task { await container.reminders?.refresh() } }

    /// Closing the window leaves the menu bar item and reminders running.
    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows visible: Bool) -> Bool { if !visible { container.showWindow() }; return true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        sender.keyWindow?.makeFirstResponder(nil) // saves a field that is still being edited
        Task { await container.shutDown(); sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }
}
