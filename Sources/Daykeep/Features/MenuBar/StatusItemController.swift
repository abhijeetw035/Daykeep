import AppKit
import DaykeepDomain
import DaykeepServices
import Observation

/// The menu bar item and the Dock badge. The menu is only built when it opens.
@MainActor final class StatusItemController: NSObject, NSMenuDelegate {
    private let container: AppContainer, item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

    private let menu = NSMenu()
    private lazy var panel = TodayPanel(container: container)

    init(container: AppContainer) {
        self.container = container
        super.init()
        item.button?.image = Self.icon
        item.button?.imagePosition = .imageLeading
        menu.delegate = self
        item.button?.target = self; item.button?.action = #selector(clicked); item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        panel.closed = { [weak self] in self?.item.button?.highlight(false) }
        follow()
    }

    private var minute: Task<Void, Never>?

    /// The sun in its pocket. As a template, macOS colours it for light and dark menu bars. A run without the app bundle has a symbol instead.
    private static let icon: NSImage? = {
        let i = NSImage(named: "daykeep-menu-bar")
        i?.size = NSSize(width: 18, height: 18); i?.isTemplate = true; i?.accessibilityDescription = "Daykeep"
        return i ?? NSImage(systemSymbolName: "checklist", accessibilityDescription: "Daykeep")
    }()

    /// A click opens today's tasks. A right-click, or a click with Control, opens the menu.
    @objc private func clicked() {
        let e = NSApp.currentEvent
        if e?.type == .rightMouseDown || e?.modifierFlags.contains(.control) == true {
            panel.hide()
            item.menu = menu; item.button?.performClick(nil); item.menu = nil // set only now, or it would open on every click
            return
        }
        // The click that closes the panel must not open it again.
        if panel.isOpen { return panel.hide() }
        guard Date().timeIntervalSince(panel.closedAt) > 0.25, let button = item.button, let w = button.window, let screen = w.screen ?? NSScreen.main else { return }
        panel.show(under: w.convertToScreen(button.convert(button.bounds, to: nil)), on: screen)
        // macOS turns the highlight off when the click ends.
        Task { try? await Task.sleep(for: .milliseconds(60)); if panel.isOpen { button.highlight(true) } }
    }

    /// Runs again only when today's tasks or the timer change, and once a minute while the timer runs.
    private func follow() {
        let (open, running) = withObservationTracking { (container.store?.openToday ?? 0, container.store?.running) } onChange: { [weak self] in Task { @MainActor in self?.follow() } }
        minute?.cancel()
        if let running {
            minute = Task { [weak self] in
                while !Task.isCancelled {
                    let s = Date().timeIntervalSince(running.start)
                    self?.item.button?.title = " \(TimeSpent.exact(s))"
                    try? await Task.sleep(for: .seconds(60 - s.truncatingRemainder(dividingBy: 60) + 0.1), tolerance: .seconds(2))
                }
            }
        } else { item.button?.title = open > 0 ? " \(open)" : "" }
        item.button?.image = running == nil ? Self.icon : NSImage(systemSymbolName: "timer", accessibilityDescription: "Daykeep, timer running")
        item.button?.setAccessibilityLabel("Daykeep, \(open) to do" + (running == nil ? "" : ", timer running"))
        NSApp.dockTile.badgeLabel = open > 0 ? "\(open)" : nil
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let store = container.store else { return }
        let late = store.backlog.reduce(0) { $0 + $1.tasks.count }
        menu.addItem(info(store.openToday == 0 ? "Nothing left today" : "\(store.openToday) open today"))
        if late > 0 { menu.addItem(info("\(late) left over")) }
        let next = store.board.flatMap(\.open).filter { ($0.remindAt ?? .distantPast) > store.clock.now }.sorted { $0.remindAt! < $1.remindAt! }.prefix(3)
        if !next.isEmpty { menu.addItem(.separator()) }
        for t in next {
            menu.addItem(ActionItem("\(DayFormat.moment(t.remindAt!, today: store.today, calendar: store.clock.calendar))  \(t.text.prefix(40))") { [container] in container.showWindow(); container.navigator.editing = t.cardID })
        }
        menu.addItem(.separator())
        if let r = store.running {
            let text = (store.board.flatMap(\.tasks) + store.backlog.flatMap(\.tasks)).first { $0.id == r.taskID }?.text ?? "the timer"
            menu.addItem(ActionItem("Stop Timer: \(text.prefix(40))") { store.stopTimer() })
        } else if !store.focus.isEmpty {
            let start = NSMenuItem(title: "Start Timer", action: nil, keyEquivalent: ""), sub = NSMenu()
            for t in store.focus { sub.addItem(ActionItem(String(t.text.prefix(50))) { store.startTimer(t.id) }) }
            start.submenu = sub; menu.addItem(start)
        }
        menu.addItem(ActionItem("Quick Add…  \(store.settings.quickAdd?.name ?? "")") { [container] in container.quickAdd() })
        menu.addItem(ActionItem("Open Daykeep") { [container] in container.showWindow() })
        menu.addItem(.separator())
        menu.addItem(ActionItem("Quit Daykeep") { NSApp.terminate(nil) })
    }

    private func info(_ s: String) -> NSMenuItem { let i = NSMenuItem(title: s, action: nil, keyEquivalent: ""); i.isEnabled = false; return i }
}

/// A menu item that runs a closure.
final class ActionItem: NSMenuItem {
    private let run: () -> Void
    init(_ title: String, run: @escaping () -> Void) { self.run = run; super.init(title: title, action: #selector(fire), keyEquivalent: ""); target = self }
    @available(*, unavailable) required init(coder: NSCoder) { fatalError("Not used") }
    @objc private func fire() { run() }
}
