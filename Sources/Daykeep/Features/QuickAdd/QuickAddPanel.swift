import AppKit
import DaykeepServices
import SwiftUI

/// Floats over the app you're in without bringing Daykeep forward. Made on first use, then reused.
final class QuickAddPanel: NSPanel {
    init(store: DaykeepStore) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 560, height: 90), styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView], backing: .buffered, defer: true)
        titlebarAppearsTransparent = true; titleVisibility = .hidden; isMovableByWindowBackground = true; isReleasedWhenClosed = false
        level = .floating; hidesOnDeactivate = false
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary] // opens on the desktop you're on and stays there
        for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { standardWindowButton(b)?.isHidden = true }
        let host = NSHostingController(rootView: QuickAddView { [weak self] in self?.orderOut(nil) }.environment(store))
        host.sizingOptions = .preferredContentSize
        contentViewController = host
    }

    override var canBecomeKey: Bool { true }
    override func resignKey() { super.resignKey(); orderOut(nil) }
    override func cancelOperation(_: Any?) { orderOut(nil) }

    func toggle() {
        if isVisible { return orderOut(nil) }
        if let screen = NSScreen.main?.visibleFrame { setFrameTopLeftPoint(NSPoint(x: screen.midX - frame.width / 2, y: screen.maxY - screen.height * 0.22)) }
        makeKeyAndOrderFront(nil)
    }
}

struct QuickAddView: View {
    let close: () -> Void
    @Environment(DaykeepStore.self) private var store
    @State private var shown = 0

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "checklist").foregroundStyle(Palette.accent)
            AddField(prompt: "Add a task…", focusTrigger: shown) { store.add($0); close() }.font(.title2)
        }
        .padding(20).frame(width: 560)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { if $0.object is QuickAddPanel { shown += 1 } }
    }
}
