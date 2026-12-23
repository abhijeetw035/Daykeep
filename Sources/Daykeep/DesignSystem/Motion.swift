import SwiftUI

/// The one animation Daykeep uses. With Reduce Motion on, changes happen at once.
private struct Motion<V: Equatable>: ViewModifier {
    let value: V
    @Environment(\.accessibilityReduceMotion) private var reduce
    func body(content: Content) -> some View { content.animation(reduce ? nil : .snappy(duration: 0.22), value: value) }
}

extension View {
    func motion(_ value: some Equatable) -> some View { modifier(Motion(value: value)) }
}

extension AnyTransition {
    @MainActor static var card: AnyTransition { .scale(scale: 0.96).combined(with: .opacity) }
    @MainActor static var row: AnyTransition { .opacity.combined(with: .offset(y: -4)) }
}
