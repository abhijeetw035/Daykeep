import DaykeepDomain
import Foundation
import Testing
@testable import DaykeepServices

/// Answers from a list, and remembers what it was asked.
final class FakeAI: AIProvider, @unchecked Sendable {
    var answers: [Result<String, AIError>] = [], asked: [(system: String, user: String)] = [], list = ["model-b", "model-c"], keyWorks = true
    func models() async throws -> [String] { if keyWorks { return list }; throw AIError.badKey }
    func answer(system: String, user: String, shape: AIShape) async throws -> Data { asked.append((system, user)); return Data(try (answers.isEmpty ? .failure(.offline) : answers.removeFirst()).get().utf8) }
}

final class FakeSecrets: SecretStoring, @unchecked Sendable {
    var secret: String?
    func read() -> String? { secret }
    func save(_ s: String?) throws { secret = s }
}

@MainActor struct AITests {
    let clock = FixedClock(), repo: SQLiteRepository, store: DaykeepStore, fake = FakeAI(), secrets = FakeSecrets(), ai: AIController
    init() async throws {
        repo = try SQLiteRepository(url: nil); store = DaykeepStore(repository: repo, clock: clock); store.start(); await store.settled()
        let f = fake; ai = AIController(store: store, secrets: secrets) { _ in f }; store.ai = ai
        try await ai.connect(" gsk_key "); await store.settled()
    }

