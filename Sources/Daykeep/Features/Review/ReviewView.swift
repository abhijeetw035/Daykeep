import DaykeepDomain
import DaykeepServices
import SwiftUI

struct ReviewView: View {
    let open: (UUID) -> Void
    @Environment(DaykeepStore.self) private var store
    @State private var start: LocalDate?
    /// Loaded together, so the page fills once.
    struct Shown {
        var start: LocalDate?
        var review: WeekReview
        var older: [(week: WeekReview, cards: [CardWithTasks])] = []
        var insights: Insights?
        /// - Parameter start: the week you chose. Without one, the last full week.
        @MainActor static func load(_ store: DaykeepStore, start chosen: LocalDate?) async -> Shown {
            let thisWeek = store.today.startOfWeek(firstDay: store.settings.weekStart), saved = await store.reviewedWeeks()
            var start = chosen, r = await store.review(of: chosen ?? thisWeek.adding(days: -7))
            // Nothing last week, for example on the first day: this week is more useful.
            if chosen == nil, r.isEmpty { let now = await store.review(of: thisWeek); if saved.isEmpty || !now.isEmpty { start = thisWeek; r = now } }
            var out = Shown(start: start, review: r, insights: nil)
            for w in saved.prefix(26) { out.older.append((await store.review(of: w.start), w.cards)) }
            out.insights = await store.insights(); return out
        }
    }
    @State private var data: Shown?
    private var review: WeekReview? { data?.review }
    private var older: [(week: WeekReview, cards: [CardWithTasks])] { data?.older ?? [] }
    private var insights: Insights? { data?.insights }
    private var loaded: Bool { data != nil }
    @State private var copied = false
    @Environment(Navigator.self) private var nav
    private struct Key: Equatable { let start: LocalDate?, revision: Int }

    init(open: @escaping (UUID) -> Void) {
        self.open = open; let first: Shown? = PageData.shared.first(.review)
        _data = State(initialValue: first); _start = State(initialValue: first?.start)
    }

    /// The last full week, until you choose another.
    private var shown: LocalDate { start ?? thisWeek.adding(days: -7) }
    private var thisWeek: LocalDate { store.today.startOfWeek(firstDay: store.settings.weekStart) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                header
                if let r = review {
                    let saved = older.first { $0.week.start == r.start }?.cards ?? []
                    if !r.isEmpty { cards(r) }
                    // Its tasks were deleted since, so what was written down then is all there is.
                    else if let old = saved.first { KeepCard(fill: .white) { Text(old.card.body).textSelection(.enabled) }.frame(maxWidth: 440) }
                    else { EmptyPage(title: older.isEmpty ? "No review yet" : "Nothing to review", text: older.isEmpty ? "Finish a few tasks this week and they show up here." : "No tasks were finished or left over that week.") }
                    if let insights {
                        VStack(alignment: .leading, spacing: 14) { Text("Insights, last \(Insights.weeks) weeks").font(Heading.card).accessibilityAddTraits(.isHeader); InsightCards(insights: insights) }
                    } else if loaded, !(older.isEmpty && r.isEmpty) { Text("Insights appear here after about four weeks and \(Insights.leastTasks) finished tasks.").note() }
                    let list = older.filter { $0.week.start != r.start }
                    if !list.isEmpty { weeks(list) }
                }
            }.page()
        }
        .task(id: Key(start: start, revision: store.revision)) {
            let new = await Shown.load(store, start: start)
            if !Task.isCancelled { data = new; copied = false; if start != new.start { start = new.start } }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(DayFormat.week(shown, today: store.today)).font(Heading.page).lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
            Spacer()
            Button("Weekly review") { nav.sheet = .weekly }.buttonStyle(BoxButton()).fixedSize()
            if let r = review, !r.isEmpty {
                Button(copied ? "Copied" : "Copy") { copy(r) }.buttonStyle(BoxButton())
                let saved = older.first { $0.week.start == r.start }?.cards.map(\.id) ?? []
                MoreMenu(size: 36) { Button("Copy as text") { copy(r) }; if !saved.isEmpty { Divider(); Button("Delete this summary", role: .destructive) { store.deleteSummaries(saved) } } }
            }
            RoundButton(title: "Previous week", icon: "chevron.left") { start = shown.adding(days: -7) }.keyboardShortcut(AppAction.previousWeek.shortcut(store.settings))
            RoundButton(title: "Next week", icon: "chevron.right") { start = shown.adding(days: 7) }.keyboardShortcut(AppAction.nextWeek.shortcut(store.settings)).disabled(shown >= thisWeek).opacity(shown >= thisWeek ? 0.4 : 1)
        }.frame(minHeight: 44)
    }

    private func copy(_ r: WeekReview) { StandupCard.copy(r.text(today: store.today)); copied = true }

    private func cards(_ r: WeekReview) -> some View {
        MasonryLayout {
            if r.done > 0 { list("\(r.done) done", r.finished, .mint) }
            if r.openCount > 0 { list("\(r.openCount) left over", r.leftOver, .coral) }
            if !r.highlights.isEmpty { list("Highlights", r.highlights, .sand) }
            if let t = TimeSpent.about(r.tracked) { KeepCard(fill: .dusk) { VStack(alignment: .leading, spacing: 6) { CardHead(title: "Time") {}; Text("\(t.prefix(1).uppercased() + t.dropFirst()) on the timer") } } }
            if let b = r.busiest {
                KeepCard(fill: .fog) { VStack(alignment: .leading, spacing: 6) { CardHead(title: "Busiest priority") {}; Text("\(b.priority.name.capitalized), \(b.count) of \(r.done) done"); PriorityCounts(counts: r.byPriority).note() } }
            }
        }
    }

    private func list(_ title: String, _ lines: [String], _ color: CardColor) -> some View {
        KeepCard(fill: color) { VStack(alignment: .leading, spacing: 0) { CardHead(title: title) {}; ForEach(lines, id: \.self) { Text($0).fixedSize(horizontal: false, vertical: true).padding(.vertical, 7) } }.textSelection(.enabled) }.accessibilityElement(children: .contain)
    }

    private func weeks(_ list: [(week: WeekReview, cards: [CardWithTasks])]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Older weeks").font(Heading.card).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(list, id: \.week.start) { w in
                    Button { start = w.week.start } label: {
                        HStack { Text(DayFormat.week(w.week.start, today: store.today)); Spacer(); Text(w.week.isEmpty ? "Summary only" : w.week.short).note(); Image(systemName: "chevron.right").font(.system(size: 12, weight: .medium)) }
                            .padding(.horizontal, 10).frame(minHeight: 52).contentShape(.rect)
                    }.buttonStyle(.plain).overlay(alignment: .top) { Palette.line.frame(height: 1) }
                }
            }
        }
    }
}
