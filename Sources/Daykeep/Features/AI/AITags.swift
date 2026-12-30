import DaykeepServices
import SwiftUI

extension AITag {
    var icon: String {
        switch self {
        case .today: "square.grid.2x2"; case .day: "calendar"; case .leftOver: "clock.arrow.circlepath"; case .card: "note.text"
        case .standup: "bell"; case .repeats, .rule: "repeat"; case .everything: "tray.full"; case .task: "checkmark.square"
        }
    }
}

/// What AI can see. Click it to read exactly what is sent.
struct TagChip: View {
    let tag: AITag
    /// Takes it away. Without this it is only a sign above a message.
    var remove: (() -> Void)?
    @Environment(DaykeepStore.self) private var store
    @State private var open = false
    @State private var hovering = false

    var body: some View {
        let name = store.name(tag)
        HStack(spacing: 0) {
            Button { open = true } label: {
                HStack(spacing: 6) { Image(systemName: tag.icon).font(.system(size: 12)).frame(width: 14); Text(name.count > 24 ? name.prefix(23) + "…" : name).lineLimit(1) }
                    .padding(.leading, 10).padding(.trailing, remove == nil ? 10 : 6).frame(height: 28).contentShape(.rect)
            }.buttonStyle(.plain).help("What AI sees").accessibilityLabel("AI sees \(name)").accessibilityHint("Shows what is sent")
            if let remove {
                Button(action: remove) { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).frame(width: 24, height: 28).contentShape(.rect) }.buttonStyle(.plain).help("AI doesn’t need this").accessibilityLabel("Hide \(name) from AI")
            }
        }
        .font(.system(size: 13)).foregroundStyle(Palette.ink).background { RoundedRectangle(cornerRadius: 8).fill(Palette.control).overlay { RoundedRectangle(cornerRadius: 8).fill(Palette.hover).opacity(hovering ? 1 : 0) } }
        .fixedSize()
        .onHover { h in withAnimation(.easeOut(duration: 0.16)) { hovering = h } }
        .popover(isPresented: $open, arrowEdge: .top) { TagDetails(tag: tag) }
        .accessibilityElement(children: .contain)
    }
}

/// "What AI sees": the lines of this tag, and in small text what goes with every message.
struct TagDetails: View {
    let tag: AITag
    @Environment(DaykeepStore.self) private var store

    var body: some View {
        let lines = store.lines(tag), most = 8
        VStack(alignment: .leading, spacing: 6) {
            Text("AI sees: \(store.name(tag))").font(.system(size: 14, weight: .semibold)).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            if lines.isEmpty { Text(tag == .today ? "Nothing open today." : "Nothing in it.").foregroundStyle(Palette.soft) }
            ForEach(Array(lines.prefix(most).enumerated()), id: \.offset) { Text($0.element).lineLimit(2).fixedSize(horizontal: false, vertical: true) }
            if lines.count > most { Text("and \(lines.count - most) more").foregroundStyle(Palette.soft) }
            Text(note).font(.system(size: 12)).foregroundStyle(Palette.soft).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
        }.frame(maxWidth: .infinity, alignment: .leading).popoverSurface(width: 270)
    }

    private var note: String { "Also sent: label names, date and time, a two-week calendar and this chat." }
}

/// The plus in the text field: which cards AI may see.
struct TagMenu: View {
    let chat: AIChat
    @Environment(DaykeepStore.self) private var store

    var body: some View {
        Menu("Let AI see more", systemImage: "plus") {
            ForEach(store.tagChoices, id: \.self) { tag in
                if tag == .everything { Divider() }
                Toggle(isOn: Binding { chat.tags.contains(tag) } set: { $0 ? chat.add(tag) : chat.remove(tag) }) { Label(store.name(tag), systemImage: tag.icon) }
            }
        }.menuStyle(.button).buttonStyle(SpotStyle(size: 28)).menuIndicator(.hidden).labelStyle(.iconOnly).fixedSize().help("Choose what AI can see")
    }
}
