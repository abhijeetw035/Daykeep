import DaykeepDomain
import DaykeepServices
import SwiftUI

/// Tags under a task.
struct TaskChips: View {
    let task: TaskItem, day: LocalDate?
    /// The card's own label, which its tasks don't repeat.
    var lane: UUID?
    @Environment(DaykeepStore.self) private var store

    static func isEmpty(_ t: TaskItem, lane: UUID? = nil) -> Bool { t.done || (t.remindAt == nil && t.ruleID == nil && !t.blocker && t.labelIDs.allSatisfy { $0 == lane }) }

    var body: some View {
        FlowLayout {
            if let r = task.remindAt { Chip(text: DayFormat.moment(r, today: store.today, calendar: store.clock.calendar), icon: r < store.clock.now ? "bell.badge" : "bell") }
            if task.ruleID != nil { Chip(text: "Repeats", icon: "repeat") }
            if task.blocker { Chip(text: "Blocker", icon: "flag.fill") }
            ForEach(task.labelIDs.filter { $0 != lane }.compactMap(store.label)) { Chip(text: $0.name, fill: Palette.fill($0.color)) }
        }
    }
}

struct CardTitle: View {
    let card: Card, today: LocalDate
    @Environment(DaykeepStore.self) private var store

    static func text(_ c: Card, today: LocalDate) -> String { c.title.isEmpty ? c.day.map { DayFormat.relative($0, today: today) } ?? "" : c.title }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(Self.text(card, today: today)).font(.title3.weight(.semibold))
            if let l = store.label(card.laneLabelID) { Chip(text: l.name, fill: Palette.fill(l.color)) }
            else if card.day == today, card.title.isEmpty { Text(DayFormat.day(today, today: today)).font(.callout).foregroundStyle(Palette.soft) }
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
                if item.card.trashedAt == nil, hovering || item.card.pinned { IconButton(title: item.card.pinned ? "Unpin" : "Pin", icon: item.card.pinned ? "pin.fill" : "pin", active: item.card.pinned) { store.setPinned(item.id, !item.card.pinned) } }
            }
            if !item.card.body.isEmpty { Text(item.card.body).lineLimit(10).font(.callout) }
            ForEach(item.open.prefix(Self.shown)) { task in
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Checkbox(task: task) { store.toggle(task.id) }
                    VStack(alignment: .leading, spacing: 3) {
                        TaskText(text: task.text, issueBase: store.settings.issueBase)
                        if !TaskChips.isEmpty(task, lane: item.card.laneLabelID) { TaskChips(task: task, day: item.card.day, lane: item.card.laneLabelID) }
                    }
                }.padding(.leading, task.parentID == nil ? 0 : 18).transition(.row)
            }
            if item.open.count > Self.shown { Text("+\(item.open.count - Self.shown) more").font(.caption).foregroundStyle(Palette.soft) }
            if !item.done.isEmpty { completed }
            footer
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.fill(item), in: .rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.line.opacity(0.7)) }
        .shadow(color: .black.opacity(hovering ? 0.18 : 0), radius: 6, y: 2)
        .motion(hovering)
        .contentShape(.rect(cornerRadius: 12))
        .onHover { hovering = $0 }
        .onTapGesture(perform: open)
        .accessibilityElement(children: .contain).accessibilityLabel(CardTitle.text(item.card, today: store.today))
        .accessibilityAction(named: "Open", open)
        .accessibilityActions { actions }
        .contextMenu {
            if item.card.trashedAt == nil { Button("Open", action: open); Button(item.card.pinned ? "Unpin" : "Pin") { store.setPinned(item.id, !item.card.pinned) } }
            actions
        }
    }

    /// The same actions on hover, on right-click and for VoiceOver.
    @ViewBuilder private var actions: some View {
        if item.card.trashedAt != nil {
            Button("Restore", systemImage: "arrow.uturn.backward") { store.restore(item.id) }.help("Restore")
            Button("Delete Forever", systemImage: "trash.slash") { store.purge([item.id]) }.help("Delete forever")
        } else {
            Button(item.card.archived ? "Unarchive" : "Archive", systemImage: "archivebox") { store.setArchived(item.id, !item.card.archived) }.help(item.card.archived ? "Unarchive" : "Archive")
            Button("Delete", systemImage: "trash") { store.trash(item.id) }.help("Delete")
        }
    }

    @ViewBuilder private var completed: some View {
        Divider()
        Text("\(item.done.count) completed").font(.caption).foregroundStyle(Palette.soft)
        ForEach(item.done.prefix(item.open.isEmpty ? 4 : 2)) { task in
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Checkbox(task: task) { store.toggle(task.id) }
                Text(task.text).strikethrough().foregroundStyle(Palette.soft).help(DayFormat.completed(task.doneAt!, today: store.today, calendar: store.clock.calendar))
            }
        }
    }

    private var footer: some View {
        HStack {
            ForEach(item.card.labelIDs.compactMap(store.label)) { Chip(text: $0.name, fill: Palette.fill($0.color)) }
            Spacer()
            if hovering { actions.labelStyle(.iconOnly).buttonStyle(.borderless) } // made only when needed: each control costs memory
        }.frame(height: 18)
    }
}

