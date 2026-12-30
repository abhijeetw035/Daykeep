import AppKit
import DaykeepDomain
import DaykeepServices
import Observation
import os
import UniformTypeIdentifiers

/// Creates everything and wires it together. Nothing else in the app builds a service.
@MainActor @Observable final class AppContainer {
    private(set) var store: DaykeepStore?
    private(set) var failure: String?
    /// The data is there but can't be read.
    private(set) var unreadable: DataStore.Unreadable?
    private(set) var notifications: any Notifying = NoNotifications()
    private(set) var hotkeyTaken = false
    private(set) var lastBackup: Date?
    let navigator = Navigator(saved: Saved.defaults)
    @ObservationIgnored private static let log = Logger(subsystem: "com.daykeep.app", category: "launch")
    /// Brings the main window forward, opening it if it was closed.
    @ObservationIgnored var showWindow: () -> Void = {}
    @ObservationIgnored var showSettings: () -> Void = {}
    @ObservationIgnored var sleptAt: Date?
    @ObservationIgnored private(set) var reminders: ReminderService?
    @ObservationIgnored private var repository: SQLiteRepository?
    @ObservationIgnored private var backups: BackupService?
    @ObservationIgnored private var statusItem: StatusItemController?
    @ObservationIgnored private var panel: QuickAddPanel?
    @ObservationIgnored private lazy var hotkey = HotkeyService { [weak self] in self?.quickAdd() }

    func tryAgain(recovering: Bool = false) async { unreadable = nil; await open(recovering: recovering) }

    func open(_ paths: AppPaths = .standard, recovering: Bool = false) async {
        guard store == nil, failure == nil, unreadable == nil else { return }
        do {
            let (repository, events) = try await recovering ? DataStore.recover(paths) : DataStore.open(paths), store = DaykeepStore(repository: repository)
            self.repository = repository
            let backups = BackupService(folder: paths.backups)
            self.backups = backups; lastBackup = backups.lastBackup
            connectNotifications()
            let reminders = ReminderService(store: store, center: notifications)
            self.reminders = reminders
            store.start(); await store.settled()
            await reminders.catchUp()
            store.ai = AIController(store: store, secrets: MovedKey(Keychain(app: Bundle.main.bundleIdentifier ?? "com.daykeep.app"), from: paths.support))
            applyLook(store) // before the first frame, in case the small copy was out of date
            self.store = store
            Self.log.notice("Ready \(Self.sinceLaunch, privacy: .public) ms after launch")
            statusItem = StatusItemController(container: self)
            applySettings()
            if let e = events.last { store.notice = Notice(text: Self.describe(e), canUndo: false) }
        } catch let e as DataStore.Unreadable { unreadable = e } catch { failure = DaykeepStore.explain(error) }
    }

    /// Milliseconds since macOS started this process.
    private static var sinceLaunch: Int {
        var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride, mib = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0 else { return -1 }
        let t = info.kp_proc.p_starttime
        return Int((Date().timeIntervalSince1970 - Double(t.tv_sec) - Double(t.tv_usec) / 1e6) * 1000)
    }

    private func connectNotifications() {
        // `swift run` has no app bundle, which macOS notifications need. A run on test data must not touch the real queue.
        guard Bundle.main.bundleIdentifier != nil, !AppPaths.isOverridden else { return }
        let center = UserNotificationsAdapter()
        center.onAction = { [weak self] id, action in
            if action == .open { self?.showWindow(); if id.hasPrefix("review:") { self?.navigator.editing = nil; self?.navigator.sheet = .weekly } }
            Task { await self?.reminders?.handle(id, action) }
        }
        notifications = center
    }

    /// Applies the settings that reach outside the views, now and whenever they change.
    private func applySettings() {
        guard let store else { return }
        let (theme, dark, key) = withObservationTracking { (store.settings.theme, store.settings.darkTheme, store.settings.quickAdd) } onChange: { [weak self] in Task { @MainActor in self?.applySettings() } }
        _ = (theme, dark); applyLook(store)
        if !AppPaths.isTestCopy { hotkeyTaken = !hotkey.register(key) } // the shortcut stays with the real one
    }

