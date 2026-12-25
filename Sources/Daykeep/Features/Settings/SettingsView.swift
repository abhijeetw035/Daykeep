import AppKit
import DaykeepDomain
import DaykeepServices
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case general = "General", notifications = "Notifications", labels = "Labels", templates = "Templates", automation = "Automation", ai = "AI", shortcuts = "Shortcuts", data = "Data", about = "About"
        var id: Self { self }
        var icon: String {
            switch self { case .general: "slider.horizontal.3"; case .notifications: "bell"; case .labels: "tag"; case .templates: "list.bullet.rectangle"; case .automation: "bolt"; case .ai: "sparkle"; case .shortcuts: "keyboard"; case .data: "cylinder.split.1x2"; case .about: "info.circle" }
        }
    }

    @Environment(AppContainer.self) private var container
    @State var tab = Tab.general

    var body: some View {
        if let store = container.store {
            HStack(spacing: 0) {
                VStack(spacing: 2) { ForEach(Tab.allCases) { t in SettingsTab(tab: t, selected: t == tab) { tab = t } }; Spacer() }
                    .padding(.top, 14).padding(.horizontal, 10).frame(width: 200).frame(maxHeight: .infinity).background(Palette.sidebar)
                Group {
                    switch tab {
                    case .general: GeneralSettings(); case .notifications: NotificationSettings(); case .labels: LabelSettings(); case .templates: TemplateSettings(); case .automation: AutomationSettings()
                    case .ai: AISettings(); case .shortcuts: ShortcutSettings(); case .data: DataSettings(); case .about: AboutSettings()
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .frame(width: 860, height: 600).background(Palette.background).daykeepText().environment(store)
        }
    }
}

private struct SettingsTab: View {
    let tab: SettingsView.Tab, selected: Bool
    let action: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) { Image(systemName: tab.icon).frame(width: 20); Text(tab.rawValue).fontWeight(selected ? .semibold : .regular); Spacer() }.padding(.horizontal, 14).frame(minHeight: 36)
                .background(selected ? Palette.selected : hovering ? Palette.hover : .clear, in: .capsule).contentShape(.capsule)
        }.buttonStyle(.plain).onHover { hovering = $0 }.accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct SettingsPage<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 0) { Text(title).font(Heading.settings).padding(.bottom, 14).accessibilityAddTraits(.isHeader); content }.padding(EdgeInsets(top: 24, leading: 28, bottom: 28, trailing: 28)).frame(maxWidth: .infinity, alignment: .topLeading) }
            .scrollBounceBehavior(.basedOnSize)
    }
}

/// A name, a few words about it, and a control on the right.
struct SettingRow<Control: View>: View {
    let title: String, note: String, line: Bool
    @ViewBuilder let control: Control
    init(_ title: String, _ note: String = "", line: Bool = true, @ViewBuilder control: () -> Control) { self.title = title; self.note = note; self.line = line; self.control = control() }

    var body: some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 1) { if !title.isEmpty { Text(title) }; if !note.isEmpty { Text(note).note().fixedSize(horizontal: false, vertical: true) } }.frame(maxWidth: .infinity, alignment: .leading)
            control.fixedSize()
        }.padding(.vertical, 8).frame(minHeight: 50).overlay(alignment: .top) { if line { Palette.line.frame(height: 1) } }
    }
}

struct SettingToggle: View {
    let title: String, note: String
    @Binding var isOn: Bool
    init(_ title: String, _ note: String = "", isOn: Binding<Bool>) { self.title = title; self.note = note; _isOn = isOn }
    var body: some View { SettingRow(title, note) { Toggle(title, isOn: $isOn).toggleStyle(.switch).labelsHidden() } }
}

extension DaykeepStore {
    /// A setting as something a control can change.
    func setting<T>(_ key: WritableKeyPath<AppSettings, T> & Sendable) -> Binding<T> { Binding { self.settings[keyPath: key] } set: { v in self.updateSettings { $0[keyPath: key] = v } } }
}

struct GeneralSettings: View {
    @Environment(DaykeepStore.self) private var store
    @State private var atLogin = SMAppService.mainApp.status == .enabled
    @State private var problem: String?
    @FocusState private var focused: Bool

