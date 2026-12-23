import DaykeepDomain
import DaykeepServices
import Foundation
import Observation

/// Creates everything and wires it together. Nothing else in the app builds a service.
@MainActor @Observable final class AppContainer {
    private(set) var store: DaykeepStore?
    private(set) var failure: String?
    @ObservationIgnored private(set) var repository: SQLiteRepository?
    @ObservationIgnored private var backups: BackupService?
    @ObservationIgnored private(set) var reminders: ReminderService?
    private(set) var notifications: any Notifying = NoNotifications()
    /// Brings the main window forward.
    @ObservationIgnored var showWindow: () -> Void = {}

    func open(_ paths: AppPaths = .standard) async {
        guard store == nil, failure == nil else { return }
        do {
            let (repository, events) = try await DataStore.open(paths)
            let store = DaykeepStore(repository: repository)
            self.repository = repository; backups = BackupService(folder: paths.backups)
            // Notifications need an app bundle; `swift run` has none.
            if Bundle.main.bundleIdentifier != nil {
                let center = UserNotificationsAdapter()
                center.onAction = { [weak self] id, action in
                    if action == .open { self?.showWindow() } else { Task { await self?.reminders?.handle(id, action) } }
                }
                notifications = center
            }
            let reminders = ReminderService(store: store, center: notifications)
            self.reminders = reminders
            store.start(); await store.settled()
            await reminders.catchUp()
            self.store = store
            if let e = events.last { store.notice = Notice(text: Self.describe(e), canUndo: false) }
        } catch { failure = DaykeepStore.explain(error) }
    }

    func backUp() async { if let repository, let store { _ = try? await backups?.backUp(repository, today: store.today) } }

    /// Finishes every save before the app goes away.
    func shutDown() async {
        await store?.settled()
        await backUp()
        await repository?.close()
    }

    private static func describe(_ e: DataStore.Event) -> String {
        switch e {
        case .importedV1(let cards, let tasks): "Welcome to Daykeep 2. Your \(cards) cards and \(tasks) tasks are here."
        case .restored(let file?): "Your data was damaged, so Daykeep restored \(file). The damaged file was kept."
        case .restored(nil): "Your data was damaged and there was no backup, so Daykeep started a new file. The damaged one was kept."
        case .v1Unreadable: "Daykeep couldn’t read your data from version 1. It hasn’t been changed."
        }
    }
}
