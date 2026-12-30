import DaykeepDomain
import DaykeepServices
import SwiftUI

/// The add field, three icons in one group, New card and AI. The timer joins them on the left while it runs.
struct TopBar: View {
    let open: (UUID) -> Void
    @Environment(DaykeepStore.self) private var store
    @Environment(Navigator.self) private var nav

    var body: some View {
        @Bindable var nav = nav
        let asking = if case .ask? = nav.sheet { true } else { false }
        HStack(alignment: .top, spacing: 24) {
            AddField(prompt: "Add a task for today…", focusTrigger: nav.composerFocus, teaches: true) { store.add($0) }.layoutPriority(1)
            Spacer(minLength: 0)
            // Held at the right edge, so the timer makes room for itself on the left and no button moves.
            HStack(spacing: 10) {
                if let r = store.running { timer(r).transition(.offset(x: 16).combined(with: .opacity)) }
                HStack(spacing: 0) {
                    icon("Search", "magnifyingglass", .find) { nav.find() }
                    icon("Focus: your top three", "target", .focus, lit: nav.showsFocus) { nav.showsFocus.toggle() }
                        .popover(isPresented: $nav.showsFocus, arrowEdge: .bottom) { FocusPanel { nav.showsFocus = false; open($0) } }
                    more
                }.padding(4).background(Palette.control, in: .rect(cornerRadius: 12))
                Button { open(store.newNote()) } label: {
                    if nav.compact { Label("New card", systemImage: "plus").labelStyle(.iconOnly) } else { BarLabel(text: "New card", icon: "plus") }
                }.buttonStyle(BarStyle(square: nav.compact)).help("New card, for notes or a list\(keys(.newCard))")
                if store.ai?.isOn == true {
                    Button { nav.sheet = asking ? nil : .ask("") } label: { BarLabel(text: "AI", icon: "sparkles") }.buttonStyle(BarStyle(on: asking)).help("Ask AI\(keys(.ask))").accessibilityLabel("Ask AI").accessibilityAddTraits(asking ? .isSelected : [])
                }
            }.fixedSize().frame(height: 48)
        }.animation(.glide(0.38), value: store.running != nil)
    }

    private func timer(_ r: TimeEntry) -> some View {
        Button { store.stopTimer() } label: { HStack(spacing: 7) { Image(systemName: "stop.fill").font(.system(size: 11)); RunningTime(since: r.start) }.fontWeight(.medium).foregroundStyle(Palette.onSelected).padding(.horizontal, 14) }
            .buttonStyle(BarStyle(timer: true)).help("Stop the timer\(keys(.timer))").accessibilityLabel("Stop the timer")
    }

    private var more: some View {
        Menu("More", systemImage: "ellipsis") {
            Button(store.settings.showsStandup ? "Hide Standup" : "Show Standup") { store.updateSettings { $0.showsStandup.toggle() } }
            Button("Copy standup") { AppAction.copyStandup.run(store, nav) }
            if store.ai?.isOn == true { Divider(); Button("Brain dump…") { nav.sheet = .brainDump } } // until the AI panel has it
        }.menuStyle(.button).menuIndicator(.hidden).labelStyle(.iconOnly).buttonStyle(GroupIconStyle()).help("More")
    }

    private func icon(_ title: String, _ image: String, _ action: AppAction, lit: Bool = false, _ run: @escaping () -> Void) -> some View {
        Button(title, systemImage: image, action: run).labelStyle(.iconOnly).buttonStyle(GroupIconStyle(lit: lit)).help(title + keys(action))
    }

    private func keys(_ a: AppAction) -> String { a.hotkey(store.settings).map { " (\($0.name))" } ?? "" }
}

private struct BarLabel: View {
    let text: String, icon: String
    var body: some View { HStack(spacing: 7) { Image(systemName: icon).font(.system(size: 14)); Text(text).fontWeight(.medium) }.padding(.leading, 13).padding(.trailing, 16) }
}

/// The buttons beside the icon group: as high as it is, and shrinking a little while pressed.
private struct BarStyle: ButtonStyle {
    var on = false, square = false, timer = false
    func makeBody(configuration: Configuration) -> some View { Face(c: configuration, on: on, square: square, timer: timer) }

    private struct Face: View {
        let c: Configuration, on: Bool, square: Bool, timer: Bool
        @State private var hovering = false
        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 12)
            c.label.lineLimit(1).foregroundStyle(on ? Palette.tick : Palette.ink).frame(minWidth: square ? 44 : nil, minHeight: 44, maxHeight: 44)
                .background { shape.fill(timer ? Palette.selected : on ? Palette.ticked : Palette.control).overlay { shape.fill(Palette.hover).opacity(hovering && !on ? 1 : 0) } }
                .contentShape(shape).modifier(Press(down: c.isPressed)).onHover { h in withAnimation(.easeOut(duration: 0.16)) { hovering = h } }
        }
    }
}

/// One icon in the group. The one whose window is open is raised.
private struct GroupIconStyle: ButtonStyle {
    var lit = false
    func makeBody(configuration: Configuration) -> some View { Face(c: configuration, lit: lit) }

    private struct Face: View {
        let c: Configuration, lit: Bool
        @State private var hovering = false
        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 9)
            c.label.font(.system(size: 15)).foregroundStyle(Palette.ink).frame(width: 40, height: 36)
                .background { if lit { shape.fill(Palette.raised).shadow(color: .black.opacity(0.14), radius: 2, y: 1) } else { shape.fill(Palette.hover).opacity(hovering ? 1 : 0) } }
                .contentShape(.rect).modifier(Press(down: c.isPressed)).onHover { h in withAnimation(.easeOut(duration: 0.16)) { hovering = h } }
        }
    }
}

/// Shrinks at once when pressed, and eases back.
struct Press: ViewModifier {
    let down: Bool
    func body(content: Content) -> some View { content.scaleEffect(down && !Ticking.reduced ? 0.96 : 1).animation(.easeOut(duration: down ? 0.06 : 0.16), value: down) }
}
