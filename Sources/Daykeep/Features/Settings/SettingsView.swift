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
                    .padding(.top, 48).padding(.horizontal, 10).frame(width: 200).frame(maxHeight: .infinity).background(Palette.sidebar)
                Group {
                    switch tab {
                    case .general: GeneralSettings(); case .notifications: NotificationSettings(); case .labels: LabelSettings(); case .templates: TemplateSettings(); case .automation: AutomationSettings()
                    case .ai: AISettings(); case .shortcuts: ShortcutSettings(); case .data: DataSettings(); case .about: AboutSettings()
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(Palette.settings).daykeepText().environment(\.rowHeight, 44).environment(\.inSettings, true).environment(store).ignoresSafeArea()
            .frame(width: 860, height: 572).background(BareTitleBar()).toolbarBackground(.hidden, for: .windowToolbar) // 600 with the 28 of the title bar
        }
    }
}

private struct SettingsTab: View {
    let tab: SettingsView.Tab, selected: Bool
    let action: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) { Image(systemName: tab.icon).frame(width: 20); Text(tab.rawValue).fontWeight(selected ? .semibold : .regular); Spacer() }.foregroundStyle(selected ? Palette.onSelected : Palette.ink).padding(.horizontal, 14).frame(minHeight: 36)
                .background(selected ? Palette.selected : hovering ? Palette.hover : .clear, in: .capsule).contentShape(.capsule)
        }.buttonStyle(.plain).onHover { hovering = $0 }.accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Settings windows get a title bar from macOS. This lets the page reach the top, around the three buttons.
private struct BareTitleBar: NSViewRepresentable {
    final class Finder: NSView {
        private var watch: NSKeyValueObservation?
        override func viewDidMoveToWindow() {
            guard let w = window else { return watch = nil }
            clear(w)
            // SwiftUI sets the title bar up again after this, and when the title changes.
            watch = w.observe(\.titlebarAppearsTransparent) { [weak self] w, _ in MainActor.assumeIsolated { if !w.titlebarAppearsTransparent { self?.clear(w) } } }
            Task { [weak self, weak w] in try? await Task.sleep(for: .milliseconds(50)); if let w { self?.clear(w) } }
        }
        private func clear(_ w: NSWindow) {
            if !w.styleMask.contains(.fullSizeContentView) { w.styleMask.insert(.fullSizeContentView) }
            if !w.titlebarAppearsTransparent { w.titlebarAppearsTransparent = true }
            w.titleVisibility = .hidden; w.titlebarSeparatorStyle = .none
        }
    }
    func makeNSView(context: Context) -> NSView { Finder() }
    func updateNSView(_: NSView, context: Context) {}
}

struct SettingsPage<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) { Text(title).font(Heading.settings).accessibilityAddTraits(.isHeader); content }
                .padding(EdgeInsets(top: 22, leading: 28, bottom: 28, trailing: 28)).frame(maxWidth: .infinity, alignment: .topLeading)
        }.scrollBounceBehavior(.basedOnSize)
    }
}

/// A few words under a group.
struct GroupNote: View {
    let text: String
    var danger = false
    init(_ text: String, danger: Bool = false) { self.text = text; self.danger = danger }
    var body: some View { Text(text).font(.system(size: 13)).foregroundStyle(danger ? Palette.danger : Palette.soft).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 2).padding(.top, -6) }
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
            RowGroup {
                GroupRow("Theme") { PopUp(title: "Theme", selection: store.setting(\.theme), options: AppSettings.Theme.allCases.map { ($0, $0.title) }) }
                GroupRow("Start the week on") { PopUp(title: "Start the week on", selection: store.setting(\.weekStart), options: [.monday, .sunday, .saturday].map { ($0, $0.long) }) }
                GroupSwitch("Open Daykeep at login", problem ?? "", isOn: Binding { atLogin } set: { on in
                    do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }; problem = nil } catch { problem = error.localizedDescription }
                    atLogin = SMAppService.mainApp.status == .enabled
                })
                GroupSwitch("Colour cards by priority", "Pink for high, yellow for mid, blue for low. Cards you coloured yourself stay as they are.", isOn: store.setting(\.colorsByPriority))
                GroupRow("Issue link", "Turns #482 in a task into a link to this address") {
                    TextField("Issue link", text: store.setting(\.issueBase), prompt: Text("")).textFieldStyle(.plain).placeholder("https://github.com/you/repo/issues/", when: store.settings.issueBase.isEmpty).focused($focused).softField(280)
                }
            }
            RowGroup {
                GroupSwitch("Show Standup on the Board", isOn: store.setting(\.showsStandup))
                GroupRow("Standup time") { TimeField(title: "Standup time", time: store.setting(\.standupAt)) }
                GroupSwitch("Say how long things took", "In Standup and Review, for tasks you used the timer on", isOn: store.setting(\.showsTime))
            }
        }
    }
}

