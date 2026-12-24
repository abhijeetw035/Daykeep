import AppKit
import DaykeepDomain
import DaykeepServices
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Environment(AppContainer.self) private var container

    var body: some View {
        if let store = container.store {
            TabView {
                GeneralSettings().tabItem { Label("General", systemImage: "gearshape") }
                NotificationSettings().tabItem { Label("Notifications", systemImage: "bell") }
                LabelSettings().tabItem { Label("Labels", systemImage: "tag") }
                AutomationSettings().tabItem { Label("Automation", systemImage: "wand.and.stars") }
                AISettings().tabItem { Label("AI", systemImage: "sparkles") }
                ShortcutSettings().tabItem { Label("Shortcuts", systemImage: "keyboard") }
                DataSettings().tabItem { Label("Data", systemImage: "externaldrive") }
                AboutSettings().tabItem { Label("About", systemImage: "info.circle") }
            }.environment(store).frame(width: 600)
        }
    }
}

extension DaykeepStore {
    /// A setting as something a control can change.
    func setting<T>(_ key: WritableKeyPath<AppSettings, T> & Sendable) -> Binding<T> { Binding { self.settings[keyPath: key] } set: { v in self.updateSettings { $0[keyPath: key] = v } } }
}

struct GeneralSettings: View {
    @Environment(DaykeepStore.self) private var store
    @State private var atLogin = SMAppService.mainApp.status == .enabled
    @State private var problem: String?

    var body: some View {
        Form {
            Picker("Appearance", selection: store.setting(\.theme)) { ForEach(AppSettings.Theme.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) } }
            Picker("Week starts on", selection: store.setting(\.weekStart)) { ForEach([Weekday.sunday, .monday, .saturday], id: \.self) { Text($0.long).tag($0) } }
            Toggle("Narrow weekends on the week page", isOn: store.setting(\.compactWeekends))
            Toggle("Open at login", isOn: Binding { atLogin } set: { on in
                do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }; problem = nil } catch { problem = error.localizedDescription }
                atLogin = SMAppService.mainApp.status == .enabled
            })
            if let problem { Text(problem).font(.caption).foregroundStyle(Palette.high) }
            TextField("Issue link", text: store.setting(\.issueBase), prompt: Text(verbatim: "https://github.com/you/repo/issues/"))
            Text("Turns #1771 in a task into a link to this address.").font(.caption).foregroundStyle(Palette.soft)
        }.formStyle(.grouped)
    }
}

struct NotificationSettings: View {
    @Environment(DaykeepStore.self) private var store
    @Environment(AppContainer.self) private var container: AppContainer?

    var body: some View {
        Form {
            if store.settings.notifications, container?.reminders?.access == .denied { NotificationsOff() }
            Toggle("Allow reminders and summaries", isOn: store.setting(\.notifications))
            Section("Summaries") {
                Toggle("Morning", isOn: store.setting(\.morningOn))
                if store.settings.morningOn { TimePicker(title: "At", time: store.setting(\.morningAt)) }
                Toggle("Evening", isOn: store.setting(\.eveningOn))
                if store.settings.eveningOn { TimePicker(title: "At", time: store.setting(\.eveningAt)) }
                LabeledContent("On") {
                    HStack(spacing: 4) {
                        ForEach([1, 2, 3, 4, 5, 6, 0].compactMap(Weekday.init(rawValue:)), id: \.self) { d in
                            Toggle(d.short, isOn: Binding { store.settings.summaryDays.contains(d) } set: { on in store.updateSettings { if on { $0.summaryDays.insert(d) } else { $0.summaryDays.remove(d) } } }).toggleStyle(.button)
                        }
                    }
                }
            }.disabled(!store.settings.notifications)
        }.formStyle(.grouped)
    }
}

struct AutomationSettings: View {
    @Environment(DaykeepStore.self) private var store

