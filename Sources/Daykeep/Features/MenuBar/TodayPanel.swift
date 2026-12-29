import AppKit
import DaykeepDomain
import DaykeepServices
import SwiftUI

/// Opens under the menu bar icon: add a task and tick today's, without going to the window.
@MainActor final class TodayPanel: NSPanel {
    private let container: AppContainer
    /// Called when it closes, however that happens.
    var closed: () -> Void = {}
    /// It grows and shrinks downwards, so its top edge stays under the menu bar.
    private var top: CGFloat?
    private var outside: Any?
    private(set) var closedAt = Date.distantPast
    private(set) var isOpen = false

    init(container: AppContainer) {
        self.container = container
        super.init(contentRect: NSRect(x: 0, y: 0, width: 330, height: 200), styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: true)
        isOpaque = false; backgroundColor = .clear; hasShadow = true; isReleasedWhenClosed = false; hidesOnDeactivate = false
        level = .popUpMenu; collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]; animationBehavior = .none
    }

    override var canBecomeKey: Bool { true }
    override func cancelOperation(_: Any?) { hide() }
    override func resignKey() { super.resignKey(); hide() }
    override func setFrame(_ r: NSRect, display: Bool) {
        var r = r
        if let top { r.origin.y = top - r.height }
        super.setFrame(r, display: display)
    }

    func show(under button: NSRect, on screen: NSScreen) {
        guard let store = container.store, !isOpen else { return }
        isOpen = true
        let area = screen.visibleFrame
        top = button.minY - 6
        // Made each time and dropped on closing, so it costs nothing while closed.
        let host = NSHostingController(rootView: TodayPanelView(room: max(160, area.height - 220), container: container) { [weak self] in self?.hide() }.environment(store))
        host.sizingOptions = .preferredContentSize
        contentViewController = host
        let size = host.view.fittingSize, x = min(max(button.midX - size.width * 0.8, area.minX + 8), area.maxX - size.width - 8)
        setFrame(NSRect(x: x, y: button.minY - 6 - size.height, width: size.width, height: size.height), display: true)
        outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in MainActor.assumeIsolated { self?.hide() } }
        fade(to: 1) {}
        makeKeyAndOrderFront(nil)
    }

    func hide() {
        guard isOpen else { return }
        isOpen = false; closedAt = Date()
        if let outside { NSEvent.removeMonitor(outside) }; outside = nil
        closed()
        fade(to: 0) { [weak self] in
            guard let self, !isOpen else { return }
            orderOut(nil); contentViewController = nil; top = nil
        }
    }

    private func fade(to alpha: CGFloat, done: @escaping @MainActor () -> Void) {
        if Ticking.reduced { alphaValue = alpha; return done() }
        if alpha == 1 { alphaValue = 0 }
        NSAnimationContext.runAnimationGroup { c in
            c.duration = alpha == 1 ? 0.2 : 0.12; c.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
            animator().alphaValue = alpha
        } completionHandler: { MainActor.assumeIsolated { done() } }
    }
}

struct TodayPanelView: View {
    /// The most the list may take before it scrolls.
    let room: CGFloat
    let container: AppContainer
    let close: () -> Void
    @Environment(DaykeepStore.self) private var store
    @State private var text = ""
    @State private var arrived = false
    @FocusState private var focused: Bool

    var body: some View {
        let ticking = Ticking.shared, tasks = Self.tasks(store).filter(ticking.isOpen)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) { Text("Today").font(Heading.font(20)).accessibilityAddTraits(.isHeader); Spacer(); Text(DayFormat.full(store.today, today: store.today)).foregroundStyle(Palette.soft) }
            TextField("Add a task", text: $text, prompt: Text("")).textFieldStyle(.plain).placeholder("Add a task…", when: text.isEmpty).focused($focused).padding(.horizontal, 12).frame(height: 36)
                .background(Palette.control, in: .rect(cornerRadius: 8)).padding(.top, 10).padding(.bottom, 6)
                .onSubmit(add).onExitCommand { if text.isEmpty { close() } else { text = "" } }
            if text.hasPrefix("/") { TemplateHint(text: text) { text = "/\($0.command)"; add() }.padding(.horizontal, 12).padding(.bottom, 6) }
            else if !text.trimmingCharacters(in: .whitespaces).isEmpty { HintLine(input: store.parse(text)).padding(.horizontal, 12).padding(.bottom, 6) }
            if tasks.isEmpty { Text("All done for today.").foregroundStyle(Palette.soft).padding(.vertical, 14).transition(.opacity) }
            else {
                ScrollView { VStack(spacing: 0) { ForEach(tasks) { row($0).transition(.opacity) } } }.scrollBounceBehavior(.basedOnSize).frame(maxHeight: room).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button { close(); container.showWindow() } label: { Text("Open Daykeep").fontWeight(.semibold).frame(minHeight: 36).contentShape(.rect) }.buttonStyle(.plain)
                Spacer()
                IconButton(title: "Settings", icon: "slider.horizontal.3") { close(); container.showSettings() }
            }.padding(.leading, 16).padding(.trailing, 10).padding(.vertical, 4).overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 0.5) }.padding(.horizontal, -16).padding(.top, 8)
        }
        .padding(EdgeInsets(top: 16, leading: 16, bottom: 4, trailing: 16)).frame(width: 330)
        .background(PanelGlass()).clipShape(.rect(cornerRadius: 14)).overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.edge, lineWidth: 0.5) }
        .offset(y: arrived || Ticking.reduced ? 0 : -8)
        .daykeepText().font(.system(size: 14)).onAppear { focused = true; withAnimation(.timingCurve(0.2, 0.9, 0.3, 1, duration: 0.2)) { arrived = true } }
    }

    /// The same tasks as the number by the icon, in the Board's order.
    static func tasks(_ store: DaykeepStore) -> [TaskItem] {
        store.board.filter { $0.card.day == store.today }.flatMap(\.tasks).sorted { ($1.priority, $0.order) < ($0.priority, $1.order) }
    }

    private func add() {
        let t = text.trimmingCharacters(in: .whitespaces)
        if !t.isEmpty { store.add(TemplateHint.chosen(t, store)); text = "" }
        focused = true
    }

    private func row(_ t: TaskItem) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Checkbox(task: t, wait: 0.75).padding(.top, 1)
            Button { close(); container.showWindow(); container.navigator.editing = t.cardID } label: {
                HStack(alignment: .top, spacing: 10) {
                    StruckText(text: AttributedString(IssueNumber.split(t.text).text), done: t.done, fresh: Ticking.shared.held[t.id] != nil).font(.system(size: 15)).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    if let r = t.remindAt { Text(TimeOfDay(r, calendar: store.clock.calendar).clock).font(.system(size: 13)).foregroundStyle(Palette.soft).padding(.top, 1) }
                    if t.priority != .mid { PriorityDot(priority: t.priority).padding(.top, 5) }
                }.contentShape(.rect)
            }.buttonStyle(Still()).help("Open its card")
        }.padding(.vertical, 8)
    }
}

/// A little see-through, and solid with Reduce Transparency.
private struct PanelGlass: View {
    @Environment(\.accessibilityReduceTransparency) private var solid
    var body: some View { if solid { Palette.popover } else { ZStack { Material(); Palette.popover.opacity(0.88) } } }

    private struct Material: NSViewRepresentable {
        func makeNSView(context: Context) -> NSVisualEffectView { let v = NSVisualEffectView(); v.material = .popover; v.blendingMode = .behindWindow; v.state = .active; return v }
        func updateNSView(_: NSVisualEffectView, context: Context) {}
    }
}