struct NotificationSettings: View {
    @Environment(DaykeepStore.self) private var store
    @Environment(AppContainer.self) private var container: AppContainer?

    var body: some View {
        let denied = container?.reminders?.access == .denied, on = store.settings.notifications
        SettingsPage(title: "Notifications") {
            if on, denied { NotificationsOff() }
            RowGroup {
                GroupSwitch("Reminders and summaries", denied ? "macOS isn’t allowing notifications from Daykeep" : "", isOn: store.setting(\.notifications))
                GroupRow("Sound") { PopUp(title: "Sound", selection: Binding { store.settings.sound } set: { new in store.updateSettings { $0.sound = new }; new.play() }, options: ReminderSound.allCases.map { ($0, $0.title) }) }.disabled(!on)
                GroupSwitch("Ring again", "Reminders you ignore ring again after 10, 20 and 30 minutes", isOn: store.setting(\.ringAgain)).disabled(!on)
            }
            RowGroup {
                GroupSwitch("Morning summary", "What’s planned and what’s left over", isOn: store.setting(\.morningOn))
                if store.settings.morningOn { GroupRow("Morning summary at") { TimeField(title: "Morning summary at", time: store.setting(\.morningAt)) } }
                GroupSwitch("Evening summary", "What’s done and what isn’t", isOn: store.setting(\.eveningOn))
                if store.settings.eveningOn { GroupRow("Evening summary at") { TimeField(title: "Evening summary at", time: store.setting(\.eveningAt)) } }
                GroupRow("Summaries on") { WeekdayMenu(days: store.settings.summaryDays.sorted()) { d in store.updateSettings { $0.summaryDays = Set(d) } } }
            }.disabled(!on)
            RowGroup {
                GroupRow("Weekly review", "Offers to go through what’s left over and plan the week") { PopUp(title: "Weekly review", selection: store.setting(\.reviewDay), options: [(nil, "Don’t offer")] + [Weekday.friday, .saturday, .sunday, .monday].map { ($0, $0.long) }) }
                if store.settings.reviewDay != nil { GroupRow("Weekly review at") { TimeField(title: "Weekly review at", time: store.setting(\.reviewAt)) } }
            }.disabled(!on)
        }
    }
}

struct AutomationSettings: View {
    @Environment(DaykeepStore.self) private var store

    var body: some View {
        SettingsPage(title: "Automation") {
            RowGroup {
                GroupRow("Archive finished days") { PopUp(title: "Archive finished days", selection: store.setting(\.archiveAfterDays), options: [(1, "After 1 day"), (3, "After 3 days"), (7, "After a week"), (14, "After 2 weeks"), (0, "Never")]) }
                GroupRow("Delete old finished days", "They move from Archive to Trash") { KeepMenu(archive: true, worded: false) }
                GroupRow("Empty Trash") { KeepMenu(archive: false, worded: false) }
            }
            RowGroup {
                GroupSwitch("Raise the priority of tasks that wait", "At least mid after 2 days, high after 4", isOn: store.setting(\.escalate))
                GroupSwitch("Set priority from the words in a task", isOn: store.setting(\.autoPriority))
                if store.settings.autoPriority {
                    GroupRow("High priority words") { WordsField(title: "High priority words", words: store.setting(\.keywords.high)).frame(width: 340) }
                    GroupRow("Low priority words") { WordsField(title: "Low priority words", words: store.setting(\.keywords.low)).frame(width: 340) }
                }
            }
            if store.settings.autoPriority, store.settings.keywords != .standard { Button("Use the original words") { store.updateSettings { $0.keywords = .standard } }.buttonStyle(PanelButton()) }
        }
    }
}

struct ShortcutSettings: View {
    @Environment(DaykeepStore.self) private var store
    @Environment(AppContainer.self) private var container
    @State private var problem: (row: String, text: String)?

    var body: some View {
        SettingsPage(title: "Shortcuts") {
            RowGroup {
                GroupSwitch("Quick add, from any app", isOn: Binding { store.settings.quickAdd != nil } set: { on in store.updateSettings { $0.quickAdd = on ? .quickAdd : nil } })
                if let key = store.settings.quickAdd {
                    GroupRow("Quick add shortcut", note("quickAdd") ?? (container.hotkeyTaken ? "Another app already uses \(key.name). Choose a different one." : "")) {
                        ShortcutButton(key: key) { new in
                            if let used = AppAction.allCases.first(where: { $0.hotkey(store.settings)?.name == new.name }) { problem = ("quickAdd", "\(new.name) is already “\(used.title)”.") } else { problem = nil; store.updateSettings { $0.quickAdd = new } }
                        } clear: { store.updateSettings { $0.quickAdd = nil } }
                    }
                }
            }
            RowGroup {
                ForEach(AppAction.allCases) { a in
                    GroupRow(a.title, note(a.rawValue) ?? "") {
                        HStack(spacing: 10) {
                            if store.settings.shortcuts[a.rawValue] != nil { WordButton("Reset") { reset(a) } }
                            ShortcutButton(key: a.hotkey(store.settings)) { new in
                                if let why = a.problem(with: new, store.settings) { problem = (a.rawValue, why) } else { set(a, new) }
                            } clear: { set(a, Hotkey(keyCode: 0, modifiers: 0, key: "")) }
                        }
                    }
                }
            }
            GroupNote("Click a shortcut, then press the new keys. Delete removes it, Esc cancels.")
        }
    }

