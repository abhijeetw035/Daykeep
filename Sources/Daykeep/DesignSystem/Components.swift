import DaykeepDomain
import DaykeepServices
import SwiftUI

struct Dot: View {
    let color: Tone
    var size: CGFloat = 9
    var body: some View { Circle().fill(color).strokeBorder(Palette.ink.opacity(0.18), lineWidth: 0.5).frame(width: size, height: size).accessibilityHidden(true) }
}

/// Solid red is high, solid amber is mid, a blue ring is low, so they differ without colour too.
struct PriorityDot: View {
    let priority: Priority
    var body: some View {
        Group { if priority == .low { Circle().strokeBorder(Palette.low, lineWidth: 2) } else { Circle().fill(Palette.dot(priority)) } }
            .frame(width: 9, height: 9).accessibilityLabel("\(priority.name.capitalized) priority")
    }
}

/// A small icon with a word after it, on the line under a task.
struct Detail: View {
    let text: String, icon: String
    /// One text instead of three views: a full board has a hundred of these.
    var body: some View { Text("\(Text(Image(systemName: icon)).font(.system(size: 12)))\u{2002}\(text)").lineLimit(1).accessibilityLabel(text) }
}

struct LabelTag: View {
    let label: TaskLabel
    var body: some View { HStack(spacing: 6) { Dot(color: Palette.labelDot(label.color)); Text(label.title).lineLimit(1) }.note() }
}

struct IconButton: View {
    let title: String, icon: String
    var size: CGFloat = 36, active = false
    let action: () -> Void

    var body: some View {
        Button(title, systemImage: icon, action: action).labelStyle(.iconOnly).buttonStyle(SpotStyle(size: size, active: active)).font(.system(size: size < 32 ? 13 : 15)).foregroundStyle(active || size < 32 ? Palette.ink : Palette.soft).help(title)
    }
}

/// The square or round area of an icon button or icon menu. It is part of the button, so all of it can be clicked.
/// A frame put around a button from outside only looks like one.
struct SpotStyle: ButtonStyle {
    var size: CGFloat = 36, active = false
    func makeBody(configuration: Configuration) -> some View { Spot(label: configuration.label, size: size, active: active).modifier(Press(down: configuration.isPressed)) }

    private struct Spot<L: View>: View {
        let label: L, size: CGFloat, active: Bool
        @State private var hovering = false
        var body: some View { label.frame(width: size, height: size).background { RoundedRectangle(cornerRadius: size < 32 ? 6 : size / 2).fill(Palette.hover).opacity(hovering || active ? 1 : 0) }.contentShape(.rect).onHover { h in withAnimation(.easeOut(duration: 0.16)) { hovering = h } } }
    }
}

/// Plain, with room around the words that can be clicked too.
struct RoomStyle: ButtonStyle {
    var width: CGFloat?, height: CGFloat?, side: CGFloat = 0
    func makeBody(configuration: Configuration) -> some View { configuration.label.padding(.horizontal, side).frame(minWidth: width, minHeight: height).contentShape(.rect).opacity(configuration.isPressed ? 0.6 : 1) }
}

/// A plain word that acts, such as "Move to today" at the bottom of a card.
struct WordButton: View {
    let title: String
    var strong = false, danger = false
    let action: () -> Void
    @State private var hovering = false

    init(_ title: String, strong: Bool = false, danger: Bool = false, action: @escaping () -> Void) { self.title = title; self.strong = strong; self.danger = danger; self.action = action }

    var body: some View {
        Button(action: action) { Text(title).underline(hovering).lineLimit(1).padding(.vertical, 5) }.buttonStyle(RoomStyle()).font(.system(size: 14, weight: strong ? .semibold : .regular))
            .foregroundStyle(danger ? Palette.danger : strong ? Palette.ink : Palette.soft).onHover { hovering = $0 }.fixedSize()
    }
}

