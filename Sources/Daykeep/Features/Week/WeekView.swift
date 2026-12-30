import DaykeepDomain
import DaykeepServices
import SwiftUI

struct WeekView: View {
    let open: (UUID) -> Void
    @Environment(DaykeepStore.self) private var store
    @Environment(Navigator.self) private var nav
    /// Weeks from the current one, so the page follows the date by itself.
    private var offset: Int { nav.weekOffset }
    /// The week on show. The dates change together with the tasks, never before them.
    struct Shown {
        let start: LocalDate, cards: [CardWithTasks], summary: WeekSummary?
        @MainActor static func start(_ store: DaykeepStore, _ offset: Int) -> LocalDate { store.today.startOfWeek(firstDay: store.settings.weekStart).adding(days: offset * 7) }
        @MainActor static func load(_ store: DaykeepStore, offset: Int) async -> Shown { let s = start(store, offset), w = await store.week(from: s); return Shown(start: s, cards: w.cards, summary: w.summary) }
    }
    @State private var shown: Shown?
    private struct Key: Equatable { let start: LocalDate, revision: Int }

    init(open: @escaping (UUID) -> Void) { self.open = open; _shown = State(initialValue: PageData.shared.first(.week)) }

    private var start: LocalDate { shown?.start ?? Shown.start(store, offset) }
    private var cards: [CardWithTasks] { shown?.cards ?? [] }
    private var summary: WeekSummary? { shown?.summary }

    var body: some View {
        let days = (0..<7).map { start.adding(days: $0) }
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    header
                    if let summary, summary.done > 0 { WeekLines(summary: summary) }
                }
                EqualGrid(columns: nav.compact ? 2 : 4) {
                    ForEach(days, id: \.self) { day in DayCard(day: day, cards: cards.filter { $0.card.day == day }, open: open) }
                    WeekLeftOver(open: open)
                }.motion(cards)
            }.padding(EdgeInsets(top: 28, leading: 28, bottom: 40, trailing: 32)).modifier(SettledWidth())
        }
        .task(id: Key(start: Shown.start(store, offset), revision: store.revision)) { let new = await Shown.load(store, offset: offset); if !Task.isCancelled { shown = new } }
        .onChange(of: store.today) { nav.weekOffset = 0 }
    }

    private func keys(_ a: AppAction) -> String { a.hotkey(store.settings).map { " (\($0.name))" } ?? "" }

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 18) {
                Text(DayFormat.week(start, today: store.today)).font(Heading.page).lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
                if let summary { let all = summary.done + summary.open; Text(all == 0 ? "Nothing planned" : "\(summary.done) of \(all) done").foregroundStyle(Palette.soft).lineLimit(1) }
            }
            Spacer()
            if offset != 0 { Button { nav.weekOffset = 0 } label: { Text("This week").fontWeight(.semibold).foregroundStyle(Palette.onSelected).lineLimit(1).fixedSize().padding(.horizontal, 16).frame(height: 44).background(Palette.selected, in: .capsule) }.buttonStyle(.plain) }
            RoundButton(title: "Previous week\(keys(.previousWeek))", icon: "chevron.left") { nav.weekOffset -= 1 }.keyboardShortcut(AppAction.previousWeek.shortcut(store.settings))
            RoundButton(title: "Next week\(keys(.nextWeek))", icon: "chevron.right") { nav.weekOffset += 1 }.keyboardShortcut(AppAction.nextWeek.shortcut(store.settings))
        }.frame(minHeight: 44)
    }
}

/// How the week is going: finished by priority, then highlights.
struct WeekLines: View {
    let summary: WeekSummary
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            FlowLayout(spacing: 24, lineSpacing: 4) { Text("Finished by priority"); PriorityCounts(counts: summary.byPriority) }.foregroundStyle(Palette.soft)
            if !summary.highlights.isEmpty { Text("\(Text("Highlights").fontWeight(.semibold))   \(Text(summary.highlights.joined(separator: ", ")).foregroundStyle(Palette.soft))").lineLimit(2) }
        }
    }
}

struct PriorityCounts: View {
    let counts: [Priority: Int]
    var body: some View {
        HStack(spacing: 24) { ForEach(Priority.allCases.reversed(), id: \.self) { p in HStack(spacing: 7) { PriorityDot(priority: p).accessibilityHidden(true); Text("\(counts[p] ?? 0) \(p.name)") } } }
    }
}

/// Equal columns. Every card in a row is as tall as the tallest.
struct EqualGrid: Layout {
    let columns: Int
    var spacing: CGFloat = 12, minHeight: CGFloat = 270

    private func measure(_ width: CGFloat, _ views: Subviews) -> (w: CGFloat, rows: [CGFloat]) {
        let w = max(0, (width - spacing * CGFloat(columns - 1)) / CGFloat(columns))
        return (w, stride(from: 0, to: views.count, by: columns).map { r in views[r..<min(r + columns, views.count)].map { $0.sizeThatFits(ProposedViewSize(width: w, height: nil)).height }.reduce(minHeight, max) })
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 1000, rows = measure(width, subviews).rows
        return CGSize(width: width, height: rows.reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (w, rows) = measure(bounds.width, subviews)
        var y = bounds.minY
        for (r, h) in rows.enumerated() {
            for c in 0..<columns where r * columns + c < subviews.count { subviews[r * columns + c].place(at: CGPoint(x: bounds.minX + CGFloat(c) * (w + spacing), y: y), proposal: ProposedViewSize(width: w, height: h)) }
            y += h + spacing
        }
    }
}

private struct WeekCard<Content: View>: View {
    let fill: CardColor
    var targeted = false
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }.padding(EdgeInsets(top: 16, leading: 18, bottom: 8, trailing: 18)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .cardSurface(fill, radius: 14, plainLine: true).overlay { if targeted { RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.accent, lineWidth: 2) } }.contentShape(.rect)
    }
}

