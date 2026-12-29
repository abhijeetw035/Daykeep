import DaykeepDomain
import SwiftUI

/// The rounded, coloured card every page uses. `Colour` shows while the pointer or the keyboard is on it.
struct KeepCard<Content: View, Footer: View>: View {
    let fill: CardColor
    var recolor: ((CardColor) -> Void)?
    /// For a card that only sometimes has buttons.
    var hasFooter = true
    @ViewBuilder let content: Content
    /// Buttons along the bottom. Leave it empty for a card without any.
    @ViewBuilder let footer: Footer
    @State private var hovering = false
    @State private var choosing = false
    @FocusState private var focused: Bool

    private var footed: Bool { hasFooter && Footer.self != EmptyView.self }
    private var active: Bool { hovering || focused || choosing }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
            if footed { HStack(spacing: 18) { footer }.frame(maxWidth: .infinity, alignment: .leading).note().frame(minHeight: 44) } else { Color.clear.frame(height: 12) }
        }
        .padding(EdgeInsets(top: 18, leading: 20, bottom: 6, trailing: 20)).frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottomTrailing) {
            if active, let recolor {
                WordButton("Colour") { choosing = true }.frame(height: footed ? nil : 18).padding(.horizontal, 8).background(Palette.fill(fill), in: .capsule).padding(.trailing, 12).padding(.bottom, footed ? 12 : 2)
                    .popover(isPresented: $choosing) { ColorSwatches(selected: fill, dots: false) { recolor($0); choosing = false }.popoverSurface(padding: 18) }
            }
        }
        .cardSurface(fill)
        .contentShape(.rect(cornerRadius: 12)).onHover { hovering = $0 }.focused($focused)
    }
}

extension KeepCard where Footer == EmptyView {
    init(fill: CardColor, recolor: ((CardColor) -> Void)? = nil, @ViewBuilder content: () -> Content) { self.init(fill: fill, recolor: recolor, content: content) { EmptyView() } }
}

extension View {
    /// Reachable with Tab, with a rounded outline instead of the square blue box. A click doesn't mark it.
    func keyboardFocus(_ on: FocusState<Bool>.Binding, radius: CGFloat = 12) -> some View {
        focusable(interactions: .activate).focused(on).focusEffectDisabled().overlay { if on.wrappedValue { RoundedRectangle(cornerRadius: radius).strokeBorder(Palette.accent, lineWidth: 2).allowsHitTesting(false) } }
    }
}

/// A card's title with something small on the right.
struct CardHead<Trailing: View>: View {
    let title: String
    var label: TaskLabel?
    @ViewBuilder let trailing: Trailing

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row { Text(title).font(Heading.card).foregroundStyle(TitleTone()).lineLimit(1); if let label { LabelTag(label: label) } }
            VStack(alignment: .leading, spacing: 2) { row { Text(title).font(Heading.card).foregroundStyle(TitleTone()).fixedSize(horizontal: false, vertical: true) }; if let label { LabelTag(label: label) } } // narrow: the label goes under
        }.frame(minHeight: 29).padding(.bottom, 6)
    }

    private func row(@ViewBuilder _ name: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) { name(); Spacer(minLength: 4); trailing.note().lineLimit(1).fixedSize() }.accessibilityAddTraits(.isHeader)
    }
}

/// The 12 colours, six in a row. `dots` shows the stronger ones labels use.
struct ColorSwatches: View {
    let selected: CardColor, dots: Bool
    var size: CGFloat = 32, gap: CGFloat = 12
    let choose: (CardColor) -> Void

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(size), spacing: gap), count: 6), spacing: gap) {
            ForEach(CardColor.choices, id: \.self) { c in
                let on = c == selected || (selected == .storm && c == .fog)
                Button { choose(c) } label: {
                    Circle().fill(dots ? AnyShapeStyle(Palette.labelDot(c)) : AnyShapeStyle(Palette.swatch(c))).strokeBorder(Palette.outline)
                        .overlay { if on { Image(systemName: "checkmark").font(.system(size: size * 0.38, weight: .semibold)).foregroundStyle(c == .white && !dots ? Palette.ink : dots ? Palette.tick : Palette.onSelected) } }
                        .frame(width: size, height: size).overlay { if on { Circle().stroke(Palette.ink, lineWidth: 2).padding(-3) } }
                }.buttonStyle(.plain).help(c.name).accessibilityLabel(c.name).accessibilityAddTraits(on ? .isSelected : [])
            }
        }.frame(width: size * 6 + gap * 5)
    }
}