    private func applyLook(_ store: DaykeepStore) {
        let theme = store.settings.theme, dark = store.settings.darkTheme
        let look: NSAppearance? = theme == .system ? nil : NSAppearance(named: theme == .dark ? .darkAqua : .aqua)
        if look?.name != NSApp.appearance?.name || DarkChoice.shared.theme != dark { NSWindow.fadeAll() }
        if look?.name != NSApp.appearance?.name { NSApp.appearance = look }
        if DarkChoice.shared.theme != dark { DarkChoice.shared.theme = dark }
        Saved.keep(theme, dark)
    }

    func quickAdd() {
        guard let store else { return }
        if panel == nil { panel = QuickAddPanel(store: store) }
        panel?.toggle()
    }

    // MARK: Data

    func backUp(tell: Bool = false) async {
        guard let repository, let store, let backups else { return }
        await store.settled()
        do {
            try await backups.backUp(repository, today: store.today)
            lastBackup = backups.lastBackup
            if tell { store.notice = Notice(text: "Backed up", canUndo: false) }
        } catch { store.notice = Notice(text: "The backup didn’t work. \(DaykeepStore.explain(error))", canUndo: false) }
    }

    func backupFiles() -> [BackupFile] { backups?.all ?? [] }

    /// Puts everything back as it was. What is here now is saved first, as a file that can be imported.
    func restore(_ file: BackupFile) async {
        guard let store, let backups else { return }
        do {
            let old = try await backups.read(file)
            try backups.keepBeforeRestore(try await store.exportData())
            store.restore(old, from: "the backup from \(DayFormat.scheduled(file.saved, today: store.today))")
        } catch { store.notice = Notice(text: "That backup couldn’t be restored. \(DaykeepStore.explain(error))", canUndo: false) }
    }

    func exportSpreadsheet() {
        guard let store else { return }
        let p = NSSavePanel(); p.allowedContentTypes = [.commaSeparatedText]; p.nameFieldStringValue = "Daykeep \(store.today).csv"
        guard p.runModal() == .OK, let url = p.url else { return }
        Task { do { try await store.exportSpreadsheet().write(to: url, options: .atomic); store.notice = Notice(text: "Exported", canUndo: false) } catch { store.notice = Notice(text: DaykeepStore.explain(error), canUndo: false) } }
    }

    func showBackups() { if let backups { try? FileManager.default.createDirectory(at: backups.folder, withIntermediateDirectories: true); NSWorkspace.shared.open(backups.folder) } }

    func importFile() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.json]; p.message = "Choose a Daykeep export or a backup from the first web version"
        guard p.runModal() == .OK, let url = p.url, let store else { return }
        do { store.importData(try Data(contentsOf: url)); showWindow() } catch { store.notice = Notice(text: DaykeepStore.explain(error), canUndo: false) }
    }

    var oldData: URL? { AppPaths.standard.oldData }
    func importOldData() {
        guard let store, let url = oldData else { return }
        do { store.importData(try Data(contentsOf: url)); showWindow() } catch { store.notice = Notice(text: DaykeepStore.explain(error), canUndo: false) }
    }

    func exportFile() {
        guard let store else { return }
        let p = NSSavePanel(); p.allowedContentTypes = [.json]; p.nameFieldStringValue = "Daykeep \(store.today).json"
        guard p.runModal() == .OK, let url = p.url else { return }
        Task { do { try await store.exportData().write(to: url, options: .atomic); store.notice = Notice(text: "Exported", canUndo: false) } catch { store.notice = Notice(text: DaykeepStore.explain(error), canUndo: false) } }
    }

    /// The day may have changed, or the Mac may have been asleep.
    func timeChanged() async {
        store?.start()
        await backUp()
        try? await Task.sleep(for: .seconds(5)) // after waking, macOS first shows what it had queued
        await reminders?.catchUp()
    }

    /// Finishes every save before the app goes away.
    func shutDown() async {
        store?.stopTimer()
        await store?.settled()
        await backUp()
        await repository?.close()
    }

    private static func describe(_ e: DataStore.Event) -> String {
        switch e {
        case .importedV1(let cards, let tasks): "Welcome to Daykeep 2. Your \(cards) cards and \(tasks) tasks are here."
        case .restored(let file?): "Daykeep restored \(file). The file it couldn’t read was kept."
        case .restored(nil): "Daykeep started with an empty Board. The file it couldn’t read was kept."
        case .v1Unreadable: "Daykeep couldn’t read your data from the first web version. It hasn’t been changed."
        }
    }
}
