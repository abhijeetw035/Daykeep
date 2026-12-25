import DaykeepDomain
import DaykeepServices
import SwiftUI

enum CardTitle { static func text(_ c: Card, today: LocalDate) -> String { c.title.isEmpty ? c.day.map { DayFormat.relative($0, today: today) } ?? "" : c.title } }

struct CardView: View {
    let item: CardWithTasks
    let open: () -> Void
    @Environment(DaykeepStore.self) private var store
    @State private var showsDone = false
    @State private var showsAll = false
    @FocusState private var focused: Bool
    private static let limit = 8, doneLimit = 4

    private var isToday: Bool { item.card.day == store.today }

    var body: some View {
        let tops = item.tasks.filter { t in t.parentID == nil || !item.tasks.contains { $0.id == t.parentID } }
        // High first on today's card. Elsewhere the order is yours.
        let left = isToday ? tops.filter { !$0.done }.sorted { ($1.priority, $0.order) < ($0.priority, $1.order) } : tops.filter { !$0.done }, done = tops.filter(\.done)
        let tip = store.suggestion.flatMap { s in item.tasks.contains { $0.id == s.taskID } ? s : nil }
        KeepCard(fill: Palette.cardColor(item, today: store.today, byPriority: store.settings.colorsByPriority), recolor: item.card.trashedAt == nil ? { store.setColor(item.id, $0) } : nil, hasFooter: isToday && !done.isEmpty) {
            VStack(alignment: .leading, spacing: 0) {
                head(left.count, done.count)
                if !item.card.body.isEmpty { Text(item.card.body).lineLimit(10).lineSpacing(3).frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 8) }
                ForEach(showsAll ? left : Array(left.prefix(Self.limit))) { line($0) }
                if left.isEmpty, isToday, !done.isEmpty { Text("All done for today.").foregroundStyle(Palette.soft).padding(.vertical, 8) }
                if isToday ? unfolded(done) : true {
                    let room = isToday || showsAll ? done.count : max(0, min(Self.doneLimit, Self.limit - left.count))
                    ForEach(done.prefix(room)) { line($0) }
                    if !isToday { more(max(0, left.count - Self.limit) + max(0, done.count - min(Self.doneLimit, max(0, Self.limit - left.count)))) }
                }
                if isToday { more(max(0, left.count - Self.limit)) }
                if let tip { RepeatTip(suggestion: tip) }
                if !item.card.labelIDs.isEmpty { FlowLayout(spacing: 12) { ForEach(item.card.labelIDs.compactMap(store.label)) { LabelTag(label: $0) } }.padding(.top, 6) }
            }
        } footer: {
            if isToday, !done.isEmpty { DoneToggle(count: done.count, shown: Binding { unfolded(done) } set: { showsDone = $0; store.forgetMoved() }) }
        }
        .onTapGesture(perform: open).keyboardFocus($focused).onKeyPress(.return) { open(); return .handled }
        .accessibilityElement(children: .contain).accessibilityLabel(CardTitle.text(item.card, today: store.today)).accessibilityAction(named: "Open", open).accessibilityActions { CardActions(item: item, open: open) }
        .contextMenu { CardActions(item: item, open: open) }
    }

    /// A finished task moved here opens the list. Folded, it would seem to have vanished.
    private func unfolded(_ done: [TaskItem]) -> Bool { showsDone || done.contains { store.justMoved.contains($0.id) } }

    private func line(_ t: TaskItem) -> some View {
        let steps = item.tasks.filter { $0.parentID == t.id }
        return TaskLine(task: t, day: item.card.day, lane: item.card.laneLabelID, steps: (steps.filter(\.done).count, steps.count), open: open).transition(.row)
    }

    /// Never hides tasks without saying so.
    @ViewBuilder private func more(_ hidden: Int) -> some View { if hidden > 0 { WordButton(showsAll ? "Show fewer" : "\(hidden) more") { showsAll.toggle() } } }

    private func head(_ left: Int, _ done: Int) -> some View {
        let c = item.card
        return Group {
            if !CardTitle.text(c, today: store.today).isEmpty || c.pinned {
                CardHead(title: CardTitle.text(c, today: store.today), label: store.label(c.laneLabelID)) {
                    if c.pinned { Button("Unpin", systemImage: "pin.fill") { store.setPinned(item.id, false) }.labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(Palette.ink).help("Unpin") }
                    else if let day = c.day {
                        if [0, 1, -1].contains(store.today.days(until: day)), day >= store.today { Text(DayFormat.full(day, today: store.today)) } else { Text(left > 0 ? "\(left) to do" : "\(done) done") }
                    }
                }
            }
        }
    }
}

struct CardActions: View {
    let item: CardWithTasks
    let open: () -> Void
    @Environment(DaykeepStore.self) private var store
    @Environment(Navigator.self) private var nav

