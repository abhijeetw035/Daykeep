import AppKit
import Testing
@testable import Daykeep

@Suite @MainActor struct OpeningTests {
    @Test func sunriseOnlyForSomeoneNew() {
        func choose(isNew: Bool = false, atLogin: Bool = false, reduced: Bool = false, asked: Bool = false, free: Bool = true) -> Opening.Kind { Opening.choose(isNew: isNew, atLogin: atLogin, reduced: reduced, asked: asked) { free } }
        #expect(choose(isNew: true) == .sunrise && choose() == .quick && choose(asked: true) == .sunrise)
        #expect(choose(isNew: true, free: false) == .quick) // shown before, or that couldn't be saved
        #expect(choose(isNew: true, reduced: true) == .fade && choose(reduced: true, asked: true) == .fade)
        #expect(choose(isNew: true, atLogin: true) == .none && choose(atLogin: true, asked: true) == .none)
    }

    /// Someone who already has tasks must not use up, or save, that Sunrise was shown.
    @Test func othersDontClaimIt() { _ = Opening.choose(isNew: false, atLogin: false, reduced: false, asked: false) { Issue.record("claimed"); return true } }

    @Test func onlyTextGoesToTheAddField() throws {
        func key(_ s: String, _ code: UInt16 = 0) throws -> Bool { Opening.isText(try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: code))) }
        #expect(try key("a") && key("é") && key("/") && !key("\r", 36) && !key("\u{1B}", 53) && !key("\t", 48) && !key("\u{7F}", 51) && !key("\u{F700}", 126))
    }
}

@Suite @MainActor struct QuickAddPanelTests {
    @Test func dragsAndOpensThereAgain() async throws {
        let panel = QuickAddPanel(store: try await sampleStore()); panel.toggle(); defer { panel.orderOut(nil) }
        for _ in 0..<10 { try await Task.sleep(for: .milliseconds(20)) }
        func mouse(_ t: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) throws { panel.sendEvent(try #require(NSEvent.mouseEvent(with: t, location: NSPoint(x: x, y: y), modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))) }
        let start = panel.frame.origin
        try mouse(.leftMouseDown, 200, 20); try mouse(.leftMouseDragged, 201, 20); #expect(panel.frame.origin == start) // only a click
        try mouse(.leftMouseDragged, 150, 10); try mouse(.leftMouseUp, 200, 20)
        #expect(panel.frame.origin == NSPoint(x: start.x - 50, y: start.y - 10))
        // From the text, dragging selects words instead.
        let there = panel.frame.origin, field = NSPoint(x: 200, y: panel.frame.height - 38)
        let root = try #require(panel.contentView); let hit = root.hitTest(root.superview?.convert(field, from: nil) ?? field); #expect(hit is NSText || hit is NSTextField, "\(String(describing: hit))")
        panel.toggle(); panel.toggle(); #expect(panel.isVisible && panel.frame.origin == there)
    }

    @Test func staysOnTheScreen() {
        let s = NSRect(x: 0, y: 0, width: 1000, height: 800), size = NSSize(width: 620, height: 110)
        #expect(QuickAddPanel.place(on: s, size: size, moved: .zero) == NSPoint(x: 190, y: 624))
        #expect(QuickAddPanel.place(on: s, size: size, moved: CGSize(width: 5000, height: -5000)) == NSPoint(x: 380, y: 110))
        #expect(QuickAddPanel.place(on: s, size: size, moved: CGSize(width: -5000, height: 5000)) == NSPoint(x: 0, y: 800))
    }
}