struct DayCard: View {
    let day: LocalDate, cards: [CardWithTasks]
    let open: (UUID) -> Void
    @Environment(DaykeepStore.self) private var store
    @State private var targeted = false
    @State private var showsDone = false

    private var isToday: Bool { day == store.today }
    private var isPast: Bool { day < store.today }

    var body: some View {
        // What is unfinished on a past day is under Left over instead.
        let shown = cards.map { c in (card: c.card, tasks: c.tasks.filter { t in (t.parentID == nil || !c.tasks.contains { $0.id == t.parentID }) && (!isPast || t.done && !Ticking.shared.late.contains(t.id) || t.isMissable(store.waiting)) }) }
        let left = shown.flatMap { c in c.tasks.filter(Ticking.shared.isOpen).map { ($0, c.card) } }, done = shown.flatMap { c in c.tasks.filter { !Ticking.shared.isOpen($0) }.map { ($0, c.card) } }
        WeekCard(fill: isToday ? .sand : .white, targeted: targeted) {
            HStack(alignment: .firstTextBaseline) { Text(isToday ? "Today" : day.weekday.short).font(Heading.day); Spacer(); Text("\(day.day)").font(.system(size: 16, weight: .medium)) }
                .foregroundStyle(isPast ? AnyShapeStyle(Palette.soft) : AnyShapeStyle(TitleTone())).padding(.bottom, 6).accessibilityElement(children: .ignore).accessibilityLabel(DayFormat.full(day, today: store.today)).accessibilityAddTraits(.isHeader)
            ForEach(left + (!isToday || unfolded(done.map(\.0)) ? done : []), id: \.0.id) { line($0.0, $0.1) }
            ForEach(day > store.today ? store.rules.filter { RuleEngine.isDue($0, on: day) } : []) { r in
                VStack(alignment: .leading, spacing: 1) {
                    Text(r.text).font(.system(size: 16))
                    FlowLayout(spacing: 12) { if let t = r.time { Detail(text: t.clock, icon: "bell") }; Detail(text: RuleEngine.title(r.frequency), icon: "repeat") }.note()
                }.padding(.vertical, 8).help("Added by itself on the day")
            }
            Spacer(minLength: 0)
            if !isPast { HStack(spacing: 18) { if isToday, !done.isEmpty { DoneToggle(count: done.count, shown: Binding { unfolded(done.map(\.0)) } set: { showsDone = $0; store.forgetMoved() }) }; QuickAddRow(title: "Add a task to \(day.weekday.long)") { store.add($0, on: day) } } }
        }
        .dropDestination(for: String.self) { ids, _ in
            let ids = ids.compactMap(UUID.init(uuidString:))
            guard !isPast, !ids.isEmpty else { return false }
            store.move(ids, to: day)
            return true
        } isTargeted: { targeted = $0 && !isPast }
        .accessibilityElement(children: .contain)
    }

    /// A finished task moved here opens the list. Folded, it would seem to have vanished.
    private func unfolded(_ done: [TaskItem]) -> Bool { showsDone || done.contains { store.justMoved.contains($0.id) } }

    private func line(_ t: TaskItem, _ card: Card) -> some View {
        // A label with its own card is named here, because one day card holds them all.
        TaskLine(task: t, day: day, steps: steps(t), style: .week) { open(card.id) }.transition(.row)
    }

    private func steps(_ t: TaskItem) -> (Int, Int) { let s = cards.flatMap(\.tasks).filter { $0.parentID == t.id }; return (s.filter(\.done).count, s.count) }
}

struct WeekLeftOver: View {
    let open: (UUID) -> Void
    @Environment(DaykeepStore.self) private var store
    @State private var showsAll = false
    private static let limit = 8

    var body: some View {
        let tasks = (store.backlog.flatMap(\.tasks).filter { Ticking.shared.held[$0.id] == nil } + Ticking.shared.lateTasks).sorted { ($0.originDay, $0.order) < ($1.originDay, $1.order) }
        WeekCard(fill: store.settings.leftOverColor) {
            Text("Left over").font(Heading.day).foregroundStyle(TitleTone()).padding(.bottom, 6).accessibilityAddTraits(.isHeader)
            if tasks.isEmpty { Text("Nothing left over.").note() }
            ForEach(showsAll ? tasks : Array(tasks.prefix(Self.limit))) { t in
                TaskLine(task: t, day: nil, style: .week) { open(t.cardID) }
                WordButton("Do today") { store.move([t.id], to: store.today) }.padding(.leading, 30).padding(.top, -8).accessibilityLabel("Do \(t.text) today")
            }
            if tasks.count > Self.limit { WordButton(showsAll ? "Show fewer" : "\(tasks.count - Self.limit) more") { showsAll.toggle() } }
            Spacer(minLength: 0)
        }.accessibilityElement(children: .contain)
    }
}
