import AppKit
import DaykeepServices
import SwiftUI

/// Floats over the app you're in without bringing Daykeep forward. Made on first use, then reused.
final class QuickAddPanel: NSPanel {
    init(store: DaykeepStore) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 620, height: 110), styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: true)
        isReleasedWhenClosed = false; isOpaque = false; backgroundColor = .clear; hasShadow = true
        level = .floating; hidesOnDeactivate = false
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary] // opens on the desktop you're on and stays there
        let host = NSHostingController(rootView: QuickAddView { [weak self] in self?.orderOut(nil) }.environment(store))
        host.sizingOptions = .preferredContentSize
        contentViewController = host
    }

    override var canBecomeKey: Bool { true }
    override func resignKey() { super.resignKey(); orderOut(nil) }
    override func cancelOperation(_: Any?) { orderOut(nil) }

    func toggle() {
        if isVisible { return orderOut(nil) }
        if let screen = NSScreen.main?.visibleFrame { setFrameTopLeftPoint(Self.place(on: screen, size: frame.size, moved: moved)) }
        makeKeyAndOrderFront(nil)
    }

    // MARK: Moving it

    /// How far it was dragged from its usual place. It opens there again, on whichever screen you're on.
    private var moved = CGSize(width: Saved.defaults?.double(forKey: "quickAddX") ?? 0, height: Saved.defaults?.double(forKey: "quickAddY") ?? 0)
    private var grabbed: NSPoint?
    private var dragging = false

    private static func usual(_ screen: NSRect, _ size: NSSize) -> NSPoint { NSPoint(x: screen.midX - size.width / 2, y: screen.maxY - screen.height * 0.22) }

    /// The top left corner, always completely on the screen.
    static func place(on screen: NSRect, size: NSSize, moved: CGSize) -> NSPoint {
        let p = usual(screen, size)
        return NSPoint(x: max(screen.minX, min(p.x + moved.width, screen.maxX - size.width)), y: min(screen.maxY, max(p.y + moved.height, screen.minY + size.height)))
    }

    /// Drag it anywhere but the text. SwiftUI keeps the mouse to itself, so macOS can't do this for us. A click without moving still does its job.
    override func sendEvent(_ e: NSEvent) {
        switch e.type {
        case .leftMouseDown:
            let hit = contentView.flatMap { $0.hitTest($0.superview?.convert(e.locationInWindow, from: nil) ?? e.locationInWindow) }
            grabbed = hit is NSText || hit is NSTextField ? nil : e.locationInWindow; dragging = false
        case .leftMouseDragged:
            guard let from = grabbed else { break }
            let by = CGSize(width: e.locationInWindow.x - from.x, height: e.locationInWindow.y - from.y)
            if !dragging, hypot(by.width, by.height) < 3 { return }
            dragging = true
            setFrameOrigin(NSPoint(x: frame.minX + by.width, y: frame.minY + by.height))
            return
        case .leftMouseUp:
            grabbed = nil
            if dragging { dragging = false; keepPlace() }
        default: break
        }
        super.sendEvent(e)
    }

    private func keepPlace() {
        guard let s = screen?.visibleFrame else { return }
        let p = Self.usual(s, frame.size)
        moved = CGSize(width: frame.minX - p.x, height: frame.maxY - p.y)
        Saved.defaults?.set(moved.width, forKey: "quickAddX"); Saved.defaults?.set(moved.height, forKey: "quickAddY")
    }
}

struct QuickAddView: View {
    let close: () -> Void
    @Environment(DaykeepStore.self) private var store

    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Add a task", text: $text, prompt: Text("")).placeholder("Add a task…", when: text.isEmpty).font(.system(size: 16)).focused($focused).modifier(FieldBox(focused: focused)).onSubmit(add)
            HStack(alignment: .top, spacing: 14) {
                if text.hasPrefix("/") { TemplateHint(text: text) { text = "/\($0.command)"; add() } }
                else if !text.trimmingCharacters(in: .whitespaces).isEmpty { HintLine(input: store.parse(text)) }
                Spacer(minLength: 0)
                key("Return", "Add"); key("Esc", "Close")
            }.padding(.horizontal, 18).frame(minHeight: 28, alignment: .top)
        }
        .padding(14).frame(width: 620).background(Palette.background, in: .rect(cornerRadius: 16)).overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Palette.edge, lineWidth: 0.5) }.daykeepText().ignoresSafeArea()
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { if $0.object is QuickAddPanel { focused = true } }
    }

    private func add() { if !text.trimmingCharacters(in: .whitespaces).isEmpty { store.add(TemplateHint.chosen(text, store)); text = "" }; close() }

    private func key(_ name: String, _ what: String) -> some View {
        HStack(spacing: 7) { Text(name).padding(.horizontal, 8).padding(.vertical, 2).background(Palette.control, in: .rect(cornerRadius: 6)); Text(what) }.note().fixedSize().accessibilityElement(children: .combine)
    }
}
