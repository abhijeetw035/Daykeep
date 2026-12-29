import DaykeepDomain
import DaykeepServices
import SwiftUI

struct CardEditor: View {
    let id: UUID
    let close: () -> Void
    @Environment(DaykeepStore.self) private var store
    @Environment(Navigator.self) private var nav
    @State private var item: CardWithTasks?
    @State private var title = ""
    @State private var note = ""
    @State private var showsDone = true
    @State private var dating = false
    @State private var date = Date()
    /// Where the next task is being typed: right after this one.
    @State private var adding: (after: UUID, step: Bool)?
    @FocusState private var focus: Bool

    var body: some View {
        OpenCard(id: id, fill: item.map { Palette.cardColor($0, today: store.today, byPriority: store.settings.colorsByPriority) } ?? .white, close: close) {
            if let item {
                HStack(alignment: .firstTextBaseline) {
                    TextField("Title", text: $title, prompt: Text(""), axis: .vertical).textFieldStyle(.plain).placeholder(item.card.day == nil ? "Title" : CardTitle.text(item.card, today: store.today), when: title.isEmpty, tone: item.card.day == nil ? AnyShapeStyle(Palette.soft) : AnyShapeStyle(TitleTone())).font(Heading.openCard).foregroundStyle(TitleTone()).focused($focus)
                    if let l = store.label(item.card.laneLabelID) { LabelTag(label: l) }
                    if let d = item.card.day, d == store.today || !item.card.title.isEmpty { Text(DayFormat.full(d, today: store.today)).note() }
                    IconButton(title: item.card.pinned ? "Unpin" : "Pin", icon: item.card.pinned ? "pin.fill" : "pin", size: 30) { store.setPinned(id, !item.card.pinned) }
                }
                TextField("Note", text: $note, prompt: Text(""), axis: .vertical).placeholder("Write a note…", when: note.isEmpty).textFieldStyle(.plain).lineLimit(1...14).lineSpacing(3)
                ScrollView { tasks(item).padding(.horizontal, 8) }.scrollBounceBehavior(.basedOnSize).padding(.horizontal, -8).frame(maxHeight: 460).fixedSize(horizontal: false, vertical: true)
                tags(item)
                EditorFooter(id: id, item: item).arrivesLate()
            } else { Color.clear.frame(height: 200) }
        }
        .task(id: store.revision) {
            await store.settled()
            guard let fresh = await store.card(id) else { if item != nil { close() }; return }
            show(fresh)
        }
        .onAppear { if let c = store.board.first(where: { $0.id == id }) { show(c) } } // there from the first moment, so the card can grow
        // Saved a moment after typing stops, and again on closing.
        .task(id: title + "\u{0}" + note) { try? await Task.sleep(for: .milliseconds(300)); if !Task.isCancelled { save() } }
        .onDisappear { save(); store.discardIfEmpty(id) }
    }

    private func show(_ fresh: CardWithTasks) {
        if item == nil { title = fresh.card.title; note = fresh.card.body; focus = nav.byKeyboard || fresh.card.day == nil && fresh.card.hasNoText && fresh.tasks.isEmpty }
        item = fresh
    }

    private func save() { if let c = item?.card, c.title != title || c.body != note { store.setText(id, title: title, body: note) } }

    @ViewBuilder private func tasks(_ item: CardWithTasks) -> some View {
        let tops = item.tasks.filter { t in t.parentID == nil || !item.tasks.contains { $0.id == t.parentID } }, done = tops.filter { !Ticking.shared.isOpen($0) }
        VStack(alignment: .leading, spacing: 0) {
            ForEach(tops.filter(Ticking.shared.isOpen)) { t in
                row(t, item)
                ForEach(item.tasks.filter { $0.parentID == t.id }) { row($0, item) }
            }
            NewTaskRow(prompt: "Add a task") { store.add($0, to: id) }.arrivesLate()
            if !done.isEmpty {
                Divider().overlay(Palette.cardLine).padding(.vertical, 4)
                DoneToggle(count: done.count, shown: $showsDone)
                if showsDone { ForEach(done) { row($0, item) } }
            }
        }
    }

