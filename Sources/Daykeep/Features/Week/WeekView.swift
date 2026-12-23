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
        VStack(alignment: .leading, spacing: 14) {
            header
            ScrollView {
                HStack(alignment: .top, spacing: 8) {
                    ForEach((0..<7).map { start.adding(days: $0) }, id: \.self) { day in
                        DayColumn(day: day, cards: cards.filter { $0.card.day == day }, open: open)
                    }
                }
            }
        }
        .padding(20)
        .task(id: Key(start: start, revision: store.revision)) { (cards, summary) = await store.week(from: start) }
        .onChange(of: store.today) { offset = 0 }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text(summary?.title(today: store.today) ?? "Week").font(.title2.weight(.semibold))
            if let s = summary { Text("\(s.done) done, \(s.open) open").foregroundStyle(.secondary) }
            Spacer()
            Button("Previous week", systemImage: "chevron.left") { offset -= 1 }.keyboardShortcut(.leftArrow)
            Button("Today") { offset = 0 }.disabled(offset == 0)
            Button("Next week", systemImage: "chevron.right") { offset += 1 }.keyboardShortcut(.rightArrow)
        }.labelStyle(.iconOnly)
    }
}

struct DayColumn: View {
    let day: LocalDate, cards: [CardWithTasks]
    let open: (UUID) -> Void
    @Environment(DaykeepStore.self) private var store
    @State private var targeted = false

    var body: some View {
        let isToday = day == store.today
        VStack(alignment: .leading, spacing: 7) {
            Text(isToday ? "Today" : "\(day.weekday.short) \(day.day)").font(.headline).foregroundStyle(isToday ? .primary : .secondary)
            ForEach(cards) { card in
                if let l = store.label(card.card.laneLabelID) { Chip(text: l.name, fill: Palette.fill(l.color)) }
                ForEach(card.open + card.done) { row($0) }
            }
            // Repeats that will be added when the day comes.
            if day > store.today {
                ForEach(store.rules.filter { RuleEngine.isDue($0, on: day) }) { Label($0.text, systemImage: "repeat").font(.callout).foregroundStyle(.secondary) }
            }
            AddField(prompt: "Add", showsHints: false) { store.add($0, on: day) }.font(.callout)
            Spacer(minLength: 0)
        }
        .padding(9).frame(maxWidth: .infinity, minHeight: 340, alignment: .topLeading)
        .background(targeted ? Palette.accent.opacity(0.2) : Palette.raised, in: .rect(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(isToday ? Palette.accent : .clear, lineWidth: 2) }
        .contentShape(.rect)
        .dropDestination(for: String.self) { ids, _ in
            let ids = ids.compactMap(UUID.init(uuidString:))
            store.move(ids, to: day)
            return !ids.isEmpty
        } isTargeted: { targeted = $0 }
    }

    private func row(_ t: TaskItem) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Checkbox(task: t) { store.toggle(t.id) }
            VStack(alignment: .leading, spacing: 1) {
                Text(t.text).font(.callout).strikethrough(t.done).foregroundStyle(t.done ? .secondary : .primary).lineLimit(4)
                if !t.done, let r = t.remindAt { Text(TimeOfDay(r, calendar: store.clock.calendar).short).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
            if !t.done { Circle().fill(Palette.dot(t.priority)).frame(width: 7, height: 7).accessibilityLabel("\(t.priority.name) priority") }
        }
        .contentShape(.rect).onTapGesture { open(t.cardID) }.draggable(t.id.uuidString)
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
