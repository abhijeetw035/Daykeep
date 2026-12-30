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

    private func isDay(_ i: Item) -> Bool { switch i { case .card(let c): c.card.kind == .day && !(c.card.pinned && c.card.day != store.today); case .empty: true; default: false } }

    /// Days go in the first column, in order. Everything else fills the others.
    private func items(_ s: BoardSections) -> [Item] {
        (s.today.isEmpty ? store.isReady ? [.empty] : [] : s.today.map(Item.card)) + s.pinned.map(Item.card) + (store.backlog.isEmpty && Ticking.shared.late.isEmpty ? [] : [.leftOver]) + (store.settings.showsStandup ? [.standup] : [])
            + s.upcoming.map(Item.card) + s.others.map(Item.card)
    }

    var body: some View {
        let s = BoardSections(store.board.filter { c in !(c.id == nav.editing && c.card.hasNoText && c.tasks.isEmpty) }, today: store.today, waiting: store.waiting), items = items(s) // a new card shows once it says something
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                TopBar(open: open).enters()
                MasonryLayout(keepsFirst: true) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                        Group { switch item {
                        case .card(let c): card(c)
                        case .empty: EmptyToday()
                        case .leftOver: LeftOverCard(groups: store.backlog, stale: store.suggestion == nil ? store.stale.count : 0, open: open) { nav.sheet = .leftOver }.geometryGroup().transition(.card)
                        case .standup: StandupCard().geometryGroup().transition(.card)
                        } }.enters(i).firstColumn(isDay(item))
                    }
                }
                EarlierLine(cards: s.earlier, open: open).enters(4)
            }.page(top: 24)
                .animation(.glide(store.addedLast ? 0.3 : 0.26), value: [store.revision, store.lateTick]) // every change to the tasks, as one movement
                .motion(items.map(\.id)).motion(store.standupNow == nil)
        }
    }

    private func card(_ item: CardWithTasks) -> some View {
        CardView(item: item) { open(item.id) }.draggable(item.id.uuidString)
            .dropDestination(for: String.self) { ids, _ in
                guard let id = ids.first.flatMap(UUID.init(uuidString:)), id != item.id else { return false }
                if store.board.contains(where: { $0.id == id }) { store.reorderCard(id, before: item.id) } // a card
                else if let day = item.card.day { store.move([id], to: day) } else { store.moveToCard(id, item.id) } // a task
                return true
            }.geometryGroup().transition(.card) // what is on a card travels with it
    }
}

extension View {
    /// The space around a page.
    func page(top: CGFloat = 32) -> some View { padding(EdgeInsets(top: top, leading: 28, bottom: 48, trailing: 40)).frame(maxWidth: .infinity, alignment: .topLeading).modifier(SettledWidth()) }
}

/// What was finished on past days, as one line at the bottom. It opens to show them by day, newest first.
struct EarlierLine: View {
    let cards: [CardWithTasks]
    let open: (UUID) -> Void
    @Environment(DaykeepStore.self) private var store
    @Environment(Navigator.self) private var nav
    private struct Day: Identifiable { let id: LocalDate, cards: [CardWithTasks], done: [TaskItem] }

    var body: some View {
        // One that was just ticked under Left over is still shown there.
        let days = Dictionary(grouping: cards) { $0.card.day! }.map { day, cards in Day(id: day, cards: cards, done: cards.flatMap { c in c.done.filter { t in !c.tasks.contains { $0.id == t.parentID } } }.filter { Ticking.shared.held[$0.id] == nil }) }
            .filter { d in !d.done.isEmpty || d.cards.contains { !$0.card.body.isEmpty } }.sorted { $0.id > $1.id }
        let count = days.reduce(0) { $0 + $1.done.count }
        if !days.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Palette.line.frame(height: 1)
                Button { withAnimation(.glide(0.26)) { nav.showsEarlier.toggle() } } label: {
                    HStack(spacing: 9) { Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).rotationEffect(.degrees(nav.showsEarlier ? 90 : 0)); Text(count == 0 ? "Earlier" : "Earlier: \(count) done") }.foregroundStyle(Palette.soft)
                }.buttonStyle(RoomStyle(height: 44)).accessibilityLabel(nav.showsEarlier ? "Hide earlier days" : "Show earlier days, \(count) done")
                if nav.showsEarlier {
                    MasonryLayout(spacing: 24) { ForEach(days) { day($0) } }.padding(.leading, 20).padding(.top, 2).padding(.bottom, 8).transition(.opacity)
                }
            }.padding(.top, 4)
        }
    }

    private func day(_ d: Day) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { if let c = d.cards.first { open(c.id) } } label: { Text(DayFormat.relative(d.id, today: store.today)).fontWeight(.semibold) }.buttonStyle(RoomStyle(height: 30)).help("Open the card")
            ForEach(d.cards) { c in if !c.card.body.isEmpty { Text(c.card.body).lineLimit(4).foregroundStyle(Palette.soft).padding(.bottom, 6) } }
            ForEach(d.done) { t in TaskLine(task: t, day: d.id, style: .earlier) { open(t.cardID) } }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct EmptyToday: View {
    @Environment(DaykeepStore.self) private var store
    var body: some View {
        KeepCard(fill: .sand) { VStack(alignment: .leading, spacing: 0) { CardHead(title: "Today") { Text(DayFormat.full(store.today, today: store.today)) }; Text("Nothing yet. Type your first task above and press Return.").foregroundStyle(Palette.soft).padding(.vertical, 4) } }
    }
}