    @ViewBuilder private func row(_ task: TaskItem, _ item: CardWithTasks) -> some View {
        TaskRow(task: task, day: item.card.day, lane: item.card.laneLabelID) { adding = (task.id, task.parentID != nil) }.id(task.id).draggable(task.id.uuidString).dropDestination(for: String.self) { ids, _ in
            guard let moved = ids.first.flatMap(UUID.init(uuidString:)), moved != task.id else { return false }
            store.reorder(moved, before: task.id)
            return true
        }
        if let a = adding, a.after == task.id {
            NewTaskRow(prompt: a.step ? "Next step" : "Next task", starts: true, indent: a.step, leave: { if adding?.after == a.after { adding = nil } }, toggleStep: { adding?.step.toggle() }) { adding = (store.insert($0, after: a.after, asStep: a.step), a.step) }.id("new-\(a.after)")
        }
    }

    @ViewBuilder private func tags(_ item: CardWithTasks) -> some View {
        let labels = item.card.labelIDs.compactMap(store.label)
        if !labels.isEmpty || item.card.day == nil {
            FlowLayout(spacing: 8, lineSpacing: 6) {
                if item.card.day == nil {
                    Button("No date") { date = store.clock.now; dating = true }.buttonStyle(RoomStyle(height: 26, side: 10)).note().background(Palette.hover, in: .capsule).help("Give this card a day")
                        .popover(isPresented: $dating) {
                            VStack(alignment: .trailing, spacing: 12) {
                                DatePicker("Day", selection: $date, displayedComponents: .date).datePickerStyle(.graphical).labelsHidden()
                                Button("Set") { save(); store.setDay(id, LocalDate(date, calendar: store.clock.calendar)); dating = false }.keyboardShortcut(.defaultAction).buttonStyle(PanelButton(kind: .main))
                            }.popoverSurface()
                        }
                }
                ForEach(labels) { LabelTag(label: $0).padding(.horizontal, 10).frame(height: 26).background(Palette.hover, in: .capsule) }
            }
        }
    }
}

/// Colour, labels, archive, delete and Close.
private struct EditorFooter: View {
    let id: UUID, item: CardWithTasks
    @Environment(DaykeepStore.self) private var store
    @Environment(Navigator.self) private var nav
    @Environment(\.leaveCard) private var leave
    @State private var coloring = false

    var body: some View {
        HStack(spacing: 4) {
            IconButton(title: "Colour", icon: "paintpalette", active: coloring) { coloring = true }.popover(isPresented: $coloring) {
                VStack(alignment: .leading, spacing: 12) {
                    ColorSwatches(selected: Palette.cardColor(item, today: store.today, byPriority: store.settings.colorsByPriority), dots: false) { store.setColor(id, $0) }
                    if item.card.color != nil { WordButton("Automatic") { store.setColor(id, nil) } }
                }.popoverSurface(padding: 18)
            }
            LabelMenu(selected: item.card.labelIDs, toggle: { store.toggleLabel($0, onCard: id) }, create: { nav.sheet = .label(.new) }).menuStyle(.button).buttonStyle(SpotStyle()).menuIndicator(.hidden).labelStyle(.iconOnly).foregroundStyle(Palette.soft).help("Labels")
            IconButton(title: item.card.archived ? "Put back on Board" : "Archive", icon: "archivebox") { store.setArchived(id, !item.card.archived); leave(false) }
            IconButton(title: "Delete", icon: "trash") { store.trash(id); leave(false) }
            if let busy = store.ai?.busy { ProgressView().controlSize(.small); Text(busy).note() }
            Spacer()
            WordButton("Close", strong: true) { leave(true) }
        }.padding(.leading, -8)
    }
}

/// A line to type a new task on. Return adds it and stays ready for the next.
struct NewTaskRow: View {
    let prompt: String
    var starts = false, indent = false
    var leave: () -> Void = {}
    /// Tab: this line becomes a step, or a task again.
    var toggleStep: (() -> Void)?
    let add: (String) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool
    @Environment(DaykeepStore.self) private var store

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "plus").foregroundStyle(Palette.soft).frame(width: 18, height: 20)
            VStack(alignment: .leading, spacing: 4) {
                TextField(prompt, text: $text, prompt: Text("")).placeholder(prompt, when: text.isEmpty).textFieldStyle(.plain).font(.system(size: indent ? 15 : 16)).focused($focused)
                    .onSubmit { if text.trimmingCharacters(in: .whitespaces).isEmpty { leave() } else { add(starts ? text : TemplateHint.chosen(text, store)); text = "" }; focused = true }
                    .onKeyPress(keys: [.tab], phases: .down) { press in
                        guard let toggleStep, press.modifiers.contains(.shift) == indent else { return .ignored }
                        toggleStep(); return .handled
                    }
                    .onExitCommand { if text.isEmpty { leave(); focused = false } else { text = "" } }
                if !starts, text.hasPrefix("/") { TemplateHint(text: text) { add("/\($0.command)"); text = "" } }
                else if !starts, !text.trimmingCharacters(in: .whitespaces).isEmpty { HintLine(input: store.parse(text)) }
            }
        }.padding(.vertical, 8).padding(.leading, indent ? 30 : 0)
            .onAppear { if starts { focused = true } }.onChange(of: focused) { if !focused, starts, text.isEmpty { leave() } }
    }
}