    var body: some View {
        SettingsPage(title: "General") {
            SettingRow("Theme") { Picker("Theme", selection: store.setting(\.theme)) { ForEach(AppSettings.Theme.allCases, id: \.self) { Text($0.title).tag($0) } }.labelsHidden() }
            SettingRow("Start the week on") { Picker("Start the week on", selection: store.setting(\.weekStart)) { ForEach([Weekday.monday, .sunday, .saturday], id: \.self) { Text($0.long).tag($0) } }.labelsHidden() }
            SettingToggle("Open Daykeep at login", problem ?? "", isOn: Binding { atLogin } set: { on in
                do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }; problem = nil } catch { problem = error.localizedDescription }
                atLogin = SMAppService.mainApp.status == .enabled
            })
            SettingToggle("Show Standup on the Board", isOn: store.setting(\.showsStandup))
            SettingRow("Standup time", "Shown on the Standup card") { TimePicker(title: "Standup time", time: store.setting(\.standupAt)).labelsHidden() }
            SettingToggle("Say how long things took", "In Standup and Review, for tasks you used the timer on", isOn: store.setting(\.showsTime))
            SettingToggle("Colour cards by priority", "Pink for high, yellow for mid, blue for low. Cards you coloured yourself stay as they are.", isOn: store.setting(\.colorsByPriority))
            SettingRow("Issue link", "Turns #482 in a task into a link to this address") {
                TextField("Issue link", text: store.setting(\.issueBase), prompt: Text(verbatim: "https://github.com/you/repo/issues/").foregroundStyle(Palette.soft)).focused($focused).modifier(FieldBox(focused: focused, height: 34, radius: 7)).frame(width: 300)
            }
        }
    }
}

struct NotificationSettings: View {
    @Environment(DaykeepStore.self) private var store
    @Environment(AppContainer.self) private var container: AppContainer?

    var body: some View {
        let denied = container?.reminders?.access == .denied
        SettingsPage(title: "Notifications") {
            if store.settings.notifications, denied { NotificationsOff().padding(.bottom, 16) }
            SettingToggle("Reminders and summaries", denied ? "macOS isn’t allowing notifications from Daykeep" : "", isOn: store.setting(\.notifications))
            Group {
                SettingRow("Sound") {
                    Picker("Sound", selection: Binding { store.settings.sound } set: { new in store.updateSettings { $0.sound = new }; new.play() }) { ForEach(ReminderSound.allCases, id: \.self) { Text($0.title).tag($0) } }.labelsHidden()
                }
                SettingToggle("Ring again", "Reminders you ignore ring again after 10, 20 and 30 minutes", isOn: store.setting(\.ringAgain))
                SettingToggle("Morning summary", "What’s planned and what’s left over", isOn: store.setting(\.morningOn))
                if store.settings.morningOn { SettingRow("Morning summary at", line: false) { TimePicker(title: "Morning summary at", time: store.setting(\.morningAt)).labelsHidden() } }
                SettingToggle("Evening summary", "What’s done and what isn’t", isOn: store.setting(\.eveningOn))
                if store.settings.eveningOn { SettingRow("Evening summary at", line: false) { TimePicker(title: "Evening summary at", time: store.setting(\.eveningAt)).labelsHidden() } }
                SettingRow("Summaries on") { WeekdayPicker(days: store.settings.summaryDays) { d in store.updateSettings { $0.summaryDays = d } } }
                SettingRow("Weekly review", "Go through what’s left over and plan the week") { Picker("Weekly review", selection: store.setting(\.reviewDay)) { Text("Don’t offer").tag(Weekday?.none); ForEach([5, 6, 0, 1].compactMap(Weekday.init(rawValue:)), id: \.self) { Text($0.long).tag(Optional($0)) } }.labelsHidden() }
                if store.settings.reviewDay != nil { SettingRow("Weekly review at", line: false) { TimePicker(title: "Weekly review at", time: store.setting(\.reviewAt)).labelsHidden() } }
            }.disabled(!store.settings.notifications)
        }
    }
}

struct AutomationSettings: View {
    @Environment(DaykeepStore.self) private var store

