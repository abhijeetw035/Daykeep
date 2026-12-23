import DaykeepDomain
import DaykeepServices
import SwiftUI

/// Tags under a task.
struct TaskChips: View {
    let task: TaskItem, day: LocalDate?
    @Environment(DaykeepStore.self) private var store

    static func isEmpty(_ t: TaskItem) -> Bool { t.done || (t.remindAt == nil && t.ruleID == nil && !t.blocker && t.labelIDs.isEmpty) }

    var body: some View {
        FlowLayout {
            if let r = task.remindAt { Chip(text: DayFormat.moment(r, today: store.today, calendar: store.clock.calendar), icon: "bell", tint: r < store.clock.now ? Palette.high : .primary) }
            if task.ruleID != nil { Chip(text: "Repeats", icon: "repeat") }
            if task.blocker { Chip(text: "Blocker", icon: "flag.fill", tint: Palette.high) }
            ForEach(task.labelIDs.compactMap(store.label)) { Chip(text: $0.name, fill: Palette.fill($0.color)) }
        }
    }
}

struct CardTitle: View {
    let card: Card, today: LocalDate

    static func text(_ c: Card, today: LocalDate) -> String { c.title.isEmpty ? c.day.map { DayFormat.relative($0, today: today) } ?? "" : c.title }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(Self.text(card, today: today)).font(.title3.weight(.semibold))
            if card.day == today, card.title.isEmpty { Text(DayFormat.day(today, today: today)).font(.callout).foregroundStyle(.secondary) }
        }
    }
}

struct CardView: View {
    let item: CardWithTasks
    let open: () -> Void
    @Environment(DaykeepStore.self) private var store
    @State private var hovering = false

    private static let shown = 8

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                CardTitle(card: item.card, today: store.today)
                Spacer(minLength: 4)
                if item.card.trashedAt == nil { IconButton(title: item.card.pinned ? "Unpin" : "Pin", icon: item.card.pinned ? "pin.fill" : "pin", active: item.card.pinned) { store.setPinned(item.id, !item.card.pinned) }.opacity(hovering || item.card.pinned ? 1 : 0) }
            }
            if !item.card.body.isEmpty { Text(item.card.body).lineLimit(10).font(.callout) }
            ForEach(item.open.prefix(Self.shown)) { task in
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Checkbox(task: task) { store.toggle(task.id) }
                    VStack(alignment: .leading, spacing: 3) {
                        TaskText(text: task.text, issueBase: store.settings.issueBase)
                        if !TaskChips.isEmpty(task) { TaskChips(task: task, day: item.card.day) }
                    }
                }.padding(.leading, task.parentID == nil ? 0 : 18)
            }
            if item.open.count > Self.shown { Text("+\(item.open.count - Self.shown) more").font(.caption).foregroundStyle(.secondary) }
            if !item.done.isEmpty { completed }
            footer
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.fill(item), in: .rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.line.opacity(0.7)) }
        .shadow(color: .black.opacity(hovering ? 0.18 : 0), radius: 6, y: 2)
        .contentShape(.rect(cornerRadius: 12))
        .onHover { hovering = $0 }
        .onTapGesture(perform: open)
        .accessibilityElement(children: .contain).accessibilityLabel(CardTitle.text(item.card, today: store.today))
        .accessibilityAction(named: "Open", open)
    }

    @ViewBuilder private var completed: some View {
        Divider()
        Text("\(item.done.count) completed").font(.caption).foregroundStyle(.secondary)
        ForEach(item.done.prefix(item.open.isEmpty ? 4 : 2)) { task in
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Checkbox(task: task) { store.toggle(task.id) }
                Text(task.text).strikethrough().foregroundStyle(.secondary).help(DayFormat.completed(task.doneAt!, today: store.today, calendar: store.clock.calendar))
            }
        }
    }

    private var footer: some View {
        HStack {
            ForEach(item.card.labelIDs.compactMap(store.label)) { Chip(text: $0.name, fill: Palette.fill($0.color)) }
            Spacer()
            Group {
                if item.card.trashedAt != nil {
                    IconButton(title: "Restore", icon: "arrow.uturn.backward") { store.restore(item.id) }
                    IconButton(title: "Delete forever", icon: "trash.slash") { store.purge([item.id]) }
                } else {
                    IconButton(title: item.card.archived ? "Unarchive" : "Archive", icon: "archivebox") { store.setArchived(item.id, !item.card.archived) }
                    IconButton(title: "Delete", icon: "trash") { store.trash(item.id) }
                }
            }.opacity(hovering ? 1 : 0)
        }.frame(height: 18)
    }
}

/// Built from past days each time. Ticking a task here finishes it on its own day.
struct BacklogView: View {
    let groups: [BacklogGroup]
    let open: (UUID) -> Void
    @Environment(DaykeepStore.self) private var store
    @State private var moving: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Backlog", systemImage: "tray.full").font(.title3.weight(.semibold))
                Spacer()
                Button("Move all to today") { store.move(groups.flatMap(\.tasks).map(\.id), to: store.today) }.buttonStyle(.borderless)
            }
            ForEach(groups) { group in
                Text(DayFormat.relative(group.day, today: store.today)).font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 2)
                ForEach(group.tasks) { row($0) }
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.raised, in: .rect(cornerRadius: 12)).overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.line.opacity(0.7)) }
    }

    private func row(_ task: TaskItem) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Checkbox(task: task) { store.toggle(task.id) }
            Circle().fill(Palette.dot(task.priority)).frame(width: 7, height: 7).accessibilityLabel("\(task.priority.name) priority")
            TaskText(text: task.text, issueBase: store.settings.issueBase).onTapGesture { open(task.cardID) }
            Text(DayFormat.age(days: task.originDay.days(until: store.today))).font(.caption).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Menu("Move", systemImage: "ellipsis") {
                Button("Move to Today") { store.move([task.id], to: store.today) }
                Button("Move to Tomorrow") { store.move([task.id], to: store.today.adding(days: 1)) }
                Button("Move to Next Week") { store.move([task.id], to: store.today.startOfWeek(firstDay: store.settings.weekStart).adding(days: 7)) }
                Button("Move to…") { moving = task.id }
                Divider()
                Button("Delete", role: .destructive) { store.deleteTask(task.id) }
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).labelStyle(.iconOnly).fixedSize()
                .popover(isPresented: Binding { moving == task.id } set: { if !$0 { moving = nil } }) { MovePicker(id: task.id) { moving = nil } }
        }
    }
}
