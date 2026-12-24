import DaykeepDomain
import DaykeepServices
import SwiftUI

struct WeekView: View {
    let open: (UUID) -> Void
    @Environment(DaykeepStore.self) private var store
    /// Weeks from the current one, so the page follows the date by itself.
    @State private var offset = 0
    @State private var cards: [CardWithTasks] = []
    @State private var summary: WeekSummary?
    private struct Key: Equatable { let start: LocalDate, revision: Int }

    private var start: LocalDate { store.today.startOfWeek(firstDay: store.settings.weekStart).adding(days: offset * 7) }

    var body: some View {
        let days = (0..<7).map { start.adding(days: $0) }
        VStack(alignment: .leading, spacing: 14) {
            header
            if let summary { WeekStrip(summary: summary) }
            ScrollView {
                WeekColumns(weights: days.map { store.settings.compactWeekends && $0.weekday.isWeekend && $0 != store.today ? 0.8 : 1 }) {
                    ForEach(days, id: \.self) { day in DayColumn(day: day, cards: cards.filter { $0.card.day == day }, open: open) }
                }.motion(cards)
            }
        }
        .padding(20)
        .task(id: Key(start: start, revision: store.revision)) { (cards, summary) = await store.week(from: start) }
        .onChange(of: store.today) { offset = 0 }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(summary?.title(today: store.today) ?? "Week").font(.title2.weight(.semibold))
            Spacer()
            Button("Previous week", systemImage: "chevron.left") { offset -= 1 }.keyboardShortcut(.leftArrow).help("Previous week (⌘←)")
            Button("Today") { offset = 0 }.disabled(offset == 0)
            Button("Next week", systemImage: "chevron.right") { offset += 1 }.keyboardShortcut(.rightArrow).help("Next week (⌘→)")
        }.labelStyle(.iconOnly)
    }
}

/// How the week is going, in one line.
struct WeekStrip: View {
    let summary: WeekSummary

    var body: some View {
        let total = summary.done + summary.open
        HStack(alignment: .top, spacing: 26) {
            number(summary.done, "done")
            number(summary.open, "open")
            VStack(alignment: .leading, spacing: 7) {
                bar(total)
                HStack(spacing: 10) {
                    Text("Done:")
                    ForEach(Priority.allCases.reversed(), id: \.self) { p in
                        HStack(spacing: 4) { Circle().fill(Palette.dot(p)).frame(width: 7, height: 7); Text("\(summary.byPriority[p] ?? 0) \(p.name)") }
                    }
                }.font(.caption).foregroundStyle(Palette.soft)
            }.padding(.top, 5)
            if !summary.highlights.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Highlights").font(.caption.weight(.semibold)).foregroundStyle(Palette.soft)
                    Text(summary.highlights.prefix(3).joined(separator: "  ·  ")).lineLimit(2)
                }.padding(.top, 1)
            }
            Spacer(minLength: 0)
        }.padding(14).background(Palette.raised, in: .rect(cornerRadius: 12))
    }

    /// The whole week, filled with what's done, coloured by priority.
    private func bar(_ total: Int) -> some View {
        HStack(spacing: 0) {
            ForEach(Priority.allCases.reversed(), id: \.self) { p in
                Palette.dot(p).frame(width: total == 0 ? 0 : 190 * CGFloat(summary.byPriority[p] ?? 0) / CGFloat(total))
            }
            Spacer(minLength: 0)
        }.frame(width: 190, height: 8).background(Palette.line).clipShape(.capsule).motion(summary.done)
            .accessibilityElement(children: .ignore).accessibilityLabel("\(summary.done) of \(total) tasks done this week")
    }

    private func number(_ n: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) { Text("\(n)").font(.title.weight(.semibold)).monospacedDigit().contentTransition(.numericText()); Text(label).font(.caption).foregroundStyle(Palette.soft) }.accessibilityElement(children: .combine)
    }
}

/// Columns side by side, as tall as the tallest, with widths shared out by weight.
struct WeekColumns: Layout {
    let weights: [Double]
    var spacing: CGFloat = 8, minHeight: CGFloat = 380

    private func widths(_ total: CGFloat) -> [CGFloat] {
        let free = max(0, total - spacing * CGFloat(weights.count - 1))
        // In a small window, narrower columns would break words, so all days are equal.
        let weights = free * (weights.min() ?? 1) / weights.reduce(0, +) < 125 ? weights.map { _ in 1 } : weights, sum = weights.reduce(0, +)
        return weights.map { free * $0 / sum }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 900
        return CGSize(width: w, height: zip(subviews, widths(w)).map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }.reduce(minHeight, max))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for (view, w) in zip(subviews, widths(bounds.width)) { view.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: w, height: bounds.height)); x += w + spacing }
    }
}