    var body: some View {
        Form {
            Toggle("Set priority from the words in a task", isOn: store.setting(\.autoPriority))
            if store.settings.autoPriority {
                Section("Words that set the priority") {
                    WordsField(title: "High", words: store.setting(\.keywords.high))
                    WordsField(title: "Low", words: store.setting(\.keywords.low))
                    Button("Use the original words") { store.updateSettings { $0.keywords = .standard } }.disabled(store.settings.keywords == .standard)
                }
            }
            Toggle("Raise the priority of tasks that wait", isOn: store.setting(\.escalate))
            Picker("Archive finished cards", selection: store.setting(\.archiveAfterDays)) {
                Text("After 1 day").tag(1); Text("After 3 days").tag(3); Text("After a week").tag(7); Text("After 2 weeks").tag(14); Text("Never").tag(0)
            }
            Picker("Delete archived cards", selection: store.setting(\.deleteAfterYears)) { Text("Never").tag(0); ForEach([1, 2, 5], id: \.self) { Text($0 == 1 ? "After a year" : "After \($0) years").tag($0) } }
        }.formStyle(.grouped)
    }
}

struct ShortcutSettings: View {
    @Environment(DaykeepStore.self) private var store
    @Environment(AppContainer.self) private var container
    @State private var recording: Any?

    var body: some View {
        Form {
            Toggle("Quick add from any app", isOn: Binding { store.settings.quickAdd != nil } set: { on in store.updateSettings { $0.quickAdd = on ? .quickAdd : nil } })
            if let key = store.settings.quickAdd {
                LabeledContent("Shortcut") { Button(recording == nil ? key.name : "Press the new shortcut…") { recording == nil ? start() : stop() } }
                if container.hotkeyTaken { Text("Another app already uses \(key.name). Choose a different one.").font(.caption).foregroundStyle(Palette.high) }
            }
        }.formStyle(.grouped).onDisappear(perform: stop)
    }

    private func start() {
        recording = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { stop(); return nil } // Esc
            let flags: [(NSEvent.ModifierFlags, Int)] = [(.command, Hotkey.command), (.shift, Hotkey.shift), (.option, Hotkey.option), (.control, Hotkey.control)]
            let named = [49: "Space", 36: "Return", 48: "Tab", 123: "←", 124: "→", 125: "↓", 126: "↑"][Int(event.keyCode)]
            let key = Hotkey(keyCode: Int(event.keyCode), modifiers: flags.reduce(0) { event.modifierFlags.contains($1.0) ? $0 | $1.1 : $0 }, key: named ?? event.charactersIgnoringModifiers?.uppercased() ?? "")
            if key.isUsable { store.updateSettings { $0.quickAdd = key }; stop() } else { NSSound.beep() }
            return nil
        }
    }

    private func stop() { if let recording { NSEvent.removeMonitor(recording) }; recording = nil }
}

struct DataSettings: View {
    @Environment(DaykeepStore.self) private var store
    @Environment(AppContainer.self) private var container

    var body: some View {
        Form {
            Section("Backups") {
                LabeledContent("Last backup", value: container.lastBackup.map { DayFormat.moment($0, today: store.today, calendar: store.clock.calendar) } ?? "None yet")
                Text("Daykeep keeps one for each of the last 8 weeks.").font(.caption).foregroundStyle(Palette.soft)
                HStack { Button("Back Up Now") { Task { await container.backUp(tell: true) } }; Button("Show in Finder") { container.showBackups() } }
            }
            Section("Move data") {
                HStack { Button("Import…") { container.importFile() }; Button("Export…") { container.exportFile() }; if container.oldData != nil { Button("Import Version 1 Again") { container.importOldData() } } }
                Text("Import adds what’s missing and never replaces what you have. It also reads version 1 backups.").font(.caption).foregroundStyle(Palette.soft)
            }
        }.formStyle(.grouped)
    }
}

struct AboutSettings: View {
    private static let repo = URL(string: "https://github.com/abhijeetw035/Daykeep")!
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 84, height: 84)
            Text("Daykeep").font(.title2.weight(.semibold))
            Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development")").foregroundStyle(Palette.soft)
            HStack(spacing: 16) {
                Button("Help") { openWindow(id: "help") }
                Link("What’s new", destination: Self.repo.appending(path: "releases"))
                Link("Source code", destination: Self.repo)
            }.buttonStyle(.link).padding(.top, 6)
        }.padding(30).frame(maxWidth: .infinity)
    }
}