/// A small filled button on a card.
struct SmallButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Face(c: configuration) }

    private struct Face: View {
        let c: Configuration
        @State private var hovering = false
        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 7)
            c.label.lineLimit(1).fixedSize().font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.ink).padding(.horizontal, 10).frame(minHeight: 28)
                .background { shape.fill(Palette.lateButton).overlay { shape.fill(Palette.hover).opacity(hovering ? 1 : 0) } }.contentShape(shape).modifier(Press(down: c.isPressed))
                .onHover { h in withAnimation(.easeOut(duration: 0.16)) { hovering = h } }
        }
    }
}

/// Buttons in windows: outlined, filled for the main one, red for deleting.
struct BoxButton: ButtonStyle {
    enum Kind { case plain, main, delete }
    var kind = Kind.plain
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.lineLimit(1).font(.system(size: 15, weight: kind == .plain ? .regular : .semibold)).foregroundStyle(kind == .plain ? Palette.ink : kind == .main ? Palette.onMain : Palette.white)
            .padding(.horizontal, 16).frame(minHeight: 36).background(kind == .plain ? .clear : kind == .main ? Palette.main : Palette.deleteButton, in: .rect(cornerRadius: 8))
            .overlay { if kind == .plain { RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.outline) } }
            .opacity(enabled ? 1 : 0.45).contentShape(.rect).modifier(Press(down: configuration.isPressed))
    }
}

struct RoundButton: View {
    let title: String, icon: String
    let action: () -> Void
    var body: some View {
        Button(action: action) { Label(title, systemImage: icon).labelStyle(.iconOnly).font(.system(size: 15, weight: .medium)).frame(width: 44, height: 44).background(Palette.background, in: .circle).overlay { Circle().strokeBorder(Palette.outline) } }
            .buttonStyle(RoomStyle()).help(title)
    }
}

struct Checkbox: View {
    let task: TaskItem
    /// A full board has a hundred, and real buttons would cost it 5 MB. VoiceOver can't tell the difference.
    var light = false
    /// Seconds a ticked task stays before it moves.
    var wait = 0.65
    @Environment(DaykeepStore.self) private var store

    var body: some View {
        let ticking = Ticking.shared, now = ticking.now(task), mark = CheckMark(on: now.done, fresh: ticking.held[task.id] != nil), tick = { ticking.tick(task, store, after: wait) }
        Group {
            if light { mark.onTapGesture(perform: tick).accessibilityElement().accessibilityAddTraits(.isButton).accessibilityAction(.default, tick) }
            else { Button(action: tick) { mark }.buttonStyle(.plain) }
        }.accessibilityLabel(now.done ? "Mark not done: \(task.text)" : "Mark done: \(task.text)")
    }
}

struct CheckMark: View {
    let on: Bool
    /// Just ticked, so it dips and the tick is drawn.
    var fresh = false
    @Environment(\.colorScheme) private var scheme
    @State private var dips = false

    var body: some View {
        RoundedRectangle(cornerRadius: 4).fill(on ? Palette.ticked : Palette.box).strokeBorder(on ? Palette.ticked : Palette.boxLine, lineWidth: scheme == .dark ? 1.5 : 1)
            .overlay { if on { Drawn(fresh: fresh) } }.frame(width: 18, height: 18).scaleEffect(dips ? 0.82 : 1).contentShape(.rect)
            .onChange(of: fresh) {
                guard fresh else { return }
                withAnimation(.easeOut(duration: 0.1)) { dips = true } completion: { withAnimation(.spring(duration: 0.18, bounce: 0.5)) { dips = false } }
            }
    }

