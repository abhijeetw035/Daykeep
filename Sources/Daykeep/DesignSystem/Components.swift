import DaykeepDomain
import SwiftUI

/// Small rounded tag.
struct Chip: View {
    let text: String
    var icon: String?
    var fill: Color = .primary.opacity(0.08)
    var tint: Color = .primary

    var body: some View {
        HStack(spacing: 3) {
            if let icon { Image(systemName: icon).imageScale(.small) }
            Text(text).lineLimit(1)
        }
        .font(.caption).foregroundStyle(tint).padding(.horizontal, 7).padding(.vertical, 2).background(fill, in: .capsule)
        .overlay { Capsule().strokeBorder(.primary.opacity(0.14)) } // keeps a label visible on a card of its own colour
    }
}

struct IconButton: View {
    let title: String, icon: String
    var active = false
    let action: () -> Void

    var body: some View {
        Button(title, systemImage: icon, action: action).labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(active ? Color.primary : Palette.soft).help(title)
    }
}

struct Checkbox: View {
    let task: TaskItem
    let action: () -> Void

    var body: some View {
        Button(action: action) { Image(systemName: task.done ? "checkmark.square.fill" : "square").font(.system(size: 15)).contentTransition(.symbolEffect(.replace)) }
            .buttonStyle(.plain).foregroundStyle(Palette.soft)
            .accessibilityLabel(task.done ? "Mark not done: \(task.text)" : "Mark done: \(task.text)")
    }
}

/// Task text with `#1771` turned into a link when an issue address is set.
struct TaskText: View {
    let text: String, issueBase: String
    var body: some View { Text(Self.linked(text, base: issueBase)) }

    static func linked(_ text: String, base: String) -> AttributedString {
        var out = AttributedString(text)
        guard base.hasPrefix("https://") else { return out }
        for m in text.matches(of: /#(\d+)/) {
            if let r = Range(m.range, in: out), let url = URL(string: base + m.1) { out[r].link = url; out[r].underlineStyle = .single }
        }
        return out
    }
}

/// Keep-style columns: each card goes under the shortest one.
struct MasonryLayout: Layout {
    var minWidth: CGFloat = 250, spacing: CGFloat = 14

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { place(proposal.width ?? 800, subviews).size }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (frames, _) = place(bounds.width, subviews)
        for (view, f) in zip(subviews, frames) { view.place(at: CGPoint(x: bounds.minX + f.minX, y: bounds.minY + f.minY), proposal: ProposedViewSize(width: f.width, height: f.height)) }
    }

    private func place(_ width: CGFloat, _ views: Subviews) -> (frames: [CGRect], size: CGSize) {
        let columns = max(1, Int((width + spacing) / (minWidth + spacing))), w = (width - spacing * CGFloat(columns - 1)) / CGFloat(columns)
        var heights = [CGFloat](repeating: 0, count: columns)
        let frames = views.map { view in
            let c = heights.indices.min { heights[$0] < heights[$1] }!, h = view.sizeThatFits(ProposedViewSize(width: w, height: nil)).height
            defer { heights[c] += h + spacing }
            return CGRect(x: CGFloat(c) * (w + spacing), y: heights[c], width: w, height: h)
        }
        return (frames, CGSize(width: width, height: max(0, (heights.max() ?? 0) - spacing)))
    }
}

/// Wraps chips onto new lines.
struct FlowLayout: Layout {
    var spacing: CGFloat = 5

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { place(proposal.width ?? .infinity, subviews).size }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, p) in zip(subviews, place(bounds.width, subviews).points) { view.place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .unspecified) }
    }

    private func place(_ width: CGFloat, _ views: Subviews) -> (points: [CGPoint], size: CGSize) {
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        let points = views.map { view in
            let s = view.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width { x = 0; y += line + spacing; line = 0 }
            defer { x += s.width + spacing; line = max(line, s.height); widest = max(widest, x - spacing) }
            return CGPoint(x: x, y: y)
        }
        return (points, CGSize(width: widest, height: y + line))
    }
}
