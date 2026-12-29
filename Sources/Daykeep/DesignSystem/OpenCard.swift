import DaykeepDomain
import SwiftUI

/// Where the cards are on the page, so an open card can grow out of its own place and go back into it.
@MainActor final class CardFrames {
    static let shared = CardFrames()
    static let leftOver = UUID(uuidString: "00000000-0000-0000-0000-00000000C0DE")!
    private var frames: [UUID: CGRect] = [:]
    subscript(id: UUID) -> CGRect? { get { frames[id] } set { frames[id] = newValue } }
}

extension View {
    /// Remembers where this card is, and leaves its place empty while it is open.
    func opens(from id: UUID, hidden: Bool) -> some View {
        opacity(hidden ? 0 : 1).onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { CardFrames.shared[id] = $0 }.onDisappear { CardFrames.shared[id] = nil }
    }
    /// Parts only an open card has. They come in during the last part of the growing.
    func arrivesLate() -> some View { modifier(ArrivesLate()) }
}

private struct CardIsOpenKey: EnvironmentKey { static let defaultValue = true }
private struct LeaveCardKey: EnvironmentKey { static let defaultValue: @MainActor @Sendable (Bool) -> Void = { _ in } }
extension EnvironmentValues {
    var cardIsOpen: Bool { get { self[CardIsOpenKey.self] } set { self[CardIsOpenKey.self] = newValue } }
    /// Closes the open card: back into its place, or with `false` by fading, for a card that is going away.
    var leaveCard: @MainActor @Sendable (_ intoPlace: Bool) -> Void { get { self[LeaveCardKey.self] } set { self[LeaveCardKey.self] = newValue } }
}

private struct ArrivesLate: ViewModifier {
    @Environment(\.cardIsOpen) private var open
    func body(content: Content) -> some View { content.opacity(open ? 1 : 0).animation(Ticking.reduced ? nil : .easeOut(duration: 0.16).delay(open ? 0.12 : 0), value: open) }
}

/// The frame of anything that opens over the dimmed page.
struct OpenCard<Content: View>: View {
    let id: UUID, fill: CardColor
    let close: () -> Void
    @ViewBuilder let content: Content
    @Environment(Navigator.self) private var nav
    @State private var open = false
    @State private var closing = false
    @State private var height: CGFloat = 0
    /// The place it came from, or goes back to. `nil` fades instead.
    @State private var place: CGRect?

    init(id: UUID, fill: CardColor, close: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        self.id = id; self.fill = fill; self.close = close; self.content = content()
        _place = State(initialValue: CardFrames.shared[id]) // known before the first frame, so it can grow from there
    }

    private static var top: CGFloat { 56 }
    private var curve: Animation? { Ticking.reduced ? nil : .timingCurve(0.2, 0.9, 0.25, 1, duration: 0.3) }

    var body: some View {
        GeometryReader { g in
            let width = min(600, g.size.width - 48), full = CGRect(x: (g.size.width - width) / 2, y: Self.top, width: width, height: height), now = open ? full : place ?? full
            ZStack(alignment: .topLeading) {
                Button { leave(true, in: g.size) } label: { Palette.veil.opacity(open ? 1 : 0).animation(Ticking.reduced ? nil : .easeOut(duration: 0.26), value: open).contentShape(.rect) }
                    .buttonStyle(Still()).focusable(false).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 10) { content }
                    .padding(EdgeInsets(top: 24, leading: 26, bottom: 18, trailing: 26)).frame(width: width, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { new in let first = height == 0; height = new; if first { Task { start() } } } // after it has been drawn once in its old place
                    .geometryGroup() // the contents travel with the frame instead of on their own
                    .frame(width: now.width, height: now.height, alignment: .topLeading).clipShape(.rect(cornerRadius: 14))
                    .cardSurface(fill, radius: 14).contentShape(.rect(cornerRadius: 14)).onTapGesture {}
                    .shadow(color: .black.opacity(open ? 0.25 : 0), radius: 30, y: 14).offset(x: now.minX, y: now.minY).opacity(open || place != nil ? 1 : 0)
                    .accessibilityAddTraits(.isModal)
            }
            .environment(\.cardIsOpen, open).environment(\.leaveCard) { leave($0, in: g.size) }
            .background { Button("Close") { leave(true, in: g.size) }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
            .onExitCommand { leave(true, in: g.size) }
        }
        .onDisappear { if nav.raised == id { nav.raised = nil } }
    }

    private func start() {
        nav.raised = id
        withAnimation(curve) { open = true }
    }

    private func leave(_ intoPlace: Bool, in size: CGSize) {
        guard !closing else { return }
        closing = true
        // It may have moved, or be scrolled out of sight by now.
        place = intoPlace ? CardFrames.shared[id].flatMap { $0.intersects(CGRect(origin: .zero, size: size).insetBy(dx: 0, dy: 40)) ? $0 : nil } : nil
        if Ticking.reduced { return close() }
        withAnimation(curve) { open = false } completion: { close() }
    }
}

/// A button that doesn't change while it is pressed.
struct Still: ButtonStyle { func makeBody(configuration: Configuration) -> some View { configuration.label } }
