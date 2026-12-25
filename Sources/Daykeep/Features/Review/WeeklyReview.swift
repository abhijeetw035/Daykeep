import DaykeepDomain
import DaykeepServices
import SwiftUI

/// Three steps: what's left over, how the week went, and the week ahead. You can stop anywhere; what you decided is already done.
struct WeeklyReview: View {
    let close: () -> Void
    @Environment(DaykeepStore.self) private var store
    @Environment(Navigator.self) private var nav
    @State private var skipped: Set<UUID> = []
    @State private var seesWeek = false
    @State private var review: WeekReview?

    private var left: [TaskItem] { store.backlog.flatMap(\.tasks).filter { !skipped.contains($0.id) }.sorted { ($0.originDay, $0.order) < ($1.originDay, $1.order) } }
    private var thisWeek: LocalDate { store.today.startOfWeek(firstDay: store.settings.weekStart) }
    /// From the fifth day on, the week to look back at is this one.
    private var looksAtThisWeek: Bool { thisWeek.days(until: store.today) >= 4 }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack { Text("Weekly review").font(Heading.window); Spacer(); Text(seesWeek || left.isEmpty ? "Your week" : "\(left.count) left over").note() }
            if let t = left.first, !seesWeek { decide(t) } else { week }
        }.padding(26).frame(width: 560).background(Palette.background).daykeepText().motion(left.first?.id)
            .task(id: store.revision) { review = await store.review(of: looksAtThisWeek ? thisWeek : thisWeek.adding(days: -7)) }
    }

    private func decide(_ t: TaskItem) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(t.text).font(Heading.card).fixedSize(horizontal: false, vertical: true)
                Text("Planned for \(DayFormat.full(t.originDay, today: store.today)), \(DayFormat.age(days: max(0, t.originDay.days(until: store.today)))) ago").note()
            }.padding(20).frame(maxWidth: .infinity, alignment: .leading).background(Palette.fill(store.settings.leftOverColor), in: .rect(cornerRadius: 12)).id(t.id)
            HStack(spacing: 8) {
                choice("Today", "t") { store.move([t.id], to: store.today) }
                choice("Next week", "n") { store.move([t.id], to: thisWeek.adding(days: 7)) }
                choice("Drop", "d") { store.deleteTask(t.id) }
                choice("Skip", "s") { skipped.insert(t.id) }
            }
            HStack { Text("⌘Z takes back the last one.").note(); Spacer(); WordButton("See your week") { seesWeek = true }; Button("Stop here", action: close).keyboardShortcut(.cancelAction).buttonStyle(BoxButton()) }
        }
    }

    private func choice(_ title: String, _ key: Character, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { HStack(spacing: 8) { Text(title); Text(String(key).uppercased()).note().padding(.horizontal, 6).overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(Palette.outline) } } }.buttonStyle(BoxButton()).keyboardShortcut(KeyEquivalent(key), modifiers: []).accessibilityLabel(title)
    }

    @ViewBuilder private var week: some View {
        if let r = review {
            Text(DayFormat.week(r.start, today: store.today)).font(Heading.card)
            if r.isEmpty { Text("Nothing was finished or left over.").foregroundStyle(Palette.soft) } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text(r.short + (TimeSpent.about(r.tracked).map { ", \($0) on the timer" } ?? ""))
                    PriorityCounts(counts: r.byPriority).foregroundStyle(Palette.soft)
                    if !r.highlights.isEmpty { Text("\(Text("Highlights").fontWeight(.semibold))  \(r.highlights.joined(separator: ", "))").fixedSize(horizontal: false, vertical: true) }
                }.padding(20).frame(maxWidth: .infinity, alignment: .leading).background(Palette.fill(.mint), in: .rect(cornerRadius: 12))
            }
        }
        HStack {
            if seesWeek, !left.isEmpty { WordButton("Back to left over") { seesWeek = false } }
            Spacer()
            Button("Close", action: close).keyboardShortcut(.cancelAction).buttonStyle(BoxButton())
            Button(looksAtThisWeek ? "Plan next week" : "Plan this week") { nav.show(.week); nav.weekOffset = looksAtThisWeek ? 1 : 0; close() }.keyboardShortcut(.defaultAction).buttonStyle(BoxButton(kind: .main))
        }
    }
}

/// What twelve weeks of finished tasks say.
struct InsightCards: View {
    let insights: Insights

    var body: some View {
        MasonryLayout {
            if insights.slips.contains(where: { $0.late > 0 }) {
                card("What slips", .coral) {
                    ForEach(insights.slips.prefix(5), id: \.name) { s in row(s.name, "\(s.percent)% late") }
                    Text("Finished after the day they were first planned for.").note().padding(.top, 4)
                }
            }
            card("Average wait", .fog) { Text(insights.wait < 0.5 ? "Most tasks are done on the day" : "\(insights.wait.formatted(.number.precision(.fractionLength(0...1)))) \(insights.wait == 1 ? "day" : "days") from planned to done").padding(.vertical, 5) }
            card("Best days", .sand) { ForEach(insights.bestDays, id: \.day) { d in row(d.day.long, "\(d.count) done") } }
            if !insights.time.isEmpty { card("Time", .dusk) { ForEach(insights.time.prefix(5), id: \.name) { t in row(t.name, TimeSpent.about(t.seconds) ?? TimeSpent.exact(t.seconds)) } } }
        }
    }

    private func card(_ title: String, _ color: CardColor, @ViewBuilder _ rows: () -> some View) -> some View { KeepCard(fill: color) { VStack(alignment: .leading, spacing: 0) { CardHead(title: title) {}; rows() } }.accessibilityElement(children: .contain) }
    private func row(_ a: String, _ b: String) -> some View { HStack { Text(a); Spacer(); Text(b).note() }.padding(.vertical, 5).accessibilityElement(children: .combine) }
}
