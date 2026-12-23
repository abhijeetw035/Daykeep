import DaykeepDomain
import DaykeepServices
import SwiftUI

struct CardEditor: View {
    let id: UUID
    let close: () -> Void
    @Environment(DaykeepStore.self) private var store
    @State private var item: CardWithTasks?
    @State private var title = ""
    @State private var note = ""
    @State private var showsDone = false
    @FocusState private var focus: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let item {
                HStack {
                    TextField(item.card.day == nil ? "Title" : CardTitle.text(item.card, today: store.today), text: $title).textFieldStyle(.plain).font(.title2.weight(.semibold)).focused($focus)
                    IconButton(title: item.card.pinned ? "Unpin" : "Pin", icon: item.card.pinned ? "pin.fill" : "pin", active: item.card.pinned) { store.setPinned(id, !item.card.pinned) }
                }
                if let l = store.label(item.card.laneLabelID) { Chip(text: l.name, fill: Palette.fill(l.color)) }
                if let d = item.card.day, !item.card.title.isEmpty { Text(DayFormat.relative(d, today: store.today)).font(.callout).foregroundStyle(Palette.soft) }
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(item.open) { row($0) }
                        HStack(alignment: .firstTextBaseline) { Image(systemName: "plus").foregroundStyle(Palette.soft); AddField(prompt: "Add a task") { store.add($0, to: id) } }.padding(.vertical, 6)
                        TextField("Note", text: $note, axis: .vertical).textFieldStyle(.plain).lineLimit(1...14).padding(.vertical, 4)
                        if !item.done.isEmpty {
                            DisclosureGroup("\(item.done.count) completed", isExpanded: $showsDone) { VStack(alignment: .leading, spacing: 4) { ForEach(item.done) { row($0) } } }.foregroundStyle(Palette.soft)
                        }
                    }
                }.frame(minHeight: 180)
                footer(item)
            }
        }
        .padding(18).frame(width: 560).frame(minHeight: 340, maxHeight: 640)
        .background(item.map(Palette.fill) ?? Palette.background)
        .task(id: store.revision) {
            await store.settled()
            guard let fresh = await store.card(id) else { if item != nil { close() }; return }
            if item == nil { title = fresh.card.title; note = fresh.card.body; focus = fresh.card.day == nil && fresh.card.hasNoText }
            item = fresh
        }
        // Saved a moment after typing stops, and again on closing.
        .task(id: title + "\u{0}" + note) { try? await Task.sleep(for: .milliseconds(300)); if !Task.isCancelled { save() } }
        .onDisappear { save(); store.discardIfEmpty(id) }
    }

    private func save() { if let c = item?.card, c.title != title || c.body != note { store.setText(id, title: title, body: note) } }

    private func row(_ task: TaskItem) -> some View {
        TaskRow(task: task, day: item?.card.day, lane: item?.card.laneLabelID).id(task.id).draggable(task.id.uuidString).dropDestination(for: String.self) { ids, _ in
            guard let moved = ids.first.flatMap(UUID.init(uuidString:)), moved != task.id else { return false }
            store.reorder(moved, before: task.id)
            return true
        }
    }

    private func footer(_ item: CardWithTasks) -> some View {
        HStack(spacing: 12) {
            Menu("Card colour", systemImage: "paintpalette") {
                Button("Automatic (by priority)") { store.setColor(id, nil) }
                ForEach(CardColor.allCases, id: \.self) { c in Button(c.rawValue.capitalized) { store.setColor(id, c) } }
            }.menuStyle(.borderlessButton).labelStyle(.iconOnly).fixedSize()
            LabelMenu(selected: item.card.labelIDs, toggle: { store.toggleLabel($0, onCard: id) }).menuStyle(.borderlessButton).labelStyle(.iconOnly).fixedSize()
            IconButton(title: item.card.archived ? "Unarchive" : "Archive", icon: "archivebox") { store.setArchived(id, !item.card.archived); close() }
            IconButton(title: "Delete", icon: "trash") { store.trash(id); close() }
            if let busy = store.ai?.busy { ProgressView().controlSize(.small); Text(busy).font(.caption).foregroundStyle(Palette.soft) }
            Spacer()
            Button("Close", action: close).keyboardShortcut(.cancelAction)
        }
    }
}

struct TaskRow: View {
    let task: TaskItem, day: LocalDate?
    var lane: UUID?
    @Environment(DaykeepStore.self) private var store
    @State private var text = ""
    @FocusState private var focused: Bool
    @State private var picking = false
    @State private var moving = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Checkbox(task: task) { store.toggle(task.id) }
            VStack(alignment: .leading, spacing: 3) {
                TextField("Task", text: $text, axis: .vertical).textFieldStyle(.plain).strikethrough(task.done).foregroundStyle(task.done ? Palette.soft : Color.primary).focused($focused)
                    .onSubmit(save).onChange(of: focused) { if !focused { save() } }.onDisappear(perform: save)
                if let done = task.doneAt { Text(DayFormat.completed(done, today: store.today, calendar: store.clock.calendar)).font(.caption).foregroundStyle(Palette.soft) }
                else if !TaskChips.isEmpty(task, lane: lane) { TaskChips(task: task, day: day, lane: lane) }
            }
            if !task.done {
                Button { store.setPriority(task.id, task.priority.next) } label: { Circle().fill(Palette.dot(task.priority)).frame(width: 11, height: 11).padding(4) }.buttonStyle(.plain)
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4.5 }
                    .help("Priority: \(task.priority.name)\(task.priorityIsManual ? "" : " (auto)"). Click to change").accessibilityLabel("Priority \(task.priority.name)")
            }
            Menu("More", systemImage: "ellipsis") {
                if !task.done {
                    Button(task.blocker ? "Not a Blocker" : "Mark as Blocker") { store.setBlocker(task.id, !task.blocker) }
                    Button(task.remindAt == nil ? "Remind Me…" : "Change Reminder…") { picking = true }
                    RepeatMenu(task: task, day: day ?? store.today)
                    Divider()
                    Button("Move to Today") { store.move([task.id], to: store.today) }.disabled(day == store.today)
                    Button("Move to Tomorrow") { store.move([task.id], to: store.today.adding(days: 1)) }
                    Button("Move to…") { moving = true }
                    LaneMenu(task: task, lane: lane)
                    if store.ai?.isOn == true, task.parentID == nil { Button("Break Into Steps") { Task { await store.breakIntoSteps(task.id) } } }
                    LabelMenu(selected: task.labelIDs, toggle: { store.toggleLabel($0, on: task.id) }, add: { store.addLabel($0, to: task.id) })
                    Divider()
                }
                Button("Delete", role: .destructive) { store.deleteTask(task.id) }
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).labelStyle(.iconOnly).fixedSize()
                .popover(isPresented: $picking) { ReminderPicker(task: task, day: day) { picking = false } }
                .popover(isPresented: $moving) { MovePicker(id: task.id) { moving = false } }
        }
        .padding(.leading, task.parentID == nil ? 0 : 20).padding(.vertical, 3)
        .onChange(of: task.text, initial: true) { if !focused { text = task.text } }
    }

    private func save() { if !text.isEmpty || focused, text != task.text { store.rename(task.id, text) } }
}