    var body: some View {
        SettingsPage(title: "Automation") {
            SettingRow("Archive finished days") {
                Picker("Archive finished days", selection: store.setting(\.archiveAfterDays)) { Text("After 1 day").tag(1); Text("After 3 days").tag(3); Text("After a week").tag(7); Text("After 2 weeks").tag(14); Text("Never").tag(0) }.labelsHidden()
            }
            SettingRow("Delete old finished days", "They move from Archive to Trash") { KeepMenu(archive: true, worded: false) }
            SettingRow("Delete cards in Trash") { KeepMenu(archive: false, worded: false) }
            SettingToggle("Raise the priority of tasks that wait", isOn: store.setting(\.escalate))
            SettingToggle("Set priority from the words in a task", isOn: store.setting(\.autoPriority))
            if store.settings.autoPriority {
                SettingRow("High priority words", line: false) { WordsField(title: "High priority words", words: store.setting(\.keywords.high)).frame(width: 340) }
                SettingRow("Low priority words", line: false) { WordsField(title: "Low priority words", words: store.setting(\.keywords.low)).frame(width: 340) }
                SettingRow("", line: false) { Button("Use the original words") { store.updateSettings { $0.keywords = .standard } }.buttonStyle(BoxButton()).disabled(store.settings.keywords == .standard) }
            }
        }
    }
}

struct ShortcutSettings: View {
    @Environment(DaykeepStore.self) private var store
    @Environment(AppContainer.self) private var container
    @State private var problem: (row: String, text: String)?

    var body: some View {
        SettingsPage(title: "Shortcuts") {
            Text("Click a shortcut, then press the new keys. Delete removes it, Esc cancels.").foregroundStyle(Palette.soft).padding(.bottom, 14)
            SettingToggle("Quick add, from any app", isOn: Binding { store.settings.quickAdd != nil } set: { on in store.updateSettings { $0.quickAdd = on ? .quickAdd : nil } })
            if let key = store.settings.quickAdd {
                SettingRow("Quick add shortcut", note("quickAdd") ?? (container.hotkeyTaken ? "Another app already uses \(key.name). Choose a different one." : ""), line: false) {
                    ShortcutButton(name: key.name) { new in
                        if let used = AppAction.allCases.first(where: { $0.hotkey(store.settings)?.name == new.name }) { problem = ("quickAdd", "\(new.name) is already “\(used.title)”.") } else { problem = nil; store.updateSettings { $0.quickAdd = new } }
                    } clear: { store.updateSettings { $0.quickAdd = nil } }
                }
            }
            ForEach(AppAction.allCases) { a in
                SettingRow(a.title, note(a.rawValue) ?? "") {
                    HStack(spacing: 10) {
                        if store.settings.shortcuts[a.rawValue] != nil { WordButton("Reset") { reset(a) } }
                        ShortcutButton(name: a.hotkey(store.settings)?.name ?? "None") { new in
                            if let why = a.problem(with: new, store.settings) { problem = (a.rawValue, why) } else { set(a, new) }
                        } clear: { set(a, Hotkey(keyCode: 0, modifiers: 0, key: "")) }
                    }
                }
            }
            SettingRow("Undo and redo") { Text("⌘Z, ⇧⌘Z").foregroundStyle(Palette.soft) }
        }
    }

    private func note(_ row: String) -> String? { problem?.row == row ? problem?.text : nil }
    private func set(_ a: AppAction, _ key: Hotkey) { problem = nil; store.updateSettings { $0.shortcuts[a.rawValue] = key.name == a.standard?.name ? nil : key } }
    /// The usual keys may have been given to something else since.
    private func reset(_ a: AppAction) { if let k = a.standard, let why = a.problem(with: k, store.settings) { problem = (a.rawValue, why) } else { problem = nil; store.updateSettings { $0.shortcuts[a.rawValue] = nil } } }
}

/// Shows a shortcut. Click it and press new keys to change it.
struct ShortcutButton: View {
    let name: String
    let set: (Hotkey) -> Void, clear: () -> Void
    @State private var recording: Any?

    var body: some View {
        Button(recording == nil ? name : "Press keys…") { recording == nil ? start() : stop() }.buttonStyle(BoxButton()).foregroundStyle(name == "None" ? Palette.soft : Palette.ink).accessibilityLabel("Change shortcut, now \(name)").onDisappear(perform: stop)
    }