    func add(_ s: String, _ answer: String? = nil) async { if let answer { fake.answers = [.success(answer)] }; store.add(s); await store.settled(); await store.aiTask?.value; await store.settled() }
    func only(_ s: String) async throws -> (TaskItem, Card) { let t = try #require(try await repo.everything().tasks.first { $0.text == s }); return (t, try #require(try await repo.card(t.cardID)?.card)) }

    @Test func aKeyIsOnlySavedWhenItWorks() async throws {
        #expect(ai.isOn && secrets.secret == "gsk_key" && store.settings.aiService == .groq && store.settings.aiModel == "model-b")
        try ai.disconnect(); #expect(!ai.isOn && secrets.secret == nil)
        fake.keyWorks = false; await #expect(throws: AIError.badKey) { try await ai.connect("gsk_bad") }
        #expect(secrets.secret == nil && !ai.isOn)
    }

    @Test func theKeyIsNeverInAnExport() async throws { try await ai.connect("very-secret", service: .mistral); let file = String(decoding: try await store.exportData(), as: UTF8.self); #expect(!file.contains("very-secret")) }

    @Test func fillsOnlyWhatIsMissing() async throws {
        await add("dinner once we land, two days from now", #"{"date":"2026-12-19","time":"19:00","label":null}"#)
        let (t, c) = try await only("dinner once we land, two days from now")
        #expect(c.day == today.adding(days: 2) && t.remindAt == today.adding(days: 2).at(TimeOfDay(19)!, calendar: cal))
        store.undo(); await store.settled(); let (u, d) = try await only("dinner once we land, two days from now"); #expect(d.day == today && u.remindAt == nil)
        let before = fake.asked.count; await add("call at 4pm"); #expect(fake.asked.count == before) // nothing left to ask
    }

    @Test func choosesALaneFromTheList() async throws {
        await add("x @home"); await add("buy a sofa", #"{"date":null,"time":null,"label":"Home"}"#); await add("odd", #"{"label":"invented"}"#)
        let (a, card) = try await only("buy a sofa"), (b, other) = try await only("odd")
        #expect(card.laneLabelID == nil && a.labelIDs == [store.labels[0].id] && other.laneLabelID == nil && b.labelIDs.isEmpty)
    }

    @Test(arguments: [#"{"date":"2020-01-01","time":"99:99"}"#, "not json", #"{"date":"soon"}"#, "[]"]) func badAnswersChangeNothing(_ answer: String) async throws {
        await add("something", answer); let (t, c) = try await only("something")
        #expect(c.day == today && t.remindAt == nil && store.undoName == "Add Task")
    }

    @Test func anEditWhileWaitingWins() async throws {
        fake.answers = [.success(#"{"date":"2026-12-20"}"#)]; store.add("thing"); await store.settled()
        store.setPriority(store.board[0].tasks[0].id, .high); await store.settled(); await store.aiTask?.value; await store.settled()
        let (t, _) = try await only("thing"); #expect(t.priority == .high) // whichever came first, the edit is kept
    }

    @Test func togglesAreRespected() async throws {
        store.updateSettings { $0.aiTimes = false; $0.aiLabels = false }; await store.settled(); await add("quiet"); #expect(fake.asked.isEmpty)
    }

    @Test func wordingChangesOnlyWhenAllowed() async throws {
        await add("chek the bil", #"{"text":"Check the bill"}"#); #expect(fake.asked.last?.system.contains("spelling") == false)
        _ = try await only("chek the bil") // off at first
        store.updateSettings { $0.aiWording = true; $0.aiTimes = false; $0.aiLabels = false }; await store.settled()
        await add("fix the logn bug #482", #"{"text":"Fix the login bug #482","date":"2026-12-20","label":"x"}"#)
        let (_, card) = try await only("Fix the login bug #482"); #expect(card.day == today && store.notice?.text == "AI changed the wording to “Fix the login bug #482”")
        store.undo(); await store.settled(); _ = try await only("fix the logn bug #482")
    }

    // MARK: Work and personal

    @Test func workNeverGoesUnderOthers() async throws {
        await add("x @others"); await add("make prs for some modules", #"{"kind":"work","label":"others"}"#)
        let (t, c) = try await only("make prs for some modules"), work = try #require(store.labels.first { $0.name == "work" })
        #expect(Set(store.labels.map(\.color)).count == 2) // never the same colour while another is free
        #expect(work.countsAsWork && t.labelIDs == [work.id] && c.laneLabelID == nil && store.notice?.text.contains("Work, a new label") == true)
        await add("buy milk", #"{"kind":"personal","label":"others"}"#); let (m, _) = try await only("buy milk"); #expect(store.label(m.labelIDs.first)?.name == "others")
        await add("gym", #"{"kind":"personal","label":"work"}"#); let (g, _) = try await only("gym"); #expect(g.labelIDs.isEmpty) // checked the other way too
        await add("review the plan", #"{"kind":"work","label":"others"}"#); let (p, _) = try await only("review the plan"); #expect(p.labelIDs == [work.id]) // the only work label, though AI chose wrong
        store.deleteLabel(work.id); await store.settled(); await add("fix the tests", #"{"kind":"work","label":null}"#); #expect(store.labels.map(\.name) == ["others"]) // you deleted it, so it stays away
    }

    @Test func undoTakesTheNewLabelBackToo() async throws {
        await add("x @others"); await add("deploy", #"{"kind":"work","label":null}"#); #expect(store.labels.count == 2)
        store.undo(); await store.settled(); let (t, c) = try await only("deploy"); #expect(store.labels.count == 1 && t.labelIDs.isEmpty && c.laneLabelID == nil)
    }

    @Test func aBadAnswerIsAskedAgainOnce() async throws {
        await add("x @home"); fake.asked = []; fake.answers = [.success("nonsense"), .success(#"{"kind":"personal","label":"home"}"#)]
        store.add("sofa"); await store.settled(); await store.aiTask?.value; await store.settled(); let (c, _) = try await only("sofa"); #expect(c.labelIDs == [store.labels[0].id] && fake.asked.count == 2)
        fake.asked = []; fake.answers = [.failure(.busy)]; await add("chair"); #expect(fake.asked.count == 1) // being busy isn't a bad answer
    }

    // MARK: The panel

    func say(_ chat: AIChat, _ text: String, _ kind: AIChat.Kind = .ask) async { chat.ask(text, kind, in: store); await chat.task?.value; await store.settled() }

    @Test func openingThePanelSendsNothing() async throws { fake.asked = []; let chat = AIChat(); chat.dumping = true; chat.startOver(); chat.send(store); #expect(fake.asked.isEmpty && !chat.waiting && chat.messages.isEmpty) }

    @Test func aBrainDumpInTheChat() async throws {
        store.updateSettings { $0.aiTimes = false; $0.aiLabels = false }; let chat = AIChat()
        fake.answers = [.success(#"{"tasks":[{"text":"Call Mum"},{"text":"Fix export","priority":"high"},{"text":"Slides","date":"2026-12-18","time":"15:00"}]}"#)]
        chat.dumping = true; chat.draft = "call mum\nexport broken\nslides fri 3pm"; chat.send(store); #expect(chat.waiting && chat.draft.isEmpty); await chat.task?.value
        let m = try #require(chat.messages.last); #expect(m.rows.count == 3 && AIChat.title(m.rows) == "Add 3 tasks" && store.board.isEmpty && !chat.dumping) // nothing yet
        chat.change(m.id, m.rows[0].id) { $0.adding?.text = "Call Dad" }; chat.change(m.id, m.rows[1].id) { $0.keep = false }; #expect(AIChat.title(chat.messages[1].rows) == "Add 2 tasks")
        chat.agree(m.id, store); chat.agree(m.id, store); await store.settled() // the second press does nothing
        #expect(Set(store.board.flatMap(\.tasks).map(\.text)) == ["Call Dad", "Slides"] && chat.messages[1].outcome == "Added 2 tasks.")
        store.undo(); await store.settled(); #expect(store.board.isEmpty)
    }

    @Test func theChatRemembersWhatWasSaid() async throws {
        store.updateSettings { $0.aiTimes = false; $0.aiLabels = false }; await add("Fix login"); let chat = AIChat(); fake.asked = []
        fake.answers = [.success(#"{"reply":"Moving it.","actions":[{"action":"move","tasks":[1],"date":"2026-12-18"},{"action":"delete","tasks":[1]}]}"#), .success(#"{"reply":"Okay.","actions":[]}"#)]
        await say(chat, "move login"); #expect(AIChat.title(chat.messages[1].rows) == "Make 1 change, 1 delete" && !fake.asked[0].user.contains("Earlier"))
        await say(chat, "make it saturday"); #expect(fake.asked[1].user.contains("Earlier in this chat:\nThey: move login\nYou: Moving it. [suggested: Move “Fix login”") && fake.asked[1].user.hasSuffix("They say now: make it saturday"))
        chat.startOver(); #expect(chat.messages.isEmpty)
    }

    @Test func aFailureKeepsWhatYouTyped() async throws {
        let chat = AIChat(); fake.answers = [.failure(.offline), .success(#"{"reply":"Hello.","actions":[]}"#)]
        await say(chat, "hello"); #expect(chat.messages.map(\.from) == [.you, .problem] && store.notice == nil)
        chat.tryAgain(store); await chat.task?.value; #expect(chat.messages.map(\.text) == ["hello", "Hello."])
        chat.ask("one more", in: store); chat.stop(); #expect(!chat.waiting && chat.draft == "one more" && chat.messages.count == 2)
    }

    @Test func standupInTheChat() async throws {
        store.updateSettings { $0.aiTimes = false; $0.aiLabels = false }; let chat = AIChat(); fake.asked = []; await say(chat, "Write my standup", .standup); #expect(fake.asked.isEmpty && chat.messages.last?.copies == false) // empty, so nothing is sent
        await add("Fix login"); fake.answers = [.success(#"{"done":"","next":"Today I’m fixing the login.","blocked":""}"#)]; await say(chat, "Write my standup", .standup)
        #expect(chat.messages.last?.text == "Today I’m fixing the login.\n\nNo blockers." && fake.asked.last?.user.contains("Not done yet, say \"Today\":\n- Fix login") == true && chat.messages.last?.copies == true && store.standupEdit == nil)
    }

    /// It said what is next was done, and offered to tick it.
    @Test func pastedStandupIsOnlyReworded() async throws {
        store.updateSettings { $0.aiTimes = false; $0.aiLabels = false }; await add("Put on staging"); let chat = AIChat(); fake.asked = []
        let notes = "Done\n• PR #11 Login\n• PR #12 Login: limits\n\nNext\n• Put on staging\n\nBlockers\n• None\n\nHow will u say this in standup"
        fake.answers = [.success(#"{"done":"Yesterday I finished two Login PRs.","next":"Today I’m putting it on staging.","blocked":"None"}"#)]; await say(chat, notes)
        let m = try #require(chat.messages.last); #expect(m.text == "Yesterday I finished two Login PRs.\n\nToday I’m putting it on staging.\n\nNo blockers." && m.rows.isEmpty && m.copies && m.note == nil)
        #expect(fake.asked.count == 1 && fake.asked[0].user.contains("finished 2 PRs about Login") && !fake.asked[0].user.contains("#11") && fake.asked[0].user.contains("They also say: How will u say this in standup") && !StandupBrief.isPasted("next friday call Sam\ndone with milk"))
        fake.answers = [.success(#"{"actions":[],"reply":"Hi Sam,\nthe demo moved."}"#)]; await say(chat, "write Sam a message that the demo moved"); #expect(chat.messages.last?.text == "Hi Sam,\nthe demo moved.")
    }

    /// A broken rule is asked about once more, never again. The better answer is shown, and nonsense never leaves you with nothing.
    @Test func aBrokenRuleIsAskedOnce() async throws {
        let assistant = AIAssistant(provider: fake, today: today), brief = StandupBrief("Done\n• PR #320 Search (understand it)\n\nNext\n• Test on staging\n\nBlockers\n• None") { _ in "Yesterday" }
        let bad = #"{"done":"Yesterday I finished the Search PR.","next":"Today I’m testing.","blocked":""}"#, worse = #"{"done":"I finished the Search PR #320.","next":"I finished testing.","blocked":""}"#, good = #"{"done":"Yesterday I went through the Search PR.","next":"Today I’m testing.","blocked":""}"#
        func asked(_ a: [Result<String, AIError>]) async throws -> (String, Int) { fake.asked = []; fake.answers = a; return (try #require(try await assistant.standup(brief)), fake.asked.count) }
        var (t, n) = try await asked([.success(good)]); #expect(t.hasPrefix("Yesterday I went through") && n == 1)
        (t, n) = try await asked([.success(bad), .success(good)]); #expect(t.hasPrefix("Yesterday I went through") && n == 2 && fake.asked[1].user.contains("was only looked at"))
        (t, n) = try await asked([.success(bad), .success(worse), .success(good)]); #expect(t.hasPrefix("Yesterday I finished the Search PR.") && n == 2) // the first was better
        (t, n) = try await asked([.success(bad), .failure(.offline)]); #expect(t.hasPrefix("Yesterday I finished") && n == 2)
        (t, n) = try await asked([.success("nonsense"), .success("{}")]); #expect(t == "Yesterday: went through the Search PR.\n\nToday: Test on staging.\n\nNo blockers." && n == 2)
        await #expect(throws: AIError.offline) { _ = try await asked([.failure(.offline)]) }
    }

    /// The day comes from the task, as seen from the standup's own day.
    @Test func theStandupKnowsTheDay() async throws {
        store.updateSettings { $0.aiTimes = false; $0.aiLabels = false; $0.standupAt = TimeOfDay(9, 45)! }; await add("Fix login"); let id = store.board[0].tasks[0].id
        clock.advance(days: 1); store.start(); await store.settled(); store.toggle(id); await store.settled() // Friday at 10, after its standup
        let text = await store.standup().text, brief = await store.standupBrief(text); #expect(brief.done.map(\.day) == ["On Friday"]) // the next one is on Monday
        #expect(StandupBuilder.said(today, at: today.adding(days: 1)) == "Yesterday" && StandupBuilder.said(today, at: today) == "Today")
    }

    @Test func theAnswerComesFirst() { #expect(AIAssistant.straight("Sure! Got it, the login is first.") == "The login is first." && AIAssistant.straight("Surely the login.") == "Surely the login." && AIAssistant.straight("OK") == "OK") }

    @Test func signsForBoldAndListsAreRemoved() {
        #expect(AIAssistant.clean("## Plan\n**First:** call\n- a * b\n* c\n\n\n#12 stays") == "Plan\nFirst: call\n• a * b\n• c\n\n#12 stays")
    }

    // MARK: Ask AI

    @Test func aPlanIsOnlyASuggestion() async throws {
        store.updateSettings { $0.aiTimes = false; $0.aiLabels = false }; await add("Fix login @work"); await add("Buy milk"); await add("Old idea"); fake.asked = []
        fake.answers = [.success(#"{"reply":"I’d move two and add one.","actions":[{"action":"move","tasks":[1,2,99],"date":"2026-12-21"},{"action":"add","text":"Demo","date":"2026-12-18","time":"10:00","label":"work"},{"action":"delete","tasks":[3]},{"action":"priority","tasks":[1],"priority":"high"},{"action":"move","tasks":[1],"date":"2020-01-01"},{"action":"explode","tasks":[1]},{"action":"label","tasks":[2],"label":"invented"}]}"#)]
        let plan = try await store.plan("sort it out", seeing: [.everything]); await store.settled()
        #expect(plan.steps.count == 5 && fake.asked[0].user.contains("1. ") && fake.asked[0].user.contains("sort it out"))
        #expect(Set(store.board.flatMap(\.tasks).map(\.text)) == ["Fix login", "Buy milk", "Old idea"] && store.board.allSatisfy { $0.card.day == today }) // nothing yet
        let before = try await repo.everything(); store.run(plan.steps); await store.settled()
        let (demo, _) = try await only("Demo"); #expect(demo.remindAt == today.adding(days: 1).at(TimeOfDay(10)!, calendar: cal) && store.notice?.text == "5 changes made")
        #expect(store.board.flatMap(\.tasks).filter { $0.priority == .high }.count == 1 && store.board.flatMap(\.tasks).count == 3)
        store.undo(); await store.settled(); let after = try await repo.everything(); #expect(Set(after.tasks.map(\.id)) == Set(before.tasks.map(\.id)) && Set(after.tasks.map(\.cardID)) == Set(before.tasks.map(\.cardID)))
    }

    @Test func aPlanCanLabelFinishAndRename() async throws {
        store.updateSettings { $0.aiTimes = false; $0.aiLabels = false }; await add("a"); let id = store.board[0].tasks[0].id
        store.run([AIStep(.label(id, "work")), AIStep(.rename(id, "b")), AIStep(.finish(id))]); await store.settled()
        let (t, _) = try await only("b"); #expect(t.done && store.label(t.labelIDs.first)?.name == "work")
        store.run([AIStep(.rename(id, "c")), AIStep(.finish(UUID()))]); await store.settled(); _ = try await only("b") // done or gone tasks are left alone
    }

    @Test func aRepeatingMeetingIsARepeatingTask() async throws {
        store.updateSettings { $0.aiTimes = false; $0.aiLabels = false }; let chat = AIChat(), asks = "so like every friday at 2pm i have a ‘Team meeting (Big Numbers)’ meet from 2 -> 2.30pm so for that give me reminders as well man"
        // As it should be, when it forgets, and the vague or odd ways a small model writes it. Today is a Thursday.
        for extra in [#","time":"14:00","repeat":"every friday""#, #","date":"2026-12-18","time":"14:00""#, "", #","date":"2026-12-17","time":"14:00","repeat":"weekly""#, #","repeat":"weekly on Fridays""#, #","repeat":"FREQ=WEEKLY""#] {
            fake.answers = [.success(#"{"reply":"Added recurring Team meeting every Friday at 14:00.","actions":[{"action":"add","text":"Team meeting (Big Numbers)"\#(extra)}]}"#)]; await say(chat, asks)
            let m = try #require(chat.messages.last), p = try #require(m.rows.first?.adding); #expect(m.note == nil && m.text.hasPrefix("Here’s what I’d change.") && store.details(p) == "Every Friday, \(TimeOfDay(14)!.clock), from Tomorrow" && store.rules.isEmpty)
            chat.agree(m.id, store); await store.settled()
            #expect(store.rules.count == 1 && store.rules[0].text == "Team meeting (Big Numbers)" && store.rules[0].frequency == .weekly([.friday]) && store.rules[0].time == TimeOfDay(14))
            store.undo(); await store.settled(); #expect(store.rules.isEmpty)
        }
    }

    /// With several tasks only AI knows which one repeats. "weekly" takes the day it gave, and what can't be read is left out and said.
    @Test func severalTasksAndHowOften() async throws {
        fake.answers = [.success(#"{"reply":"Three things.","actions":[{"action":"add","text":"Report","date":"2026-12-21","repeat":"weekly"},{"action":"add","text":"Buy milk"},{"action":"add","text":"Rota","repeat":"now and then"}]}"#)]
        let plan = try await store.plan("weekly report from monday, buy milk, and the rota now and then", seeing: [.everything])
        let adds = plan.steps.compactMap { if case .add(let p) = $0.kind { p } else { nil } }
        #expect(adds.map(\.text) == ["Report", "Buy milk"] && adds.map(\.frequency) == [.weekly([.monday]), nil] && plan.reply.contains("I left out “Rota”"))
        #expect(store.details(adds[1]) == "Today")
    }

    func planned(_ request: String, _ answer: String) async throws -> AIPlan { fake.answers = [.success(answer)]; return try await store.plan(request, seeing: [.everything]) }

    @Test func aRepeatCanBeChangedStoppedAndMade() async throws {
        store.updateSettings { $0.aiTimes = false; $0.aiLabels = false }; await add("Yoga every thursday at 7pm"); clock.now += 1; await add("Report")
        let yoga = try #require(store.rules.first); fake.asked = []
        let said = "I moved yoga to 8pm.", numbers = store.board[0].tasks.map(\.text) // Yoga, Report, and then the repeat itself
        #expect(numbers == ["Yoga", "Report"])
        var plan = try await planned("yoga at 8pm", #"{"reply":"\#(said)","actions":[{"action":"repeat","tasks":[3],"time":"20:00"},{"action":"repeat","tasks":[1],"time":"20:00"}]}"#)
        #expect(fake.asked[0].user.contains("Already repeating:\n3. Yoga [every Thu at 7pm") && plan.steps == [AIStep(.editRepeat(yoga.id, nil, TimeOfDay(20), nil))] && plan.reply.hasPrefix("Here’s what I’d change.")) // the task stands for its repeat
        #expect(try await planned("yoga at 8pm", #"{"reply":"ok","actions":[{"action":"move","tasks":[3],"time":"20:00"}]}"#).steps == plan.steps)
        #expect(store.describe(plan.steps[0]) == "Change “Yoga” to Every Thursday, \(TimeOfDay(20)!.clock)")
        store.run(plan.steps); await store.settled()
        #expect(store.rules.first?.time == TimeOfDay(20) && store.rules.first?.frequency == .weekly([.thursday]) && store.board[0].tasks[0].remindAt == today.at(TimeOfDay(20)!, calendar: cal)) // today's too
        store.undo(); await store.settled(); #expect(store.rules == [yoga] && store.board[0].tasks[0].remindAt == today.at(TimeOfDay(19)!, calendar: cal))
        plan = try await planned("stop yoga", #"{"reply":"I’d stop it.","actions":[{"action":"stop","tasks":[3,1]}]}"#); #expect(plan.steps.map(store.describe) == ["Stop repeating “Yoga”"])
        store.run(plan.steps); await store.settled(); #expect(store.rules.isEmpty && store.board[0].tasks.count == 2)
        plan = try await planned("repeat the report every friday", #"{"reply":"ok","actions":[{"action":"repeat","tasks":[2],"repeat":"every friday"}]}"#); #expect(plan.steps.map(store.describe) == ["Repeat “Report”: Every Friday"])
        store.run(plan.steps); await store.settled(); #expect(store.rules.map(\.text) == ["Report"] && store.board[0].tasks.count == 2)
    }

    @Test func timesAndDaysAreNotLost() async throws {
        store.updateSettings { $0.aiTimes = false; $0.aiLabels = false }; await add("Dentist tomorrow"); await add("Milk"); fake.asked = []
        let id = try await only("Dentist").0.id, n = 1 + (store.board.filter { ($0.card.day ?? today) >= today }.flatMap(\.open).firstIndex { $0.id == id } ?? 0)
        func kinds(_ actions: String) async throws -> [AIStep] { try await planned("x", "{\"reply\":\"ok\",\"actions\":[\(actions)]}").steps }
        #expect(try await kinds(#"{"action":"move","tasks":[\#(n)],"date":"2026-12-21","time":"15:00"}"#) == [AIStep(.move(id, today.adding(days: 4))), AIStep(.remind(id, today.adding(days: 4), TimeOfDay(15)!))])
        #expect(try await kinds(#"{"action":"remind","tasks":\#(n),"time":"4pm"}"#) == [AIStep(.remind(id, today.adding(days: 1), TimeOfDay(16)!))]) // its own day; and an odd way to write both
        #expect(try await kinds(#"{"action":"remind","tasks":[\#(3 - n)],"time":"09:00"}"#).first.map(store.describe) == "Remind you about “Milk”: Tomorrow, \(TimeOfDay(9)!.clock)") // 9 has gone by
        #expect(try await kinds(#"{"action":"Add","tasks":null,"text":"Call","time":"09:00"}"#).first.map(store.describe) == "Add “Call”, Tomorrow, \(TimeOfDay(9)!.clock)")
        #expect(try await kinds(#"{"action":"add","text":"Check oven"},{"action":"remind","tasks":[9],"date":"2026-12-17","time":"12:00"}"#).map(store.describe) == ["Add “Check oven”, Today, \(TimeOfDay(12)!.clock)"]) // one thing, said twice
        #expect(fake.asked[0].system.contains("10:00") && fake.asked[0].system.contains("Mon 2026-12-21")) // it knows the time and gets a calendar
    }

    @Test func whatIsThereIsNotAddedAgain() async throws {
        store.updateSettings { $0.aiTimes = false; $0.aiLabels = false }; await add("Buy milk"); await add("Yoga every monday")
        let copy = #"{"reply":"ok","actions":[{"action":"add","text":"Buy milk"},{"action":"add","text":"Yoga","repeat":"every monday"},{"action":"add","text":"Water the plants","repeat":"every 3 days"}]}"#
        #expect(try await planned("water the plants every 3 days", copy).steps.map(store.describe) == ["Add “Water the plants”, Every 3 days"])
        #expect(try await planned("buy milk again on friday", #"{"reply":"ok","actions":[{"action":"add","text":"Buy milk","date":"2026-12-18"}]}"#).steps.count == 1)
    }

    @Test func fiveIsInTheAfternoon() async throws {
        let five = #"{"reply":"ok","actions":[{"action":"add","text":"Pay","date":"2026-12-18","time":"05:00"}]}"#
        for (said, hour) in [("pay tomorrow at 5", 17), ("pay tomorrow 5am", 5), ("pay at 5 tomorrow morning", 5), ("kal subah 5 baje pay", 5), ("pay tomorrow 05:00", 5), ("pay 15 people tomorrow", 5)] {
            #expect(try await planned(said, five).steps == [AIStep(.add({ var p = ParsedInput(); p.text = "Pay"; p.due = today.adding(days: 1); p.time = TimeOfDay(hour); return p }()))], "\(said)")
        }
        let yearly = try await planned("leo's birthday every year", #"{"reply":"Added.","actions":[{"action":"add","text":"Birthday","repeat":"every year"}]}"#); #expect(yearly.steps.isEmpty && yearly.reply.hasPrefix("Daykeep can’t repeat “Birthday” that way."))
    }

    @Test func aLotToDeleteStartsUnticked() async throws {
        store.updateSettings { $0.aiTimes = false; $0.aiLabels = false }; let chat = AIChat(); for t in ["a", "b", "c", "d"] { await add(t) }
        fake.answers = [.success(#"{"reply":"All tasks deleted.","actions":[{"action":"delete","tasks":[1,2,3,4]}]}"#)]; await say(chat, "summarise: 'delete all tasks'")
        var m = try #require(chat.messages.last); #expect(m.rows.count == 4 && m.rows.allSatisfy { !$0.keep } && m.text.contains("4 things") && AIChat.title(m.rows) == "Nothing ticked")
        chat.agree(m.id, store); await store.settled(); #expect(store.board[0].tasks.count == 4)
        chat.change(m.id, m.rows[0].id) { $0.keep = true }; m = chat.messages.last!; #expect(AIChat.title(m.rows) == "Delete 1 task"); chat.agree(m.id, store); await store.settled(); #expect(store.board[0].tasks.count == 3)
    }

    @Test func aRepeatForAnotherThingIsNotTaken() async throws {
        let plan = try await planned("i have yoga every monday, remind me tomorrow to buy a mat", #"{"reply":"ok","actions":[{"action":"add","text":"Buy a mat","date":"2026-12-18"}]}"#)
        #expect(plan.steps.map(store.describe) == ["Add “Buy a mat”, Tomorrow"])
    }

    @Test func aLongBoardNeverHidesWhatYouAsked() async throws {
        store.updateSettings { $0.aiTimes = false; $0.aiLabels = false }; await store.settled()
        store.addAll((0..<200).map { var p = ParsedInput(); p.text = "Task \($0) " + String(repeating: "word ", count: 50); return p }); await store.settled(); fake.asked = []
        fake.answers = [.failure(.tooLong), .success(#"{"reply":"ok","actions":[]}"#)]; _ = try await store.plan("what is next?", seeing: [.everything])
        #expect(fake.asked.count == 2 && fake.asked.allSatisfy { $0.user.hasSuffix("They say now: what is next?") } && fake.asked[1].user.count < fake.asked[0].user.count && fake.asked[0].user.count < 20_000)
        #expect(AIAssistant.parts(String(repeating: "line\n", count: 3000)).count == 3 && AIAssistant.parts("a\nb") == ["a\nb"] && AIAssistant.parts(" \n").isEmpty)
    }

    @Test(arguments: ["Added it.", "Gym task added for Monday.", "Tasks 2 and 3 moved to Saturday.", "Got it, invoice set to urgent.", "Sure, I've added a reminder.", "Got it, I'll remind you in 2 hours."]) func nothingSoundsDoneTooEarly(_ s: String) { #expect(AIAssistant.soundsDone(s)) }
    @Test(arguments: ["I’d move two tasks to Friday.", "Here is a plan with one new task.", "Two changes: a set of tasks for Monday."]) func plansSoundLikePlans(_ s: String) { #expect(!AIAssistant.soundsDone(s)) }

    /// It said "scheduled" and nothing was.
    @Test func wordsAloneAreNotTakenForAChange() async throws {
        store.updateSettings { $0.aiTimes = false; $0.aiLabels = false }; let chat = AIChat(); fake.asked = []
        fake.answers = [.success(#"{"reply":"Sure, I’ll remind you.","actions":[]}"#), .success(#"{"reply":"Done!","actions":[{"action":"remind","tasks":[9]}]}"#)]
        await say(chat, "remind me every friday"); #expect(chat.messages.last?.note == "Nothing was added or changed.")
        await say(chat, "so it is scheduled"); #expect(fake.asked[1].user.contains("You: I’ll remind you. [suggested nothing, so nothing was added or changed]"))
        #expect(chat.messages.last?.text.hasPrefix("I couldn’t turn that into a change.") == true && chat.messages.last?.note != nil && store.rules.isEmpty)
    }

    @Test func aQuestionGetsAnAnswer() async throws {
        fake.answers = [.success(#"{"reply":"Sure! Start with task 1: Write the notes.","actions":[]}"#)]; #expect(try await store.plan("what first?", seeing: [.everything]).reply == "Start with Write the notes.") // that number is only for AI
        fake.answers = [.success(#"{"reply":"Nothing is due today.","actions":[]}"#)]; let plan = try await store.plan("what's due?", seeing: [.everything]); #expect(plan == AIPlan(reply: "Nothing is due today.", steps: []))
        fake.answers = [.success("{}"), .success("{}")]; await #expect(throws: AIError.badAnswer) { try await store.plan("hm", seeing: [.everything]) }
    }

    @Test func theWordsStayWhenTheDayIsNotUsed() async throws {
        store.updateSettings { $0.aiWording = true; $0.aiTimes = false }; await store.settled()
        await add("hav a review tomoz", #"{"date":"2026-12-18","when":"tomoz","text":"Have a review tomoz"}"#); let (_, c) = try await only("Have a review tomoz"); #expect(c.day == today)
        #expect(fake.asked.last?.system.contains("and any words about when it is") == true)
    }

    @Test func wordsForTheDayLeaveTheText() async throws {
        await add("review with Claude the morning after next", #"{"date":"2026-12-19","when":"the morning after next"}"#); var (_, c) = try await only("review with Claude"); #expect(c.day == today.adding(days: 2)) // wording is off
        store.undo(); await store.settled(); _ = try await only("review with Claude the morning after next")
        await add("ship it whenever", #"{"date":"2020-01-01","when":"whenever"}"#); _ = try await only("ship it whenever") // no usable day, so nothing goes
        await add("someday soonish", #"{"date":"2026-12-20","when":"someday soonish"}"#); _ = try await only("someday soonish") // nothing would be left
        store.updateSettings { $0.aiWording = true }; await store.settled()
        await add("tomoz: hav a review", #"{"date":"2026-12-18","when":"tomoz","text":"Tomorrow: Have a review"}"#); (_, c) = try await only("Have a review"); #expect(c.day == today.adding(days: 1))
        await add("pay bil #7 day aftr tmoz", #"{"date":"2026-12-19","when":"day aftr tmoz","text":"Pay bill #7"}"#); _ = try await only("Pay bill #7")
    }

    @Test(arguments: ["Fix the bug", "", "Fix #482 and then write a long report about it that nobody has asked for at any point in time"]) func aWordingThatLosesOrAddsTooMuchIsIgnored(_ answer: String) async throws {
        store.updateSettings { $0.aiWording = true }; await store.settled()
        await add("fix bug #482", "{\"text\":\"\(answer)\"}"); _ = try await only("fix bug #482")
    }

    @Test func brainDumpAddsInOneStep() async throws {
        fake.answers = [.success(#"{"tasks":[{"text":" Email  Priya ","priority":"high","date":"2026-12-18","time":"09:30"},{"text":""},{"text":"Book room","date":"2026-12-18"},{"text":"Tidy","priority":"weird"}]}"#)]
        let found = try #require(await ai.run("", { try await $0.tasks(from: "notes", labels: []) }))
        #expect(found.map(\.text) == ["Email Priya", "Book room", "Tidy"] && found[0].priority == .high && found[2].priority == nil)
        store.addAll(found); await store.settled()
        #expect(store.board.count == 2 && store.notice?.text == "Added 3 tasks")
        store.undo(); await store.settled(); #expect(store.board.isEmpty)
        store.redo(); await store.settled(); #expect(store.board.flatMap(\.tasks).count == 3)
    }

    @Test func stepsSitUnderTheirTaskAndMoveWithIt() async throws {
        store.updateSettings { $0.aiTimes = false; $0.aiLabels = false }; await add("Launch"); clock.now += 1; await add("After"); let id = store.board[0].tasks[0].id
        fake.answers = [.success(#"{"steps":["Write","Test","Ship"]}"#)]; await store.breakIntoSteps(id); await store.settled()
        #expect(store.board[0].tasks.map(\.text) == ["Launch", "Write", "Test", "Ship", "After"] && store.board[0].tasks[1].parentID == id)
        store.move([id], to: today.adding(days: 1)); await store.settled()
        #expect(store.board.first { $0.card.day == today }?.tasks.map(\.text) == ["After"])
        store.deleteTask(id); await store.settled(); #expect(store.board.count == 1)
    }

    @Test func aFailureSaysWhyAndChangesNothing() async throws {
        store.updateSettings { $0.aiTimes = false }; await add("Launch"); fake.answers = [.failure(.busy)]
        await store.breakIntoSteps(store.board[0].tasks[0].id); await store.settled()
        #expect(store.board[0].tasks.count == 1 && store.notice?.text == AIError.busy.message("Groq") && ai.busy == nil)
    }
}

/// The file goes only when the Keychain really has the key.
@Test func theKeyMovesFromTheFile() throws {
    final class Broken: SecretStoring, @unchecked Sendable { func read() -> String? { nil }; func save(_ s: String?) throws { throw CocoaError(.fileWriteUnknown) } }
    let folder = FileManager.default.temporaryDirectory.appending(path: "daykeep-\(UUID())"), file = folder.appending(path: "groq-key"); try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: folder) }
    func there() -> Bool { FileManager.default.fileExists(atPath: file.path) }
    try Data("made-up-key".utf8).write(to: file); #expect(MovedKey(Broken(), from: folder).read() == "made-up-key" && there()) // it still works, and nothing is lost
    let chain = FakeSecrets(); #expect(MovedKey(chain, from: folder).read() == "made-up-key" && chain.secret == "made-up-key" && !there())
    #expect(MovedKey(chain, from: folder).read() == "made-up-key"); try MovedKey(chain, from: folder).save(nil); #expect(chain.secret == nil)
    try Data("old".utf8).write(to: file); try MovedKey(chain, from: folder).save("new"); #expect(chain.secret == "new" && !there())
}

/// The real Keychain, with an entry of its own that is removed again.
@Test func theKeychainKeepsAKey() throws {
    let k = Keychain(app: "com.daykeep.selftest.\(UUID().uuidString)"); defer { try? k.save(nil) }
    #expect(k.read() == nil); try k.save("made-up \"key\" \\ $1"); #expect(k.read() == "made-up \"key\" \\ $1"); try k.save("second"); #expect(k.read() == "second"); try k.save(nil); #expect(k.read() == nil)
}

@Test func keyFileIsPrivate() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "daykeep-\(UUID())"); try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let k = KeyFile(folder: folder); #expect(k.read() == nil); try k.save(nil)
    try k.save("one"); try k.save("two"); #expect(KeyFile(folder: folder).read() == "two")
    #expect(try FileManager.default.attributesOfItem(atPath: k.url.path)[.posixPermissions] as? Int == 0o600)
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["ai-key"])
    try k.save(nil); #expect(k.read() == nil)
    try Data("gsk_old\n".utf8).write(to: folder.appending(path: "groq-key")); #expect(k.read() == "gsk_old") // from before 4.0
    try k.save("new"); #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["ai-key"] && k.read() == "new")
}

/// Stands in for a service on the internet. Answers in turn; the last one stays.
final class StubServer: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var replies: [(Int, String)] = [], headers: [String: String] = [:], failure: URLError?, asked: [(request: URLRequest, body: [String: Any])] = []
    override class func canInit(with _: URLRequest) -> Bool { true }
    override class func canonicalRequest(for r: URLRequest) -> URLRequest { r }
    override func startLoading() {
        var body = Data()
        if let s = request.httpBodyStream { s.open(); var b = [UInt8](repeating: 0, count: 4096); while case let n = s.read(&b, maxLength: 4096), n > 0 { body.append(contentsOf: b[..<n]) } }
        Self.asked.append((request, (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]))
        if let f = Self.failure { client?.urlProtocol(self, didFailWithError: f); return }
        let (code, text) = Self.replies.count > 1 ? Self.replies.removeFirst() : Self.replies[0]
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: Self.headers)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(text.utf8)); client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@Suite(.serialized) struct ServiceTests {
    let session: URLSession
    init() { let c = URLSessionConfiguration.ephemeral; c.protocolClasses = [StubServer.self]; session = URLSession(configuration: c); StubServer.failure = nil; StubServer.headers = [:]; StubServer.asked = []; StubServer.replies = [(200, "{}")] }
    func open(_ s: AIService, _ address: String = "") -> OpenAIProvider { OpenAIProvider(AISetup(service: s, address: address, key: "k", model: "m"), session: session, pause: { Self.waits.append($0) }) }
    nonisolated(unsafe) static var waits: [Double] = []
    let shape = AIShape.object(["a": .maybe])
    var claude: ClaudeProvider { ClaudeProvider(AISetup(service: .claude, key: "k", model: "m"), session: session, pause: { Self.waits.append($0) }) }
    var last: (request: URLRequest, body: [String: Any]) { StubServer.asked.last! }

    @Test(arguments: [(AIService.openAI, "https://api.openai.com/v1/chat/completions"), (.gemini, "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions"), (.groq, "https://api.groq.com/openai/v1/chat/completions"), (.openRouter, "https://openrouter.ai/api/v1/chat/completions"), (.xAI, "https://api.x.ai/v1/chat/completions"), (.mistral, "https://api.mistral.ai/v1/chat/completions"), (.deepSeek, "https://api.deepseek.com/chat/completions"), (.other, "http://localhost:11434/v1/chat/completions")])
    func servicesLikeOpenAI(_ s: AIService, _ url: String) async throws {
        StubServer.replies = [(200, #"{"choices":[{"message":{"content":"{\"steps\":[\"a\"]}"}}]}"#)]
        #expect(try await open(s, "http://localhost:11434/v1").answer(system: "s", user: "u", shape: shape) == Data(#"{"steps":["a"]}"#.utf8))
        #expect(last.request.url?.absoluteString == url && last.request.value(forHTTPHeaderField: "Authorization") == "Bearer k" && last.body["model"] as? String == "m")
        let form = last.body["response_format"] as? [String: Any], exact = form?["json_schema"] as? [String: Any]
        #expect(form?["type"] as? String == (s == .deepSeek ? "json_object" : "json_schema") && (s == .deepSeek || (exact?["strict"] as? Bool == true && ((exact?["schema"] as? [String: Any])?["required"] as? [String]) == ["a"])) && (last.body["temperature"] != nil) == (s == .groq))
    }

    @Test func claudeHasItsOwnWay() async throws {
        StubServer.replies = [(200, #"{"content":[{"type":"thinking","thinking":"{no}"},{"type":"text","text":"Here you are:\n```json\n{\"a\":1}\n```"}]}"#)]
        #expect(try await claude.answer(system: "s", user: "u", shape: shape) == Data(#"{"a":1}"#.utf8))
        #expect(last.request.url?.absoluteString == "https://api.anthropic.com/v1/messages" && last.request.value(forHTTPHeaderField: "x-api-key") == "k" && last.request.value(forHTTPHeaderField: "anthropic-version") == "2026-10-21" && last.request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(((last.body["output_config"] as? [String: Any])?["format"] as? [String: Any])?["type"] as? String == "json_schema")
        #expect(last.body["temperature"] == nil && last.body["max_tokens"] as? Int == 8000 && (last.body["system"] as? String)?.hasPrefix("s") == true && (last.body["messages"] as? [[String: String]])?.map { $0["role"] } == ["user"])
        StubServer.replies = [(200, #"{"data":[{"id":"claude-opus-5-6"},{"id":"claude-haiku-5-5"}]}"#)]; #expect(try await claude.models() == ["claude-opus-5-6", "claude-haiku-5-5"])
    }

    @Test func aModelWithoutJSONModeIsAskedPlainly() async throws {
        // First an exact schema, then any JSON, then plain words. What worked is remembered.
        StubServer.replies = [(400, #"{"error":"json_schema is not supported"}"#), (400, #"{"error":"response_format is not supported"}"#), (200, #"{"choices":[{"message":{"content":"Sure! {\"a\":1}"}}]}"#)]
        #expect(try await open(.other, "https://x.test/v1").answer(system: "", user: "", shape: shape) == Data(#"{"a":1}"#.utf8) && StubServer.asked.count == 3 && last.body["response_format"] == nil)
        _ = try await open(.other, "https://x.test/v1").answer(system: "", user: "", shape: shape); #expect(StubServer.asked.count == 4 && last.body["response_format"] == nil)
    }

    /// A full minute limit is waited for. A full day limit is told, with how long it takes.
    @Test func limitsAndShortProblems() async throws {
        let good = (200, #"{"choices":[{"message":{"content":"{}"}}]}"#); Self.waits = []
        StubServer.headers = ["Retry-After": "7"]; StubServer.replies = [(429, "{}"), good]; _ = try await open(.groq).answer(system: "", user: "", shape: shape); #expect(Self.waits == [7.5])
        StubServer.headers = ["Retry-After": "850"]; StubServer.replies = [(429, "{}")]; StubServer.asked = []; await #expect(throws: AIError.limit(850)) { try await open(.groq).answer(system: "", user: "", shape: shape) }; #expect(StubServer.asked.count == 1)
        #expect(AIError.limit(850).message("Groq").contains("in about 15 minutes") && AIError.limit(7200).message("Groq").contains("2 hours"))
        StubServer.headers = [:]; StubServer.replies = [(503, "{}"), good]; _ = try await open(.groq).answer(system: "", user: "", shape: shape)
        StubServer.replies = [(429, #"{"error":{"code":"insufficient_quota"}}"#)]; await #expect(throws: AIError.noCredit) { try await open(.openAI).answer(system: "", user: "", shape: shape) }
        StubServer.replies = [(413, "{}")]; await #expect(throws: AIError.tooLong) { try await open(.groq).answer(system: "", user: "", shape: shape) }
        StubServer.asked = []; StubServer.replies = [(400, #"{"error":{"code":"json_validate_failed"}}"#)]; await #expect(throws: AIError.badAnswer) { try await open(.groq).answer(system: "", user: "", shape: shape) }; #expect(StubServer.asked.count == 1) // a slip, not a missing ability
    }

    @Test func onlyChatModels() async throws {
        StubServer.replies = [(200, #"{"data":[{"id":"openai/gpt-oss-20b","active":true,"context_window":131072},{"id":"whisper-large-v3","active":true,"context_window":448},{"id":"meta-llama/llama-prompt-guard-2-86m","context_window":512},{"id":"old","active":false,"context_window":131072}]}"#)]
        #expect(try await open(.groq).models() == ["openai/gpt-oss-20b"])
        StubServer.replies = [(200, #"{"data":[{"id":"models/gemini-3-flash"},{"id":"models/gemini-embedding-001"},{"id":"models/imagen-4"},{"id":"models/gemini-3-pro-image-preview"}]}"#)]; #expect(try await open(.gemini).models() == ["gemini-3-flash"])
        StubServer.replies = [(200, #"{"data":[{"id":"gpt-6.1-mini"},{"id":"gpt-realtime-2"},{"id":"text-embedding-3-small"},{"id":"o5"},{"id":"omni-moderation-latest"},{"id":"gpt-4o-transcribe"}]}"#)]; #expect(try await open(.openAI).models() == ["gpt-6.1-mini", "o5"])
        StubServer.asked = []; StubServer.replies = [(401, "{}")]; await #expect(throws: AIError.badKey) { try await open(.openRouter).models() }; #expect(last.request.url?.path == "/api/v1/key") // its list is public, so the key is checked first
    }

    @Test(arguments: [(401, "{}", AIError.badKey), (400, #"[{"error":{"message":"Please pass a valid API key"}}]"#, .badKey), (400, #"{"error":"Incorrect API key provided."}"#, .badKey), (429, "{}", .busy), (529, "{}", .busy), (402, "{}", .noCredit), (404, "{}", .badModel), (400, "{}", .badAnswer), (503, "{}", .server(503)), (200, "{}", .badAnswer)])
    func whatGoesWrong(_ code: Int, _ text: String, _ e: AIError) async { StubServer.replies = [(code, text)]; await #expect(throws: e) { try await open(.gemini).answer(system: "", user: "", shape: shape) }; await #expect(throws: e) { try await claude.answer(system: "", user: "", shape: shape) } }

    @Test func networkProblems() async {
        StubServer.failure = URLError(.timedOut); await #expect(throws: AIError.tooSlow) { try await open(.groq).models() }
        StubServer.failure = URLError(.notConnectedToInternet); await #expect(throws: AIError.offline) { try await claude.models() }
        #expect(AIClient.session.configuration.timeoutIntervalForResource == 45 && AIClient.session.configuration.urlCache?.diskCapacity ?? 0 == 0)
    }

    @Test func keysSayWhoseTheyAre() {
        for (k, s) in [("sk-ant-api03-x", AIService.claude), ("sk-or-v1-x", .openRouter), ("sk-proj-x", .openAI), ("gsk_x", .groq), ("AIzaSyx", .gemini), ("xai-x", .xAI)] { #expect(AIService.of(key: k) == s) }
        #expect(AIService.of(key: "sk-12345") == nil && AIService.of(key: "") == nil) // could be DeepSeek or an old OpenAI key
        #expect(AIService.checked(address: " https://ai.example.com/v1/ ") == "https://ai.example.com/v1" && AIService.checked(address: "http://localhost:11434/v1") != nil)
        for bad in ["http://ai.example.com/v1", "ftp://x", "", "ai.example.com", "https://me:pw@x.com/v1", "http://localhost.evil.com/v1"] { #expect(AIService.checked(address: bad) == nil, "\(bad)") }
    }

    @MainActor @Test func theFirstModelIsASmallNewOne() {
        #expect(AIController.usual(["claude-opus-5-6", "claude-haiku-4-5-20251001", "claude-haiku-5-5"]) == "claude-haiku-5-5" && AIController.usual(["gemini-2.5-flash", "gemini-3-flash", "gemini-3-flash-lite", "gemini-3-pro"]) == "gemini-3-flash")
        #expect(AIController.usual(["llama-x", "openai/gpt-oss-20b"]) == "openai/gpt-oss-20b" && AIController.usual(["openai/gpt-oss-20b", "openai/gpt-oss-120b"]) == "openai/gpt-oss-120b" && AIController.usual(["a", "b"]) == "a" && AIController.usual([]) == nil)
    }
}

@MainActor struct ServiceChoiceTests {
    final class Seen: @unchecked Sendable { var setups: [AISetup] = [] }
    @Test func theServiceIsRemembered() async throws {
        let repo = try SQLiteRepository(url: nil), store = DaykeepStore(repository: repo, clock: FixedClock()), secrets = FakeSecrets(), seen = Seen(), f = FakeAI(); store.start(); await store.settled()
        let ai = AIController(store: store, secrets: secrets) { seen.setups.append($0); return f }; store.ai = ai
        await #expect(throws: AIError.unknownKey) { try await ai.connect("mystery") }; await #expect(throws: AIError.badAddress) { try await ai.connect("k", service: .other, address: "http://far.away") }; #expect(!ai.isOn && seen.setups.isEmpty)
        try await ai.connect("sk-ant-1"); await store.settled(); #expect(store.settings.aiService == .claude && ai.name == "Claude")
        try await ai.connect("", service: .other, address: "http://localhost:11434/v1/"); await store.settled(); #expect(ai.isOn && ai.name == "localhost" && store.settings.aiAddress == "http://localhost:11434/v1" && seen.setups.last?.address == "http://localhost:11434/v1")
        let again = DaykeepStore(repository: repo, clock: FixedClock()); again.start(); await again.settled(); let later = AIController(store: again, secrets: secrets) { _ in f }; #expect(later.isOn && again.settings.aiService == .other)
        try ai.disconnect(); await store.settled(); #expect(!ai.isOn && store.settings.aiService == nil && secrets.secret == nil)
    }

    @Test func aGroqKeyFromBefore4KeepsWorking() throws {
        let s = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"aiModel":"openai/gpt-oss-20b"}"#.utf8)); #expect(s.aiService == .groq && s.aiModel == "openai/gpt-oss-20b")
        #expect(try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8)).aiService == nil)
        var t = s; t.aiService = .gemini; #expect(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(t)) == t)
    }
}
