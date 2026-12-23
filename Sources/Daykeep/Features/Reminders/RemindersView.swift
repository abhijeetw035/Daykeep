import AppKit
import DaykeepDomain
import DaykeepServices
import SwiftUI

struct RemindersView: View {
    let open: (UUID) -> Void
    @Environment(DaykeepStore.self) private var store
    @Environment(AppContainer.self) private var container: AppContainer?
    @State private var tasks: [TaskItem] = []
    @State private var loaded = false
    @State private var access = NotificationAccess.allowed

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Reminders").font(.title2.weight(.semibold))
                if access == .denied { denied }
                if loaded, tasks.isEmpty { ContentUnavailableView("No reminders", systemImage: "bell", description: Text("Add a time to a task, such as “Call vendor at 4pm”.")).padding(.top, 50) }
                ForEach(days, id: \.day) { group in
                    SectionTitle(text: DayFormat.relative(group.day, today: store.today))
                    ForEach(group.tasks) { row($0) }
                }
            }.padding(24).frame(maxWidth: 760, alignment: .leading).frame(maxWidth: .infinity)
        }
        .task(id: store.revision) { tasks = await store.reminders(); loaded = true; if let container { access = await container.notifications.access() } }
    }

    private var days: [(day: LocalDate, tasks: [TaskItem])] {
        Dictionary(grouping: tasks) { LocalDate($0.remindAt!, calendar: store.clock.calendar) }.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }

    private var denied: some View {
        HStack {
            Label("macOS isn’t allowing notifications from Daykeep.", systemImage: "bell.slash")
            Spacer()
            Button("Open System Settings") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!) }
        }.padding(12).background(Palette.raised, in: .rect(cornerRadius: 10))
    }

    private func row(_ t: TaskItem) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Checkbox(task: t) { store.toggle(t.id) }
            Text(TimeOfDay(t.remindAt!, calendar: store.clock.calendar).short).monospacedDigit().frame(width: 70, alignment: .leading).foregroundStyle(t.remindAt! < store.clock.now ? Palette.high : Palette.soft)
            TaskText(text: t.text, issueBase: store.settings.issueBase).onTapGesture { open(t.cardID) }
            Spacer()
            IconButton(title: "Snooze 10 minutes", icon: "clock.arrow.circlepath") { store.setReminder(t.id, at: store.clock.now.addingTimeInterval(600)) }
            IconButton(title: "Remove reminder", icon: "bell.slash") { store.setReminder(t.id, at: nil) }
        }.padding(.vertical, 3)
    }
}

struct ReminderPicker: View {
    let task: TaskItem, day: LocalDate?
    let close: () -> Void
    @Environment(DaykeepStore.self) private var store
    @State private var date = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(choices, id: \.0) { name, date in Button { set(date) } label: { HStack { Text(name); Spacer(); Text(TimeOfDay(date, calendar: store.clock.calendar).short).foregroundStyle(Palette.soft) } }.buttonStyle(.plain) }
            Divider()
            DatePicker("At", selection: $date)
            HStack {
                if task.remindAt != nil { Button("Remove") { set(nil) } }
                Spacer()
                Button("Set") { set(date) }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(14).frame(width: 270)
        .onAppear { date = task.remindAt ?? choices[1].1 }
    }

    private var choices: [(String, Date)] {
        let now = store.clock.now, c = store.clock.calendar, evening = store.today.at(TimeOfDay(18)!, calendar: c)
        return [("In 30 minutes", now.addingTimeInterval(1800)), ("In 1 hour", now.addingTimeInterval(3600))] + (evening > now ? [("This evening", evening)] : []) + [("Tomorrow morning", store.today.adding(days: 1).at(TimeOfDay(9)!, calendar: c))]
    }

    private func set(_ d: Date?) { store.setReminder(task.id, at: d); close() }
}
