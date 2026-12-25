import AppKit
import DaykeepDomain
import DaykeepServices
import Observation

/// The menu bar item and the Dock badge. The menu is only built when it opens.
@MainActor final class StatusItemController: NSObject, NSMenuDelegate {
    private let container: AppContainer, item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

    init(container: AppContainer) {
        self.container = container
        super.init()
        item.button?.image = NSImage(systemSymbolName: "checklist", accessibilityDescription: "Daykeep")
        item.button?.imagePosition = .imageLeading
        let menu = NSMenu(); menu.delegate = self; item.menu = menu
        follow()
    }

    private var minute: Task<Void, Never>?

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
        item.button?.image = NSImage(systemSymbolName: running == nil ? "checklist" : "timer", accessibilityDescription: running == nil ? "Daykeep" : "Daykeep, timer running")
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
