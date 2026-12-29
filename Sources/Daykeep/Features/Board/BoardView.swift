import DaykeepDomain
import DaykeepServices
import SwiftUI

struct BoardView: View {
    let open: (UUID) -> Void
    @Environment(DaykeepStore.self) private var store
    @Environment(Navigator.self) private var nav

    private enum Item: Identifiable {
        case card(CardWithTasks), empty, leftOver, standup
        var id: String { switch self { case .card(let c): c.id.uuidString; case .empty: "empty"; case .leftOver: "left"; case .standup: "standup" } }
    }

    /// Today, pinned, left over, standup, upcoming days, notes, past days.
    private var items: [Item] {
        let s = BoardSections(store.board.filter { c in !(c.id == nav.editing && c.card.hasNoText && c.tasks.isEmpty) && !comesBack(c) }, today: store.today, waiting: store.waiting) // a new card shows once it says something
        return (s.today.isEmpty ? store.isReady ? [.empty] : [] : s.today.map(Item.card)) + s.pinned.map(Item.card) + (store.backlog.isEmpty && Ticking.shared.late.isEmpty ? [] : [.leftOver]) + (store.settings.showsStandup ? [.standup] : [])
            + s.upcoming.map(Item.card) + s.others.filter { $0.card.day == nil }.map(Item.card) + s.others.filter { $0.card.day != nil }.sorted { $0.card.day! > $1.card.day! }.map(Item.card)
    }

    /// A past day whose last task was just ticked under Left over. It shows once the task has left there.
    private func comesBack(_ c: CardWithTasks) -> Bool { !c.tasks.isEmpty && c.tasks.allSatisfy { Ticking.shared.late.contains($0.id) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                BoardBar(open: open)
                let items = items
                MasonryLayout {
                    ForEach(items) { item in
                        switch item {
                        case .card(let c): card(c).firstColumn(c.card.day == store.today && !c.card.pinned)
                        case .empty: EmptyToday().firstColumn()
                        case .leftOver: LeftOverCard(groups: store.backlog, stale: store.suggestion == nil ? store.stale.count : 0, open: open) { nav.sheet = .leftOver }
                        case .standup: StandupCard()
                        }
                    }
                }.motion(items.map(\.id))
            }.page(top: 24)
        }
    }

    private func card(_ item: CardWithTasks) -> some View {
        CardView(item: item) { open(item.id) }.draggable(item.id.uuidString)
            .dropDestination(for: String.self) { ids, _ in
                guard let id = ids.first.flatMap(UUID.init(uuidString:)), id != item.id else { return false }
                if store.board.contains(where: { $0.id == id }) { store.reorderCard(id, before: item.id) } // a card
                else if let day = item.card.day { store.move([id], to: day) } else { store.moveToCard(id, item.id) } // a task
                return true
            }.transition(.card)
    }
}

extension View {
    /// The space around a page.
    func page(top: CGFloat = 32) -> some View { padding(EdgeInsets(top: top, leading: 28, bottom: 48, trailing: 40)).frame(maxWidth: .infinity, alignment: .topLeading) }
}

private struct EmptyToday: View {
    @Environment(DaykeepStore.self) private var store
    var body: some View {
        KeepCard(fill: .sand) { VStack(alignment: .leading, spacing: 0) { CardHead(title: "Today") { Text(DayFormat.full(store.today, today: store.today)) }; Text("Nothing yet. Type your first task above and press Return.").foregroundStyle(Palette.soft).padding(.vertical, 4) } }
    }
}

/// The add field and the buttons beside it. In a narrow window, the less used ones go behind More.
struct BoardBar: View {
    let open: (UUID) -> Void
    @Environment(DaykeepStore.self) private var store
    @Environment(Navigator.self) private var nav

    var body: some View {
        @Bindable var nav = nav
        HStack(alignment: .top, spacing: 24) {
            AddField(prompt: "Add a task…", focusTrigger: nav.composerFocus, teaches: true) { store.add($0) }.layoutPriority(1)
            Spacer(minLength: 0)
            Group {
                if nav.compact {
                    HStack(spacing: 4) {
                        IconButton(title: "Search", icon: "magnifyingglass") { nav.find() }
                        IconButton(title: "New card", icon: "plus") { open(store.newNote()) }
                        MoreMenu(size: 36) {
                            Button("Focus") { nav.showsFocus = true }
                            if store.running != nil { Button("Stop timer") { store.stopTimer() } }
                            if store.ai?.isOn == true { Button("Ask AI…") { nav.sheet = .ask("") }; Button("Brain dump…") { nav.sheet = .brainDump } }
                            Button(store.settings.showsStandup ? "Hide Standup" : "Show Standup") { store.updateSettings { $0.showsStandup.toggle() } }
                        }
                    }
                } else {
                    HStack(spacing: 20) {
                        if let r = store.running { Button { store.stopTimer() } label: { HStack(spacing: 6) { Image(systemName: "stop.fill").font(.system(size: 11)); RunningTime(since: r.start) }.foregroundStyle(Palette.onSelected).padding(.horizontal, 12).frame(height: 32).background(Palette.selected, in: .capsule) }.buttonStyle(.plain).help("Stop the timer").accessibilityLabel("Stop the timer") }
                        IconButton(title: "Search\(keys(.find))", icon: "magnifyingglass") { nav.find() }
                        word("Focus", on: nav.showsFocus) { nav.showsFocus.toggle() }.help("Your top three right now\(keys(.focus))")
                        if store.ai?.isOn == true { word("Ask AI") { nav.sheet = .ask("") }.help("Say what should change\(keys(.ask))"); word("Brain dump") { nav.sheet = .brainDump }.help("Turn messy notes into tasks\(keys(.brainDump))") }
                        word("Standup") { store.updateSettings { $0.showsStandup.toggle() } }.help(store.settings.showsStandup ? "Hide the Standup card" : "Show the Standup card")
                        word("New card") { open(store.newNote()) }.help("A card for notes or a list\(keys(.newCard))")
                    }.fixedSize()
                }
            }.frame(height: 48).popover(isPresented: $nav.showsFocus, arrowEdge: .bottom) { FocusPanel { nav.showsFocus = false; open($0) } }
        }
    }

    private func keys(_ a: AppAction) -> String { a.hotkey(store.settings).map { " (\($0.name))" } ?? "" }

    private func word(_ title: String, on: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(RoomStyle(height: 44)).fontWeight(on ? .semibold : .regular).underline(on)
    }
}