    var body: some View {
        let c = item.card
        Button("Open", action: open)
        Button(c.pinned ? "Unpin" : "Pin") { store.setPinned(item.id, !c.pinned) }
        Menu("Colour") {
            Toggle("Automatic", isOn: Binding { c.color == nil } set: { _ in store.setColor(item.id, nil) })
            ForEach(CardColor.choices, id: \.self) { k in Toggle(k.name, isOn: Binding { c.color == k } set: { _ in store.setColor(item.id, k) }) }
        }
        LabelMenu(selected: c.labelIDs, toggle: { store.toggleLabel($0, onCard: item.id) })
        if !item.tasks.isEmpty { Button("Save as Template…") { nav.sheet = .template(Template(name: c.title, tasks: item.tasks, labels: store.labels, lane: c.laneLabelID, calendar: store.clock.calendar)) } }
        Button(c.archived ? "Put Back on Board" : "Archive") { store.setArchived(item.id, !c.archived) }
        Divider()
        Button("Delete", role: .destructive) { store.trash(item.id) }
    }
}

/// "You add this often. Repeat it?", inside the card with the task.
struct RepeatTip: View {
    let suggestion: RepeatSuggestion
    @Environment(DaykeepStore.self) private var store
    @State private var custom = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("You add “\(suggestion.text)” often. Repeat it?").note()
            HStack(spacing: 14) {
                WordButton(suggestion.frequency.title, strong: true) { store.acceptSuggestion() }
                WordButton("Other…", strong: true) { custom = true }.popover(isPresented: $custom) {
                    RuleEditor(rule: Rule(text: suggestion.text, frequency: suggestion.frequency, start: store.today), isNew: true, save: { store.repeatTask(suggestion.taskID, $0.frequency, time: $0.time); store.clearSuggestion() }) { custom = false }
                }
                WordButton("No") { store.dismissSuggestion() }
            }
        }.padding(.vertical, 6)
    }
}

/// Worked out from past days each time. Ticking a task here finishes it on its own day.
struct LeftOverCard: View {
    let groups: [BacklogGroup], stale: Int
    let open: (UUID) -> Void, goThrough: () -> Void
    @Environment(DaykeepStore.self) private var store
    @State private var showsAll = false
    private static let limit = 8

    var body: some View {
        let tasks = groups.flatMap(\.tasks).sorted { ($0.originDay, $0.order) < ($1.originDay, $1.order) }
        KeepCard(fill: store.settings.leftOverColor, recolor: { c in store.updateSettings { $0.leftOverColor = c } }) {
            VStack(alignment: .leading, spacing: 0) {
                CardHead(title: "Left over") { if let first = tasks.first { Text("from \(first.originDay.days(until: store.today) > 6 ? DayFormat.day(first.originDay, today: store.today) : DayFormat.full(first.originDay, today: store.today))") } }
                if stale > 0 {
                    Text(stale == 1 ? "1 task hasn’t moved in a week." : "\(stale) tasks haven’t moved in a week.").note().padding(.top, 4)
                    HStack(spacing: 14) { WordButton("Go through them", strong: true, action: goThrough); WordButton("Not now") { store.snoozeStale() } }
                }
                ForEach(showsAll ? tasks : Array(tasks.prefix(Self.limit))) { t in TaskLine(task: t, day: nil, style: .leftOver) { open(t.cardID) }.transition(.row) }
                if tasks.count > Self.limit { WordButton(showsAll ? "Show fewer" : "\(tasks.count - Self.limit) more") { showsAll.toggle() } }
            }
        } footer: { WordButton("Move to today") { store.move(tasks.map(\.id), to: store.today) }.help("Moves all of them") }
        .accessibilityElement(children: .contain).accessibilityLabel("Left over")
    }
}

/// Left over as an open card, with a choice for each task.
struct LeftOverSheet: View {
    let close: () -> Void
    @Environment(DaykeepStore.self) private var store

    var body: some View {
        let stale = Set(store.stale.map(\.id)), all = store.backlog.flatMap(\.tasks) + store.stale.filter { s in !store.backlog.contains { $0.tasks.contains { $0.id == s.id } } }
        OpenCard(fill: store.settings.leftOverColor, close: close) {
            Text("Left over").font(Heading.openCard)
            if all.isEmpty { Text("Nothing left over.").foregroundStyle(Palette.soft) }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(all.sorted { $0.originDay < $1.originDay }) { t in
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(alignment: .top, spacing: 12) { Checkbox(task: t) { store.toggle(t.id) }.padding(.top, 1); Text(t.text).font(.system(size: 16)); Spacer(); Text(DayFormat.age(days: max(0, t.originDay.days(until: store.today)))).note() }
                            HStack(spacing: 16) {
                                WordButton("Do today", strong: true) { store.move([t.id], to: store.today); store.keep(t.id) }
                                WordButton("Next week") { store.move([t.id], to: store.today.startOfWeek(firstDay: store.settings.weekStart).adding(days: 7)) }
                                if stale.contains(t.id) { WordButton("Keep") { store.keep(t.id) }.help("Leaves it here and stops pointing it out for a week") }
                                WordButton("Delete", danger: true) { store.deleteTask(t.id) }
                            }.padding(.leading, 30)
                        }
                    }
                }.padding(.vertical, 4).padding(.trailing, 14)
            }.padding(.trailing, -14).frame(maxHeight: 440).fixedSize(horizontal: false, vertical: true)
            HStack { Spacer(); WordButton("Close", strong: true, action: close) }
        }
    }
}