    private func note(_ row: String) -> String? { problem?.row == row ? problem?.text : nil }
    private func set(_ a: AppAction, _ key: Hotkey) { problem = nil; store.updateSettings { $0.shortcuts[a.rawValue] = key.name == a.standard?.name ? nil : key } }
    /// The usual keys may have been given to something else since.
    private func reset(_ a: AppAction) { if let k = a.standard, let why = a.problem(with: k, store.settings) { problem = (a.rawValue, why) } else { problem = nil; store.updateSettings { $0.shortcuts[a.rawValue] = nil } } }
}

/// Shows a shortcut. Click it and press new keys to change it.
struct ShortcutButton: View {
    let key: Hotkey?
    let set: (Hotkey) -> Void, clear: () -> Void
    @State private var recording: Any?

    var body: some View {
Button { recording == nil ? start() : stop() } label: {
            HStack(spacing: 5) {
                if recording != nil { cap("Press keys…") } else if let key { ForEach(key.caps, id: \.self) { cap($0) } } else { cap("None").foregroundStyle(Palette.soft) }
            }.contentShape(.rect)
        }.buttonStyle(.plain).accessibilityLabel("Change shortcut, now \(key?.name ?? "none")").onDisappear(perform: stop)
    }

    private func cap(_ s: String) -> some View { Text(s).font(.system(size: 14)).padding(.horizontal, 8).frame(minWidth: 26, minHeight: 24).background(Palette.control, in: .rect(cornerRadius: 6)) }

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
            RowGroup {
                GroupRow("Back up now", "Last backup: \(container.lastBackup.map { DayFormat.scheduled($0, today: store.today, calendar: store.clock.calendar) } ?? "none yet")") { Button("Back up") { Task { await container.backUp(tell: true) } }.buttonStyle(PanelButton()) }
                GroupRow("Backups", "One for each of the last 7 days and 8 weeks") { Button("Show in Finder") { container.showBackups() }.buttonStyle(PanelButton()) }
                GroupRow("Restore a backup", "Puts everything back as it was then") {
                    Menu { ForEach(container.backupFiles()) { f in Button(f.isWeekly ? "Week of \(DayFormat.day(f.day, today: store.today))" : DayFormat.scheduled(f.saved, today: store.today, calendar: store.clock.calendar)) { restoring = f } } } label: { Text("Choose…").padding(.horizontal, 13).frame(minHeight: 26).background(Palette.control, in: .rect(cornerRadius: 7)) }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                }
            }
            RowGroup {
                GroupRow("Export as a spreadsheet", "Every task as a row, for Numbers, Excel or Google Sheets") { Button("Export…") { container.exportSpreadsheet() }.buttonStyle(PanelButton()) }
                GroupRow("Export everything", "One file with all your cards, labels, templates and settings") { Button("Export…") { container.exportFile() }.buttonStyle(PanelButton()) }
                GroupRow("Import", "Adds what’s missing and never replaces what you have. It also reads backups.") { Button("Import…") { container.importFile() }.buttonStyle(PanelButton()) }
                if container.oldData != nil { GroupRow("Data from version 1") { Button("Import again") { container.importOldData() }.buttonStyle(PanelButton()) } }
            }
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
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96).accessibilityHidden(true)
                Text("Daykeep").font(Heading.font(32, bold: true))
                Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development")").foregroundStyle(Palette.soft)
            }.frame(maxWidth: .infinity).padding(.vertical, 18)
            RowGroup {
                GroupRow("Help") { Button("Open") { openWindow(id: "help") }.buttonStyle(PanelButton()) }
                GroupRow("What’s new") { Button("Read") { NSWorkspace.shared.open(Self.repo.appending(path: "releases")) }.buttonStyle(PanelButton()) }
                GroupRow("Source code") { Button("Show") { NSWorkspace.shared.open(Self.repo) }.buttonStyle(PanelButton()) }
                GroupRow("Licences", "Bricolage Grotesque, SIL Open Font Licence") { Button("Show") { if let f = Heading.folder { NSWorkspace.shared.open(f.appending(path: "OFL.txt")) } }.buttonStyle(PanelButton()) }
            }
        }
    }
}
