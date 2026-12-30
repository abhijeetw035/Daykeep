import DaykeepDomain
import Foundation
import Observation

public enum NotificationAccess: Sendable { case unknown, allowed, denied }

/// What the user did with a notification.
public enum NotificationAction: String, Sendable { case open, done, snooze, snoozeHour, snoozeMorning, moveLeft }

/// The part of macOS notifications that Daykeep uses.
@MainActor public protocol Notifying: AnyObject {
    func access() async -> NotificationAccess
    func requestAccess() async
    /// Makes these the only ones waiting.
    func replaceQueue(with plans: [PlannedNotification]) async
    func showNow(_ plan: PlannedNotification) async
    /// Ids of notifications that macOS has already shown.
    func delivered() async -> Set<String>
}

/// Used when running outside an app bundle, where macOS notifications aren't available.
public final class NoNotifications: Notifying {
    public init() {}
    public func access() async -> NotificationAccess { .denied }
    public func requestAccess() async {}
    public func replaceQueue(with plans: [PlannedNotification]) async {}
    public func showNow(_ plan: PlannedNotification) async {}
    public func delivered() async -> Set<String> { [] }
}

/// Keeps the notifications macOS holds in step with the data. It never polls: it runs after a change,
/// when the next reminder is due, and when the Mac wakes.
@MainActor @Observable public final class ReminderService {
    /// Whether macOS lets Daykeep notify, as of the last refresh.
    public private(set) var access = NotificationAccess.unknown
    @ObservationIgnored private let store: DaykeepStore
    @ObservationIgnored private let center: any Notifying
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var next: Task<Void, Never>?
    @ObservationIgnored private var queued: [PlannedNotification]?

    public init(store: DaykeepStore, center: any Notifying) {
        self.store = store; self.center = center
        store.didReload = { [weak self] in self?.refreshSoon() }
    }

    /// Several changes in a row lead to one update.
    private func refreshSoon() {
        pending?.cancel()
        pending = Task { [weak self] in try? await Task.sleep(for: .milliseconds(150)); if !Task.isCancelled { await self?.refresh() } }
    }

    public func refresh() async {
        guard let reminders = try? await store.repository.withReminders() else { return }
        let now = store.clock.now
        let plans = ReminderPlanner(now: now, calendar: store.clock.calendar, settings: store.settings)
            .plan(reminders: reminders, rules: store.rules, board: store.board, backlog: store.backlog.reduce(0) { $0 + $1.tasks.count })
        var allowed = await center.access()
        // macOS asks only once, so not while Daykeep opens for the first time but after the first task.
        let used = !reminders.isEmpty || !store.rules.isEmpty || store.board.contains { !$0.tasks.isEmpty }
        if used, !plans.isEmpty, allowed == .unknown { await center.requestAccess(); allowed = await center.access() }
        // macOS drops what it is given while notifications are off, so everything is sent again once they are on.
        let turnedOn = allowed == .allowed && access != .allowed
        if access != allowed { access = allowed }
        if plans != queued || turnedOn {
            await center.replaceQueue(with: plans)
            queued = plans
        }
        next?.cancel()
        guard let due = reminders.compactMap(\.remindAt).filter({ $0 > now }).min() else { return }
        next = Task { [weak self] in try? await Task.sleep(for: .seconds(due.timeIntervalSince(now) + 1)); if !Task.isCancelled { await self?.catchUp() } }
    }

    /// Marks reminders that have rung. Any that macOS never showed, because the Mac was off or the
    /// queue was full, are listed together once.
    public func catchUp() async {
        let now = store.clock.now, shown = await center.delivered()
        guard let due = try? await store.repository.withReminders().filter({ $0.remindAt! <= now && $0.remindedAt == nil }), !due.isEmpty else { return }
        let missed = due.filter { t in
            let ids = [PlannedNotification.id(.task(t.id))] + (t.ruleID.map { [PlannedNotification.id(.rule($0, LocalDate(t.remindAt!, calendar: store.clock.calendar)))] } ?? [])
            return now.timeIntervalSince(t.remindAt!) > 120 && shown.isDisjoint(with: ids)
        }
        store.markReminded(due.map(\.id))
        guard !missed.isEmpty else { return }
        let title = missed.count == 1 ? "You missed a reminder" : "You missed \(missed.count) reminders"
        store.notice = Notice(text: "\(title): \(missed.prefix(3).map(\.text).joined(separator: ", "))", canUndo: false)
        if store.settings.notifications { await center.showNow(PlannedNotification(kind: .missed, date: now, title: title, body: missed.map(\.text).joined(separator: "\n"))) }
    }

    /// Carries out a notification button.
    public func handle(_ id: String, _ action: NotificationAction) async {
        guard let kind = PlannedNotification.kind(id) else { return }
        store.start(); await store.settled() // the day may have changed, and a repeat's task may not exist yet
        var task: UUID?
        switch kind {
        case .task(let t), .again(let t, _): task = t
        case .rule(let r, let day), .ruleAgain(let r, let day, _): task = try? await store.repository.tasks(rule: r).first { $0.originDay == day }?.id
        default: break
        }
        switch action {
        case .done: if let task { store.complete(task) }
        case .snooze: if let task { store.setReminder(task, at: store.clock.now.addingTimeInterval(600)) }
        case .snoozeHour: if let task { store.setReminder(task, at: store.clock.now.addingTimeInterval(3600)) }
        case .snoozeMorning: if let task { store.setReminder(task, at: store.today.adding(days: 1).at(store.settings.morningAt, calendar: store.clock.calendar)) }
        case .moveLeft: store.moveLeftoversToTomorrow()
        case .open: if let task { store.noticed(task) }
        }
        await store.settled()
    }
}
