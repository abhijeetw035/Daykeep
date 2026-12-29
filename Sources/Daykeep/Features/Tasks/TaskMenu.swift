import DaykeepDomain
import DaykeepServices
import SwiftUI

/// Small windows a task's menu can open next to the task.
enum TaskPopover: String, Identifiable { case reminder, day, rule, issue, step, time; var id: Self { self } }

/// Everything you can do with a task. The same on right-click, behind More, and for VoiceOver.
struct TaskMenu: View {
    let task: TaskItem, day: LocalDate?
    var lane: UUID?
    let edit: () -> Void
    let show: (TaskPopover) -> Void
    @Environment(DaykeepStore.self) private var store

    var body: some View {
        Button("Edit", action: edit)
        Divider()
        if !task.done {
            Picker("Priority", selection: Binding { task.priority } set: { store.setPriority(task.id, $0) }) { ForEach(Priority.allCases.reversed(), id: \.self) { p in Label { Text(p.name.capitalized) } icon: { Image(nsImage: Palette.dotImage(p)) }.tag(p) } }.pickerStyle(.menu)
            Menu("Reminder") {
                ForEach(ReminderChoice.all(store, short: false)) { c in Button(c.label) { store.setReminder(task.id, at: c.date) } }
                Button("Pick a date and time…") { show(.reminder) }
                if task.remindAt != nil { Divider(); Button("Remove reminder") { store.setReminder(task.id, at: nil) } }
            }
            Menu("Repeat") {
                let rule = store.rules.first { $0.id == task.ruleID }
                Toggle("Never", isOn: Binding { rule == nil } set: { _ in if let rule { store.deleteRule(rule.id) } })
                ForEach(Rule.Frequency.common(for: day ?? store.today), id: \.title) { f in Toggle(f.title, isOn: Binding { rule?.frequency == f } set: { _ in store.repeatTask(task.id, f) }) }
                Button("Custom…") { show(.rule) }
            }
            LabelMenu(selected: task.labelIDs, toggle: { store.toggleLabel($0, on: task.id) }, add: { store.addLabel($0, to: task.id) })
            Menu("Move to") { moves }
            Divider()
            Button(task.blocker ? "Mark as not blocked" : "Mark as blocked") { store.setBlocker(task.id, !task.blocker) }
            Button("Link to an issue…") { show(.issue) }
            if task.parentID == nil {
                Button("Add a step…") { show(.step) }
                if store.ai?.isOn == true { Button("Break into steps with AI") { Task { await store.breakIntoSteps(task.id) } } }
            }
            Divider()
            if store.running?.taskID == task.id { Button("Stop timer") { store.stopTimer() } } else { Button("Start timer") { store.startTimer(task.id) } }
            if !store.entries(task.id).isEmpty { Button("Edit time…") { show(.time) } }
            Button(task.parentID == nil ? "Make it a step" : "Make it a task") { store.setStep(task.id, task.parentID == nil) }
            if store.settings.showsStandup, store.isWork(task) { let out = store.isLeftOut(task); Button(out ? "Put back in Standup" : "Leave out of Standup") { store.leaveOut(task, !out) } }
        }
        Menu("Info") { ForEach(info, id: \.self) { Text($0) } }
        Divider()
        Button("Delete", role: .destructive) { store.deleteTask(task.id) }
    }

    private var info: [String] {
        func at(_ d: Date) -> String { DayFormat.scheduled(d, today: store.today, calendar: store.clock.calendar) }
        return (task.doneAt.map { ["Finished: \(at($0))"] } ?? []) + ["Added: \(at(task.createdAt))", "First planned for: \(DayFormat.relative(task.originDay, today: store.today))"] + (store.spent(task.id) >= 60 ? ["Time spent: \(TimeSpent.exact(store.spent(task.id)))"] : [])
    }

    @ViewBuilder private var moves: some View {
        if day != store.today { Button("Today") { store.move([task.id], to: store.today) } }
        Button("Tomorrow") { store.move([task.id], to: store.today.adding(days: 1)) }
        Button("Next week") { store.move([task.id], to: store.today.startOfWeek(firstDay: store.settings.weekStart).adding(days: 7)) }
        Button("Pick a day…") { show(.day) }
        Divider()
        // The other cards of the same day, one for each label that has its own.
        if lane != nil { Button("General") { store.moveToLane(task.id, nil) } }
        ForEach(store.labels.filter { $0.hasLane && $0.id != lane }) { l in Button("\(l.title) card") { store.moveToLane(task.id, l.id) } }
        ForEach(store.board.filter { $0.card.day == nil && $0.id != task.cardID && !$0.card.title.isEmpty }.prefix(8)) { c in Button(c.card.title) { store.moveToCard(task.id, c.id) } }
        Button("New card") { store.moveToCard(task.id, nil) }
    }
}