/// A task you can type in.
struct TaskRow: View {
    let task: TaskItem, day: LocalDate?
    var lane: UUID?
    let next: () -> Void
    @Environment(DaykeepStore.self) private var store
    @State private var text = ""
    @FocusState private var focused: Bool
    @State private var hovering = false
    @State private var popover: TaskPopover?

    /// The field holds the whole text only while it is being edited. Otherwise the issue number is on the line below.
    @State private var editing = false

    var body: some View {
        let active = hovering || focused || popover != nil, fresh = Ticking.shared.held[task.id] != nil, issue = IssueNumber.split(task.text).number, size: CGFloat = task.parentID == nil ? 16 : 15
        HStack(alignment: .top, spacing: 12) {
            Checkbox(task: task).padding(.top, 1)
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .top, spacing: 12) {
                    Group {
                        if task.done || fresh { StruckText(text: AttributedString(shown), done: true, fresh: fresh).fixedSize(horizontal: false, vertical: true) } // a field can't cross out its text
                        else {
                            TextField("Task", text: $text, axis: .vertical).textFieldStyle(.plain).focused($focused)
                                .onKeyPress(.return) { save(); next(); return .handled }
                                .onKeyPress(keys: [.tab], phases: .down) { press in
                                    guard press.modifiers.contains(.shift) == (task.parentID != nil) else { return .ignored }
                                    save(); store.setStep(task.id, task.parentID == nil); return .handled
                                }
                                .onChange(of: focused) { if focused { text = task.text; editing = true } else { finish() } }.onDisappear(perform: finish)
                        }
                    }.font(.system(size: size)).frame(maxWidth: .infinity, alignment: .leading)
                    if active { actions }
                    if task.priority != .mid || active, !task.done {
                        Button { store.setPriority(task.id, task.priority.next) } label: { PriorityDot(priority: task.priority).padding(4).contentShape(.rect) }.buttonStyle(.plain).padding(.top, 2).padding(.horizontal, -4)
                            .help("Priority: \(task.priority.name)\(task.priorityIsManual ? "" : " (automatic)"). Click to change")
                    }
                }
                if !task.done || fresh, !TaskDetails.isEmpty(task, lane: lane, steps: 0, issue: issue) { TaskDetails(task: task, day: day, lane: lane, issue: issue) }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 8).frame(minHeight: 40, alignment: .top).padding(.leading, task.parentID == nil ? 0 : 30)
        .background { if active { RoundedRectangle(cornerRadius: 8).fill(Palette.hover).padding(.horizontal, -8) } }
        .contentShape(.rect).onHover { hovering = $0 }.contextMenu { menu }
        .onChange(of: task.text, initial: true) { if !editing { text = shown } }
    }

    private var actions: some View {
        HStack(spacing: 0) {
            if !task.done, task.parentID == nil {
                IconButton(title: "Move to tomorrow", icon: "arrow.right", size: 28) { store.move([task.id], to: store.today.adding(days: 1)) }
                IconButton(title: task.remindAt == nil ? "Add a reminder" : "Change reminder", icon: "bell", size: 28) { popover = .reminder }
            }
            MoreMenu { menu }
        }.padding(.vertical, -5).popover(item: $popover) { TaskPopoverView(kind: $0, task: task, day: day) { popover = nil } }
    }

    private var menu: some View { TaskMenu(task: task, day: day, lane: lane, edit: { focused = true }) { popover = $0 } }
    private var shown: String { IssueNumber.split(task.text).text }
    private func save() { if editing, text != task.text { store.rename(task.id, text) } }
    private func finish() { save(); if editing { editing = false; text = IssueNumber.split(text).text } }
}
