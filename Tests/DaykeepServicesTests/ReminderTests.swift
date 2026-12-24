import DaykeepDomain
import Foundation
import Testing
@testable import DaykeepServices

@MainActor final class FakeNotifications: Notifying {
    var queue: [PlannedNotification] = [], shownNow: [PlannedNotification] = [], seen: Set<String> = [], status = NotificationAccess.unknown
    func access() async -> NotificationAccess { status }
    func requestAccess() async { status = .allowed }
    func replaceQueue(with plans: [PlannedNotification]) async { queue = status == .allowed ? plans : [] } // like macOS, which refuses while off
    func showNow(_ plan: PlannedNotification) async { shownNow.append(plan) }
    func delivered() async -> Set<String> { seen }
}

@MainActor struct ReminderTests {
    let clock = FixedClock(), repo: SQLiteRepository, store: DaykeepStore, center = FakeNotifications(), service: ReminderService

    init() async throws {
        repo = try SQLiteRepository(url: nil); store = DaykeepStore(repository: repo, clock: clock); service = ReminderService(store: store, center: center)
        store.start(); store.updateSettings { $0.morningOn = false; $0.eveningOn = false }; await store.settled()
    }

    func add(_ s: String) async { store.add(s); await store.settled(); await service.refresh() }
    func nextDay(_ n: Int = 1) async { clock.advance(days: n); store.start(); await store.settled(); await service.refresh() }
    func only() async throws -> TaskItem { try #require(try await repo.everything().tasks.first) }

    @Test func theQueueFollowsTheTask() async throws {
        await add("Call at 4pm"); #expect(center.queue.map(\.title) == ["Call"] && center.status == .allowed)
        store.toggle(try await only().id); await store.settled(); await service.refresh(); #expect(center.queue.isEmpty)
        store.undo(); await store.settled(); await service.refresh(); #expect(center.queue.count == 1)
    }

    @Test func turningNotificationsOnLaterSchedulesWhatWasRefused() async throws {
        center.status = .denied; await add("Call at 4pm"); #expect(center.queue.isEmpty && service.access == .denied)
        center.status = .allowed; await service.refresh(); #expect(center.queue.map(\.title) == ["Call"] && service.access == .allowed)
        center.status = .denied; await service.refresh(); #expect(service.access == .denied)
    }

    @Test func buttons() async throws {
        await add("Call at 4pm"); let id = center.queue[0].id
        await service.handle(id, .snooze); var t = try await only(); #expect(t.remindAt == clock.now.addingTimeInterval(600))
        await service.handle(id, .done); t = try await only(); #expect(t.done)
        await service.handle(id, .done); t = try await only(); #expect(t.done) // pressing it twice doesn't reopen
    }

    @Test func missedRemindersAreListedOnce() async throws {
        await add("a at 4pm"); await add("b at 5pm"); await add("c at 6pm")
        center.seen = [center.queue[0].id]
        await nextDay(); await service.catchUp(); await store.settled()
        #expect(center.shownNow.map(\.title) == ["You missed 2 reminders"] && center.shownNow[0].body == "b\nc")
        await service.catchUp(); #expect(center.shownNow.count == 1)
    }

    @Test func repeatsMakeOneTaskADay() async throws {
        await add("Standup every weekday at 10:25am @work")
        #expect(store.board[0].tasks.map(\.text) == ["Standup"] && store.rules.count == 1)
        store.start(); await store.settled(); #expect(store.board[0].tasks.count == 1)
        await nextDay()
        let t = try #require(store.board.first { $0.card.day == store.today }?.tasks.first)
        #expect(t.labelIDs == [store.labels[0].id] && t.remindAt == store.today.at(TimeOfDay(10, 25)!, calendar: cal))
        #expect(store.backlog.isEmpty) // yesterday's was missed, not late
        let first = store.today; await nextDay(); #expect(!store.board.contains { $0.card.day == first.adding(days: 1) }) // Saturday
    }

    @Test func aRepeatNotificationWorksBeforeItsTaskExists() async throws {
        await add("Standup every weekday at 10:25am"); let id = try #require(center.queue.first { $0.id.hasPrefix("rule:") }?.id)
        clock.advance(days: 1); await service.handle(id, .done)
        #expect(store.board.first { $0.card.day == store.today }?.tasks.first?.done == true)
    }

    @Test func makingATaskRepeatKeepsEverything() async throws {
        await add("Waiting on ops at 4pm !h @work"); let t = try await only()
        store.repeatTask(t.id, .daily); await store.settled(); await nextDay()
        let made = try #require(store.board.first { $0.card.day == store.today }?.tasks.first)
        #expect(made.blocker == t.blocker && made.labelIDs == t.labelIDs && made.priority == .high && made.remindAt != nil && t.blocker)
        store.deleteRule(store.rules[0].id); await store.settled(); await nextDay()
        #expect(store.rules.isEmpty && store.backlog.flatMap(\.tasks).count == 2)
        store.undo(); await store.settled(); #expect(store.rules.count == 1)
    }

    @Test func aRepeatStartingLater() async throws {
        await add("Report every monday"); #expect(store.board.isEmpty && store.notice?.text == "Repeats every Mon, from Mon 21 Dec")
        await nextDay(4); #expect(store.board.first?.tasks.map(\.text) == ["Report"])
    }

    @Test func suggestsRepeatingOnce() async throws {
        for _ in 0..<3 { await add("water plants"); await store.settled(); if store.suggestion == nil { await nextDay() } }
        #expect(store.suggestion?.text == "water plants")
        store.dismissSuggestion(); await add("Water plants"); await store.settled(); #expect(store.suggestion == nil)
    }

    @Test func leftoversMoveOnlyWhenAsked() async throws {
        await add("left"); await add("Standup every day"); await service.handle("evening:\(store.today)", .moveLeft)
        #expect(store.board.first { $0.card.day == store.today.adding(days: 1) }?.tasks.map(\.text) == ["left"])
    }
}