    private struct Drawn: View {
        let fresh: Bool
        @State private var part: CGFloat = 0
        var body: some View {
            TickShape().trim(from: 0, to: fresh ? part : 1).stroke(Palette.tick, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                .onAppear { withAnimation(.easeOut(duration: 0.2).delay(0.06)) { part = 1 } }
        }
    }
}

/// A box with an outline that thickens while you type in it.
struct FieldBox: ViewModifier {
    let focused: Bool
    var height: CGFloat = 48, radius: CGFloat = 12
    func body(content: Content) -> some View {
        content.textFieldStyle(.plain).padding(.horizontal, height > 40 ? 18 : 11).frame(minHeight: height).background(Palette.background, in: .rect(cornerRadius: radius))
            .overlay { RoundedRectangle(cornerRadius: radius).strokeBorder(focused ? AnyShapeStyle(Palette.accent) : AnyShapeStyle(Palette.outline), lineWidth: focused ? 2 : 1) }
    }
}

extension View {
    /// What an empty field says. macOS draws its own version too faint, whatever colour it is given.
    func placeholder(_ text: String, when empty: Bool, tone: AnyShapeStyle = AnyShapeStyle(Palette.soft)) -> some View {
        overlay(alignment: .leading) { if empty { Text(verbatim: text).foregroundStyle(tone).lineLimit(1).allowsHitTesting(false).accessibilityHidden(true) } }
    }
}

/// What an empty page says.
struct EmptyPage: View {
    let title: String, text: String
    var body: some View {
        VStack(spacing: 8) { Text(title).font(Heading.card); Text(text).foregroundStyle(Palette.soft).multilineTextAlignment(.center).frame(maxWidth: 340) }
            .frame(maxWidth: .infinity, minHeight: 380).accessibilityElement(children: .combine)
    }
}

private struct FirstColumn: LayoutValueKey { static let defaultValue = false }
extension View { func firstColumn(_ on: Bool = true) -> some View { layoutValue(key: FirstColumn.self, value: on) } }

/// Keep-style columns: each card goes under the shortest one, and Today stays in the first.
/// With `keepsFirst`, nothing else goes in the first column while there are several.
struct MasonryLayout: Layout {
    var minWidth: CGFloat = 250, maxWidth: CGFloat = 400, maxColumns = 3, spacing: CGFloat = 16, keepsFirst = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { place(proposal.width ?? 800, subviews).size }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (frames, _) = place(bounds.width, subviews)
        for (view, f) in zip(subviews, frames) { view.place(at: CGPoint(x: bounds.minX + f.minX, y: bounds.minY + f.minY), proposal: ProposedViewSize(width: f.width, height: f.height)) }
    }

    private func place(_ width: CGFloat, _ views: Subviews) -> (frames: [CGRect], size: CGSize) {
        let columns = min(maxColumns, max(1, Int((width + spacing) / (minWidth + spacing)))), w = min(maxWidth, (width - spacing * CGFloat(columns - 1)) / CGFloat(columns))
        var heights = [CGFloat](repeating: 0, count: columns)
        let frames = views.map { view in
            let c = view[FirstColumn.self] ? 0 : ((keepsFirst && columns > 1 ? 1 : 0)..<columns).min { heights[$0] < heights[$1] }!, h = view.sizeThatFits(ProposedViewSize(width: w, height: nil)).height
            defer { heights[c] += h + spacing }
            return CGRect(x: CGFloat(c) * (w + spacing), y: heights[c], width: w, height: h)
        }
        return (frames, CGSize(width: width, height: max(0, (heights.max() ?? 0) - spacing)))
    }
}

/// Wraps chips onto new lines.
struct FlowLayout: Layout {
    var spacing: CGFloat = 5, lineSpacing: CGFloat = 2

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { place(proposal.width ?? .infinity, subviews).size }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, p) in zip(subviews, place(bounds.width, subviews).points) { view.place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .unspecified) }
    }

    private func place(_ width: CGFloat, _ views: Subviews) -> (points: [CGPoint], size: CGSize) {
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        let points = views.map { view in
            let s = view.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width { x = 0; y += line + lineSpacing; line = 0 }
            defer { x += s.width + spacing; line = max(line, s.height); widest = max(widest, x - spacing) }
            return CGPoint(x: x, y: y)
        }
        return (points, CGSize(width: widest, height: y + line))
    }
}