/// Built from past days each time. Ticking a task here finishes it on its own day.
struct BacklogView: View {
    let groups: [BacklogGroup]
    let open: (UUID) -> Void
    @Environment(DaykeepStore.self) private var store
    @State private var showsAll = false
    private static let limit = 15

    /// The most recent days, up to about fifteen tasks.
    private var shown: [BacklogGroup] {
        if showsAll { return groups }
        var count = 0
        return Array(groups.prefix { g in defer { count += g.tasks.count }; return count < Self.limit })
    }
    private var hidden: Int { groups.dropFirst(shown.count).reduce(0) { $0 + $1.tasks.count } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Backlog", systemImage: "tray.full").font(.title3.weight(.semibold))
                Spacer()
                Button("Move all to today") { store.move(groups.flatMap(\.tasks).map(\.id), to: store.today) }.buttonStyle(.borderless)
            }
            ForEach(shown) { group in
                Text(DayFormat.relative(group.day, today: store.today)).font(.caption.weight(.semibold)).foregroundStyle(Palette.soft).padding(.top, 2)
                ForEach(group.tasks) { t in BacklogRow(task: t) { open(t.cardID) } }
            }
            if hidden > 0 || showsAll { Button(showsAll ? "Show less" : "Show \(hidden) more") { showsAll.toggle() }.buttonStyle(.borderless) }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.raised, in: .rect(cornerRadius: 12)).overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.line.opacity(0.7)) }
    }
}

struct BacklogRow: View {
    let task: TaskItem
    let open: () -> Void
    @Environment(DaykeepStore.self) private var store
    @State private var hovering = false
    @State private var moving = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Checkbox(task: task) { store.toggle(task.id) }
            Circle().fill(Palette.dot(task.priority)).frame(width: 7, height: 7).accessibilityLabel("\(task.priority.name) priority")
            TaskText(text: task.text, issueBase: store.settings.issueBase).onTapGesture(perform: open)
            Text(DayFormat.age(days: task.originDay.days(until: store.today))).font(.caption).foregroundStyle(Palette.soft)
            Spacer(minLength: 0)
            if hovering {
                Button("Today") { store.move([task.id], to: store.today) }.help("Move to today")
                Menu("Move", systemImage: "ellipsis") { choices }.menuStyle(.borderlessButton).menuIndicator(.hidden).labelStyle(.iconOnly).fixedSize()
            }
        }
        .buttonStyle(.borderless).frame(minHeight: 20).contentShape(.rect).onHover { hovering = $0 }
        .contextMenu { choices }.accessibilityElement(children: .contain).accessibilityActions { choices }
        .popover(isPresented: $moving) { MovePicker(id: task.id) { moving = false } }
    }

    @ViewBuilder private var choices: some View {
        Button("Move to Today") { store.move([task.id], to: store.today) }
        Button("Move to Tomorrow") { store.move([task.id], to: store.today.adding(days: 1)) }
        Button("Move to Next Week") { store.move([task.id], to: store.today.startOfWeek(firstDay: store.settings.weekStart).adding(days: 7)) }
        Button("Move to…") { moving = true }
        Divider()
        Button("Delete", role: .destructive) { store.deleteTask(task.id) }
    }
}