struct DayColumn: View {
    let day: LocalDate, cards: [CardWithTasks]
    let open: (UUID) -> Void
    @Environment(DaykeepStore.self) private var store
    @State private var targeted = false
    @State private var adding = 0

    private var isToday: Bool { day == store.today }
    private var repeats: [Rule] { day > store.today ? store.rules.filter { RuleEngine.isDue($0, on: day) } : [] }

    var body: some View {
        let tasks = cards.flatMap(\.tasks), done = tasks.filter(\.done).count
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(isToday ? "Today" : day.weekday.short).font(.caption.weight(.semibold)).foregroundStyle(isToday ? Color.primary : Palette.soft)
                    Text("\(day.day)").font(.title2.weight(isToday ? .bold : .medium)).foregroundStyle(day < store.today ? Palette.soft : Color.primary)
                }
                Spacer(minLength: 0)
                if !tasks.isEmpty { Text("\(done)/\(tasks.count)").font(.caption).monospacedDigit().foregroundStyle(Palette.soft).accessibilityLabel("\(done) of \(tasks.count) done") }
            }
            ForEach(cards) { card in
                if let l = store.label(card.card.laneLabelID) { Chip(text: l.name, fill: Palette.fill(l.color)) }
                ForEach(card.open + card.done) { WeekTask(task: $0, open: open).transition(.row) }
            }
            ForEach(repeats) { Label($0.text, systemImage: "repeat").font(.callout).foregroundStyle(Palette.soft).help("Will be added on the day") }
            if tasks.isEmpty, repeats.isEmpty, day >= store.today { empty }
            AddField(prompt: "Add", showsHints: false, focusTrigger: adding) { store.add($0, on: day) }.font(.callout).padding(.horizontal, 3)
            Spacer(minLength: 0)
        }
        .padding(9).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(targeted ? Palette.accent.opacity(0.22) : isToday ? Palette.accent.opacity(0.1) : Palette.raised, in: .rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(isToday || targeted ? Palette.accent : .clear, lineWidth: 1.5) }
        .contentShape(.rect)
        .dropDestination(for: String.self) { ids, _ in
            let ids = ids.compactMap(UUID.init(uuidString:))
            store.move(ids, to: day)
            return !ids.isEmpty
        } isTargeted: { targeted = $0 }
        .motion(targeted)
    }

    private var empty: some View {
        Button { adding += 1 } label: {
            VStack(spacing: 5) { Image(systemName: "plus.circle"); Text("Plan something").font(.caption).multilineTextAlignment(.center) }
                .foregroundStyle(Palette.soft).frame(maxWidth: .infinity, minHeight: 74)
                .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(Palette.line, style: StrokeStyle(lineWidth: 1, dash: [4, 4])) }.contentShape(.rect)
        }.buttonStyle(.plain)
    }
}

struct WeekTask: View {
    let task: TaskItem
    let open: (UUID) -> Void
    @Environment(DaykeepStore.self) private var store

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Checkbox(task: task) { store.toggle(task.id) }
            VStack(alignment: .leading, spacing: 1) {
                Text(task.text).font(.callout).strikethrough(task.done).foregroundStyle(task.done ? Palette.soft : Color.primary).lineLimit(4)
                if !task.done, let r = task.remindAt { Text(TimeOfDay(r, calendar: store.clock.calendar).short).font(.caption).foregroundStyle(Palette.soft) }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6).padding(.leading, 9).padding(.trailing, 5)
        .background(task.done ? Color.clear : Palette.surface, in: .rect(cornerRadius: 8))
        .overlay(alignment: .leading) { if !task.done { Capsule().fill(Palette.dot(task.priority)).frame(width: 3).padding(.vertical, 6).padding(.leading, 3).accessibilityLabel("\(task.priority.name) priority") } }
        .contentShape(.rect).onTapGesture { open(task.cardID) }.draggable(task.id.uuidString)
    }
}

struct MovePicker: View {
    let id: UUID
    let close: () -> Void
    @Environment(DaykeepStore.self) private var store
    @State private var date = Date()

    var body: some View {
        VStack(alignment: .trailing) {
            DatePicker("Move to", selection: $date, displayedComponents: .date).datePickerStyle(.graphical).labelsHidden()
            Button("Move") { store.move([id], to: LocalDate(date, calendar: store.clock.calendar)); close() }.keyboardShortcut(.defaultAction)
        }.padding(12)
    }
}