struct ReminderChoice: Identifiable {
    let name: String, date: Date, clock: String?
    var id: String { name }
    var label: String { clock.map { "\(name), \($0)" } ?? name }

    /// `short` adds the ten minutes used for snoozing.
    @MainActor static func all(_ store: DaykeepStore, short: Bool) -> [ReminderChoice] {
        let now = store.clock.now, c = store.clock.calendar, evening = store.today.at(TimeOfDay(18)!, calendar: c), morning = store.today.adding(days: 1).at(TimeOfDay(9)!, calendar: c)
        return (short ? [ReminderChoice(name: "10 minutes", date: now.addingTimeInterval(600), clock: nil), ReminderChoice(name: "1 hour", date: now.addingTimeInterval(3600), clock: nil)] : [ReminderChoice(name: "In 1 hour", date: now.addingTimeInterval(3600), clock: nil)])
            + (evening > now ? [ReminderChoice(name: "This evening", date: evening, clock: "6:00 pm")] : []) + [ReminderChoice(name: "Tomorrow", date: morning, clock: "9:00 am")]
    }
}

struct TaskPopoverView: View {
    let kind: TaskPopover, task: TaskItem, day: LocalDate?
    let close: () -> Void
    @Environment(DaykeepStore.self) private var store
    @State private var date = Date()
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        Group {
            switch kind {
            case .reminder:
                form("Remind me", ok: "Set", { store.setReminder(task.id, at: date) }) { RowGroup { GroupRow("When") { DateField(title: "At", date: $date) } } }
            case .day:
                form("Move to", ok: "Move", { store.move([task.id], to: LocalDate(date, calendar: store.clock.calendar)) }) { DatePicker("Move to", selection: $date, displayedComponents: .date).datePickerStyle(.graphical).labelsHidden() }
            case .issue:
                form("Issue number", ok: "Link", { store.rename(task.id, IssueNumber.set(text.filter(\.isNumber).isEmpty ? nil : text.filter(\.isNumber), in: task.text)) }) {
                    RowGroup { GroupRow("Issue") { TextField("Issue number", text: $text, prompt: Text("")).textFieldStyle(.plain).placeholder("482", when: text.isEmpty).focused($focused).softField(120) } }
                    if store.settings.issueBase.isEmpty { Text("Set the address in Settings › General to make it a link.").font(.system(size: 13)).foregroundStyle(Palette.soft).fixedSize(horizontal: false, vertical: true) }
                }
            case .step:
                form("New step", ok: "Add", { store.insert(text, after: task.id, asStep: true) }) { RowGroup { TextField("Step", text: $text, prompt: Text(""), axis: .vertical).textFieldStyle(.plain).placeholder("What’s the step?", when: text.isEmpty).focused($focused).padding(.vertical, 8).modifier(RowLine()) } }
            case .time: TimeEditor(task: task, close: close)
            case .rule:
                RuleEditor(rule: store.rules.first { $0.id == task.ruleID } ?? Rule(text: task.text, frequency: .weekly([(day ?? store.today).weekday]), time: task.remindAt.map { TimeOfDay($0, calendar: store.clock.calendar) }, start: store.today), isNew: task.ruleID == nil, save: { r in
                    if task.ruleID == nil { store.repeatTask(task.id, r.frequency, time: r.time) } else { store.saveRule(r) }
                }, close: close)
            }
        }
        .onAppear {
            date = task.remindAt ?? store.clock.now.addingTimeInterval(3600); text = kind == .issue ? IssueNumber.split(task.text).number ?? "" : ""; focused = true
        }
    }

    private func form(_ title: String, ok: String, _ run: @escaping () -> Void, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).fontWeight(.semibold)
            content()
            HStack(spacing: 8) { Spacer(); Button("Cancel", action: close).keyboardShortcut(.cancelAction).buttonStyle(PanelButton()); Button(ok) { run(); close() }.keyboardShortcut(.defaultAction).buttonStyle(PanelButton(kind: .main)) }
        }.popoverSurface(width: 300)
    }
}