    private func start() {
        recording = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let key = Hotkey(event), plain = key.modifiers == 0
            if plain, event.keyCode == 53 { stop() } else if plain, [51, 117].contains(event.keyCode) { stop(); clear() } else if key.isUsable { stop(); set(key) } else { NSSound.beep() }
            return nil
        }
    }

    private func stop() { if let recording { NSEvent.removeMonitor(recording) }; recording = nil }
}

extension ReminderSound {
    @MainActor func play() {
        if self == .standard { NSSound.beep() }
        else if let file, let url = Bundle.main.url(forResource: file, withExtension: nil) { NSSound(contentsOf: url, byReference: true)?.play() }
    }
}

struct DataSettings: View {
    @State private var restoring: BackupFile?
    @Environment(DaykeepStore.self) private var store
    @Environment(AppContainer.self) private var container

    var body: some View {
        SettingsPage(title: "Data") {
            SettingRow("Back up now", "Last backup: \(container.lastBackup.map { DayFormat.scheduled($0, today: store.today, calendar: store.clock.calendar) } ?? "none yet")") { Button("Back up") { Task { await container.backUp(tell: true) } }.buttonStyle(BoxButton()) }
            SettingRow("Backups", "One for each of the last 7 days and 8 weeks") { Button("Show in Finder") { container.showBackups() }.buttonStyle(BoxButton()) }
            SettingRow("Restore a backup", "Puts everything back as it was then") {
                Menu("Choose…") { ForEach(container.backupFiles()) { f in Button(f.isWeekly ? "Week of \(DayFormat.day(f.day, today: store.today))" : DayFormat.scheduled(f.saved, today: store.today, calendar: store.clock.calendar)) { restoring = f } } }.menuStyle(.button).buttonStyle(BoxButton()).menuIndicator(.hidden)
            }
            SettingRow("Export as a spreadsheet", "Every task as a row, for Numbers, Excel or Google Sheets") { Button("Export…") { container.exportSpreadsheet() }.buttonStyle(BoxButton()) }
            SettingRow("Export everything", "One file with all your cards, labels, templates and settings") { Button("Export…") { container.exportFile() }.buttonStyle(BoxButton()) }
            SettingRow("Import", "Adds what’s missing and never replaces what you have. It also reads backups.") { Button("Import…") { container.importFile() }.buttonStyle(BoxButton()) }
            if container.oldData != nil { SettingRow("Data from version 1") { Button("Import again") { container.importOldData() }.buttonStyle(BoxButton()) } }
        }
        .alert("Go back to the backup from \(restoring.map { DayFormat.scheduled($0.saved, today: store.today, calendar: store.clock.calendar) } ?? "")?", isPresented: Binding { restoring != nil } set: { if !$0 { restoring = nil } }, presenting: restoring) { f in
            Button("Restore") { Task { await container.restore(f) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in Text("Anything you changed since then goes away. ⌘Z brings it back, and a copy of what you have now is saved in the Backups folder.") }
    }
}

struct AboutSettings: View {
    private static let repo = URL(string: "https://github.com/abhijeetw035/Daykeep")!
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        SettingsPage(title: "About") {
            VStack(spacing: 6) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 84, height: 84)
                Text("Daykeep").font(Heading.font(32, bold: true))
                Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development")").foregroundStyle(Palette.soft)
            }.frame(maxWidth: .infinity).padding(.vertical, 24)
            SettingRow("Help") { Button("Open") { openWindow(id: "help") }.buttonStyle(BoxButton()) }
            SettingRow("What’s new") { Link("Read", destination: Self.repo.appending(path: "releases")).buttonStyle(BoxButton()) }
            SettingRow("Source code") { Link("Show", destination: Self.repo).buttonStyle(BoxButton()) }
            SettingRow("Heading font", "Bricolage Grotesque, SIL Open Font Licence") { Button("Licence") { if let f = Heading.folder { NSWorkspace.shared.open(f.appending(path: "OFL.txt")) } }.buttonStyle(BoxButton()) }
        }
    }
}
