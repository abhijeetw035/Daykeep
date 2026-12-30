import DaykeepDomain
import DaykeepServices
import SwiftUI

enum CardTitle { static func text(_ c: Card, today: LocalDate) -> String { c.title.isEmpty ? c.day.map { DayFormat.relative($0, today: today) } ?? "" : c.title } }

struct CardView: View {
    let item: CardWithTasks
    let open: () -> Void
    @Environment(DaykeepStore.self) private var store
    @Environment(Navigator.self) private var nav
    @State private var showsDone = false
    @State private var showsAll = false
    @FocusState private var focused: Bool
    /// The task the arrow keys are on, while the card has the keyboard.
    @State private var marked: UUID?
    private static let limit = 8, doneLimit = 4

    private var isToday: Bool { item.card.day == store.today }
    private func isOpen(_ t: TaskItem) -> Bool { Ticking.shared.isOpen(t) }

    var body: some View {
        let tops = item.tasks.filter { t in (t.parentID == nil || !item.tasks.contains { $0.id == t.parentID }) && !Ticking.shared.late.contains(t.id) }
        // High first on today's card. Elsewhere the order is yours.
        let left = isToday ? tops.filter(isOpen).sorted { ($1.priority, $0.order) < ($0.priority, $1.order) } : tops.filter(isOpen), done = tops.filter { !isOpen($0) }
        let tip = store.suggestion.flatMap { s in item.tasks.contains { $0.id == s.taskID } ? s : nil }
        KeepCard(fill: Palette.cardColor(item, today: store.today, byPriority: store.settings.colorsByPriority), recolor: item.card.trashedAt == nil ? { store.setColor(item.id, $0) } : nil, hasFooter: isToday && !done.isEmpty) {
            VStack(alignment: .leading, spacing: 0) {
                head(left.count, done.count)
                if !item.card.body.isEmpty { Text(item.card.body).lineLimit(10).lineSpacing(3).frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 8) }
                if left.isEmpty, isToday, !done.isEmpty { AllDone().transition(.opacity) }
                // One list, so a ticked task slides down into the finished ones.
                let room = isToday ? unfolded(done) ? done.count : 0 : showsAll ? done.count : max(0, min(Self.doneLimit, Self.limit - left.count))
                ForEach((showsAll ? left : Array(left.prefix(Self.limit))) + done.prefix(room)) { line($0) }
                if !isToday { more(max(0, left.count - Self.limit) + max(0, done.count - min(Self.doneLimit, max(0, Self.limit - left.count)))) }
                if isToday { more(max(0, left.count - Self.limit)) }
                if let tip { RepeatTip(suggestion: tip) }
                if !item.card.labelIDs.isEmpty { FlowLayout(spacing: 12) { ForEach(item.card.labelIDs.compactMap(store.label)) { LabelTag(label: $0) } }.padding(.top, 6) }
            }
        } footer: {
            if isToday, !done.isEmpty { DoneToggle(count: done.count, shown: Binding { unfolded(done) } set: { showsDone = $0; store.forgetMoved() }) }
        }
        .onTapGesture(perform: open).keyboardFocus($focused).onKeyPress(.return) { nav.byKeyboard = true; open(); return .handled }
        .onChange(of: nav.back) { if nav.back == item.id { focused = true; nav.back = nil } }.opens(from: item.id, hidden: nav.raised == item.id)
        .onKeyPress(.downArrow) { mark(1) }.onKeyPress(.upArrow) { mark(-1) }
        .onKeyPress(.space) { act { id in if let t = item.tasks.first(where: { $0.id == id }) { Ticking.shared.tick(t, store) } } }.onKeyPress(keys: [.delete, "\u{7F}"]) { _ in act { store.deleteTask($0) } }
        .onChange(of: focused) { if !focused { marked = nil } }
        .accessibilityElement(children: .contain).accessibilityLabel(CardTitle.text(item.card, today: store.today)).accessibilityAction(named: "Open", open).accessibilityActions { CardActions(item: item, open: open) }
        .contextMenu { CardActions(item: item, open: open) }
    }

    /// A finished task moved here opens the list. Folded, it would seem to have vanished.
    private func unfolded(_ done: [TaskItem]) -> Bool { showsDone || done.contains { store.justMoved.contains($0.id) } }

    private func line(_ t: TaskItem) -> some View {
        let steps = item.tasks.filter { $0.parentID == t.id }
        return TaskLine(task: t, day: item.card.day, lane: item.card.laneLabelID, steps: (steps.filter(\.done).count, steps.count), marked: marked == t.id, open: open).transition(.row)
    }

    /// The tasks on show, from the top.
    private var listed: [TaskItem] {
        let tops = item.tasks.filter { t in t.parentID == nil || !item.tasks.contains { $0.id == t.parentID } }, left = tops.filter(isOpen), done = tops.filter { !isOpen($0) }
        let sorted = isToday ? left.sorted { ($1.priority, $0.order) < ($0.priority, $1.order) } : left
        let room = isToday ? unfolded(done) ? done.count : 0 : showsAll ? done.count : max(0, min(Self.doneLimit, Self.limit - left.count))
        return (showsAll ? sorted : Array(sorted.prefix(Self.limit))) + done.prefix(room)
    }

    private func mark(_ by: Int) -> KeyPress.Result {
        let all = listed
        guard !all.isEmpty else { return .ignored }
        let now = all.firstIndex { $0.id == marked }
        marked = all[now.map { min(max($0 + by, 0), all.count - 1) } ?? (by > 0 ? 0 : all.count - 1)].id
        return .handled
    }

    /// Does something to the marked task and moves on to the next.
    private func act(_ change: (UUID) -> Void) -> KeyPress.Result {
        let all = listed
        guard let i = all.firstIndex(where: { $0.id == marked }) else { return .ignored }
        change(all[i].id); marked = (all.indices.contains(i + 1) ? all[i + 1] : i > 0 ? all[i - 1] : nil)?.id
        return .handled
    }

    /// Never hides tasks without saying so.
    @ViewBuilder private func more(_ hidden: Int) -> some View { if hidden > 0 { WordButton(showsAll ? "Show fewer" : "\(hidden) more") { withAnimation(.glide(0.26)) { showsAll.toggle() } } } }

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
        if !item.tasks.isEmpty { Button("Save as template…") { nav.sheet = .template(Template(name: c.title, tasks: item.tasks, labels: store.labels, lane: c.laneLabelID, calendar: store.clock.calendar)) } }
        Button(c.archived ? "Put back on Board" : "Archive") { store.setArchived(item.id, !c.archived) }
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
    @Environment(Navigator.self) private var nav
    @State private var showsAll = false
    private static let limit = 8

    var body: some View {
        let tasks = (groups.flatMap(\.tasks).filter { Ticking.shared.held[$0.id] == nil } + Ticking.shared.lateTasks).sorted { ($0.originDay, $0.order) < ($1.originDay, $1.order) }
        KeepCard(fill: store.settings.leftOverColor, recolor: { c in store.updateSettings { $0.leftOverColor = c } }) {
            VStack(alignment: .leading, spacing: 0) {
                CardHead(title: "Left over") { if let first = tasks.first { Text(DayFormat.since(first.originDay, today: store.today, firstDay: store.settings.weekStart)) } }
                if stale > 0 {
                    Text(stale == 1 ? "1 task hasn’t moved in a week." : "\(stale) tasks haven’t moved in a week.").note().padding(.top, 4)
                    HStack(spacing: 14) { WordButton("Go through them", strong: true, action: goThrough); WordButton("Not now") { store.snoozeStale() } }
                }
                ForEach(showsAll ? tasks : Array(tasks.prefix(Self.limit))) { t in TaskLine(task: t, day: nil, style: .leftOver) { open(t.cardID) }.transition(.row) }
                if tasks.count > Self.limit { WordButton(showsAll ? "Show fewer" : "\(tasks.count - Self.limit) more") { withAnimation(.glide(0.26)) { showsAll.toggle() } } }
            }
        } footer: { WordButton("Move to today") { store.move(tasks.filter { !$0.done }.map(\.id), to: store.today) }.help("Moves all of them") }
        .opens(from: CardFrames.leftOver, hidden: nav.raised == CardFrames.leftOver)
        .accessibilityElement(children: .contain).accessibilityLabel("Left over")
    }
}

/// Left over as an open card, with a choice for each task.
struct LeftOverSheet: View {
    let close: () -> Void
    @Environment(DaykeepStore.self) private var store

    var body: some View {
        let stale = Set(store.stale.map(\.id)), all = store.backlog.flatMap(\.tasks) + store.stale.filter { s in !store.backlog.contains { $0.tasks.contains { $0.id == s.id } } }
        OpenCard(id: CardFrames.leftOver, fill: store.settings.leftOverColor, close: close) {
            Text("Left over").font(Heading.openCard).foregroundStyle(TitleTone())
            if all.isEmpty { Text("Nothing left over.").foregroundStyle(Palette.soft) }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(all.sorted { $0.originDay < $1.originDay }) { t in
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(alignment: .top, spacing: 12) { Checkbox(task: t).padding(.top, 1); Text(t.text).font(.system(size: 16)); Spacer(); Text(DayFormat.age(days: max(0, t.originDay.days(until: store.today)))).note() }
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
            CloseLine().arrivesLate()
        }
    }
}

private struct CloseLine: View {
    @Environment(\.leaveCard) private var leave
    var body: some View { HStack { Spacer(); WordButton("Close", strong: true) { leave(true) } } }
}
