import AppKit
import SwiftUI

/// Something unfolds, closes or takes another place. With Reduce Motion on, changes happen at once.
private struct Motion<V: Equatable>: ViewModifier {
    let value: V
    @Environment(\.accessibilityReduceMotion) private var reduce
    func body(content: Content) -> some View { content.animation(reduce ? nil : .glide(0.26), value: value) }
}

extension Animation {
    /// The curve for everything that moves: a quick start, a soft end, no bounce. `nil` with Reduce Motion, so things change at once.
    @MainActor static func glide(_ seconds: Double) -> Animation? { Ticking.reduced ? nil : .timingCurve(0.32, 0.72, 0, 1, duration: seconds) }
}

extension View {
    func motion(_ value: some Equatable) -> some View { modifier(Motion(value: value)) }
}

extension AnyTransition {
    @MainActor static var card: AnyTransition { .scale(scale: 0.96).combined(with: .opacity) }
    @MainActor static var row: AnyTransition {
        // Leaving, it fades quickly, so the rows that move up don't run through it.
        .asymmetric(insertion: .opacity.combined(with: .offset(y: -4)), removal: .opacity.animation(.easeOut(duration: 0.12)))
    }
    /// Menus and panels of our own: a quick fade, moving down 6 points.
    @MainActor static var menu: AnyTransition { .opacity.animation(.easeOut(duration: 0.15)).combined(with: Ticking.reduced ? .identity : .offset(y: -6).animation(.glide(0.26))) }
}

extension NSWindow {
    /// Fades from how the window looks now to how it is about to look, all of it together.
    static func fadeAll(_ seconds: Double = 0.25) {
        for w in NSApp.windows where w.isVisible {
            guard let layer = (w.contentView?.superview ?? w.contentView)?.layer else { continue }
            let t = CATransition(); t.type = .fade; t.duration = seconds; t.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            layer.add(t, forKey: "daykeep.fade")
        }
    }
}

private struct PageWidthKey: EnvironmentKey { static let defaultValue: CGFloat? = nil }
extension EnvironmentValues {
    /// How wide the page is, or will be once the AI panel or sidebar has stopped moving.
    var pageWidth: CGFloat? { get { self[PageWidthKey.self] } set { self[PageWidthKey.self] = newValue } }
}

/// Lays a page out once, at the width it ends up with, and lets each card glide straight to its new place.
/// Otherwise it would be laid out for every width in between, and cards would be squeezed and then jump when a column goes.
struct SettledWidth: ViewModifier {
    @Environment(\.pageWidth) private var width
    /// Text that wraps differently does so at once. Its words would slide through each other.
    func body(content: Content) -> some View { Once(width: width) { content.contentTransition(.identity) } }

    private struct Once: Layout {
        let width: CGFloat?
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let s = subviews.first?.sizeThatFits(ProposedViewSize(width: width ?? proposal.width, height: proposal.height)) ?? .zero
            return CGSize(width: proposal.width ?? s.width, height: s.height)
        }
        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: width ?? bounds.width, height: bounds.height))
        }
    }
}
