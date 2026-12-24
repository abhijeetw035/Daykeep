import AppKit
import DaykeepDomain
import DaykeepServices
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case general = "General", notifications = "Notifications", labels = "Labels", automation = "Automation", ai = "AI", shortcuts = "Shortcuts", data = "Data", about = "About"
        var id: Self { self }
        var icon: String {
            switch self { case .general: "slider.horizontal.3"; case .notifications: "bell"; case .labels: "tag"; case .automation: "bolt"; case .ai: "sparkle"; case .shortcuts: "keyboard"; case .data: "cylinder.split.1x2"; case .about: "info.circle" }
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
                    case .general: GeneralSettings(); case .notifications: NotificationSettings(); case .labels: LabelSettings(); case .automation: AutomationSettings()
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
                SettingToggle("Morning summary", "What’s planned and what’s left over", isOn: store.setting(\.morningOn))
                if store.settings.morningOn { SettingRow("Morning summary at", line: false) { TimePicker(title: "Morning summary at", time: store.setting(\.morningAt)).labelsHidden() } }
                SettingToggle("Evening summary", "What’s done and what isn’t", isOn: store.setting(\.eveningOn))
                if store.settings.eveningOn { SettingRow("Evening summary at", line: false) { TimePicker(title: "Evening summary at", time: store.setting(\.eveningAt)).labelsHidden() } }
                SettingRow("Summaries on") { WeekdayPicker(days: store.settings.summaryDays) { d in store.updateSettings { $0.summaryDays = d } } }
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
            SettingRow("Delete archived cards") { Picker("Delete archived cards", selection: store.setting(\.deleteAfterYears)) { Text("Never").tag(0); ForEach([1, 2, 5], id: \.self) { Text($0 == 1 ? "After a year" : "After \($0) years").tag($0) } }.labelsHidden() }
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
    @State private var recording: Any?

    var body: some View {
        SettingsPage(title: "Shortcuts") {
            SettingToggle("Quick add, from any app", isOn: Binding { store.settings.quickAdd != nil } set: { on in store.updateSettings { $0.quickAdd = on ? .quickAdd : nil } })
            if let key = store.settings.quickAdd {
                SettingRow("Quick add shortcut", container.hotkeyTaken ? "Another app already uses \(key.name). Choose a different one." : "Click it, then press the new keys", line: false) { Button(recording == nil ? key.name : "Press the new shortcut…") { recording == nil ? start() : stop() }.buttonStyle(BoxButton()) }
            }
            ForEach([("New task", "⌘N"), ("New card", "⇧⌘N"), ("Search", "⌘F"), ("Focus", "⇧⌘F"), ("Brain dump", "⇧⌘D"), ("Copy standup", "⇧⌘C"), ("Board, Week, Scheduled, Review, Archive", "⌘1 to ⌘5"), ("Previous or next week", "⌘← ⌘→"), ("Undo", "⌘Z"), ("Hide the sidebar", "⌃⌘S")], id: \.0) { name, keys in
                HStack { Text(name); Spacer(); Text(keys).padding(.horizontal, 9).padding(.vertical, 3).overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.outline) } }.frame(minHeight: 40).overlay(alignment: .top) { Palette.line.frame(height: 1) }.accessibilityElement(children: .combine)
            }
        }.onDisappear(perform: stop)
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
        SettingsPage(title: "Data") {
            SettingRow("Back up now", "Last backup: \(container.lastBackup.map { DayFormat.scheduled($0, today: store.today, calendar: store.clock.calendar) } ?? "none yet")") { Button("Back up") { Task { await container.backUp(tell: true) } }.buttonStyle(BoxButton()) }
            SettingRow("Backups", "Daykeep keeps one for each of the last 8 weeks") { Button("Show in Finder") { container.showBackups() }.buttonStyle(BoxButton()) }
            SettingRow("Export everything", "One file with all your cards, labels and settings") { Button("Export…") { container.exportFile() }.buttonStyle(BoxButton()) }
            SettingRow("Import", "Adds what’s missing and never replaces what you have. It also reads backups.") { Button("Import…") { container.importFile() }.buttonStyle(BoxButton()) }
            if container.oldData != nil { SettingRow("Data from version 1") { Button("Import again") { container.importOldData() }.buttonStyle(BoxButton()) } }
        }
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
