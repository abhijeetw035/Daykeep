import DaykeepDomain
import Foundation
import Testing
@testable import DaykeepServices

/// A made-up board, to see exactly what each question sends.
@MainActor func sampleBoard() async throws -> (DaykeepStore, FakeAI, FixedClock) {
    let clock = FixedClock(), store = DaykeepStore(repository: try SQLiteRepository(url: nil), clock: clock), fake = FakeAI(); clock.now = LocalDate("2026-12-16")!.at(TimeOfDay(10)!, calendar: cal); store.start(); await store.settled()
    store.updateSettings { $0.aiTimes = false; $0.aiLabels = false; $0.standupAt = TimeOfDay(10, 30)! }
    for t in ["PR #310 Invoices @work", "PR #312 Invoices export @work", "Renew the passport @home"] { store.add(t); await store.settled(); clock.now += 1 }
    for t in store.board.flatMap(\.tasks) where t.text.hasPrefix("PR") { store.toggle(t.id); await store.settled() }
    clock.now = DaykeepServicesTests.now; store.start(); await store.settled()
    for t in ["Fix the login timeout @work !high", "Test on staging @work", "Buy milk @home", "Call the dentist tomorrow at 3pm @home", "Send the quote to Acme next monday @work", "Yoga every monday at 7am @home"] { store.add(t); await store.settled(); clock.now += 1 }
    for var l in store.labels { l.keywords = l.name == "work" ? ["deploy", "acme"] : ["family"]; store.updateLabel(l); await store.settled() }
    let secrets = FakeSecrets(); secrets.secret = "k"; store.updateSettings { $0.aiService = .groq; $0.aiModel = "x" }; await store.settled()
    store.ai = AIController(store: store, secrets: secrets) { _ in fake }
    return (store, fake, clock)
}
@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["SENT"] != nil)) func showWhatIsSent() async throws {
    for (q, kind) in [("how do I say this in standup?", AIChat.Kind.ask), ("move the dentist to monday", .ask), ("Plan my day", .planDay)] {
        let (store, fake, _) = try await sampleBoard(), chat = AIChat(); fake.answers = [.success(#"{"reply":"ok","actions":[]}"#)]; if kind == .ask { chat.draft = q; chat.send(store) } else { chat.ask(q, kind, in: store) }; await chat.task?.value
        let a = fake.asked.first; print("SENT ===== \(q)\n\(a?.user ?? "nothing")\nLABELS \(a?.system.split(separator: "\n").first { $0.contains("Labels:") } ?? "-")\nSENT end")
    }
}

/// Only what the tags show, what you typed and this chat may leave your Mac.
@MainActor struct TagTests {
    static let all = ["Renew the passport", "Send the quote", "Call the dentist", "Fix the login", "Test on staging", "Buy milk", "Yoga", "Invoices"]
    func ask(_ store: DaykeepStore, _ fake: FakeAI, _ chat: AIChat, _ q: String, _ kind: AIChat.Kind? = nil, answer: String = #"{"reply":"ok","actions":[]}"#) async -> String {
        fake.asked = []; fake.answers = [.success(answer)]
        if let kind { chat.ask(q, kind, in: store) } else { chat.draft = q; chat.send(store) }
        await chat.task?.value; await store.settled(); return fake.asked.map { $0.system + "\n" + $0.user }.joined()
    }
    func tasks(in sent: String) -> [String] { Self.all.filter(sent.contains) }
    func names(_ store: DaykeepStore, _ t: [AITag]) -> [String] { t.map(store.name) }

    @Test func onlyWhatTheTagsShowIsSent() async throws {
        let (store, fake, _) = try await sampleBoard(), today = ["Fix the login", "Test on staging", "Buy milk"], card = { (d: LocalDate) in AITag.day(d) }
        for (tags, sent) in [([.today], today), ([], []), ([.leftOver], ["Renew the passport"]), ([card(LocalDate("2026-12-18")!)], ["Call the dentist"]), ([.repeats], ["Yoga"]), ([.standup], ["Fix the login", "Test on staging", "Invoices"]), ([.today, .leftOver], ["Renew the passport"] + today), ([.everything], Self.all.dropLast())] as [([AITag], [String])] {
            let chat = AIChat(); chat.remove(.today); tags.forEach(chat.add)
            let s = await ask(store, fake, chat, "what is this"); #expect(tasks(in: s) == sent, "\(names(store, tags))"); #expect(chat.messages[0].tags == tags)
            #expect(!s.contains("deploy") && !s.contains("family") && s.contains("work (for work); home (not for work)")) // never the keywords
        }
        let chat = AIChat(); #expect(tasks(in: await ask(store, fake, chat, "Plan my day", .planDay)) == today && chat.messages[0].tags == [.today])
        chat.add(.everything); #expect(tasks(in: await ask(store, fake, chat, "Plan my day", .planDay)) == today) // also when more is shown
        #expect(tasks(in: await ask(store, fake, AIChat(), "email Priya", .brainDump, answer: #"{"tasks":[]}"#)).isEmpty)
    }

    @Test func theStandupIsNeverPasted() async throws {
        let (store, fake, _) = try await sampleBoard(), chat = AIChat(), said = #"{"done":"Yesterday I finished two Invoices PRs.","next":"Today I'm fixing the login timeout.","blocked":""}"#
        chat.draft = "how do I say this in standup?"; #expect(chat.named(store) == [.standup])
        let s = await ask(store, fake, chat, "how do I say this in standup?", answer: said)
        #expect(chat.messages[0].tags == [.standup] && chat.messages[1].text.hasPrefix("Yesterday I finished two Invoices PRs.") && chat.messages[1].copies && chat.tags == [.today])
        #expect(s.contains("finished 2 PRs about Invoices") && !s.contains("#310") && !s.contains("Buy milk")) // home isn't in a standup
        let more = await ask(store, fake, chat, "shorter", answer: said); #expect(more.contains("They now say: shorter.\nYour last version was:\nYesterday I finished two Invoices PRs.") && chat.messages[2].tags == [.standup])
        // The same words about something else are a normal question.
        #expect(!DaykeepStore.isAboutStandup("standup every weekday 10:25") && !DaykeepStore.isAboutStandup("remind me about standup") && !DaykeepStore.isFollowUp("make the report task shorter by moving it to monday and tuesday, with all the numbers in it please"))
        chat.draft = "how do I say this in standup?"; chat.remove(.standup); #expect(chat.named(store).isEmpty) // you can take it away before sending
    }

    /// The field shows exactly what goes, also when only the standup goes.
    @Test func theFieldShowsWhatIsSent() async throws {
        let (store, fake, _) = try await sampleBoard(), chat = AIChat(); #expect(chat.showing(store) == [.today])
        for (text, shown) in [("how do I say this in standup?", [AITag.standup]), ("what is first?", [.today]), ("Done\n• a\n\nNext\n• b", [])] {
            let c = AIChat(); c.draft = text; #expect(c.showing(store) == shown, "\(text)"); _ = await ask(store, fake, c, text); #expect(c.messages[0].tags == shown)
        }
        chat.draft = "how do I say this in standup?"; chat.remove(.standup); #expect(chat.showing(store) == [.today]) // taken away, so it is an ordinary question
        chat.draft = "move the dentist to monday"; #expect(names(store, chat.showing(store)) == ["Today", "Call the dentist"]); chat.dumping = true; #expect(chat.showing(store).isEmpty)
    }

    static func answer(_ done: String, _ next: String = "Today I'm fixing the login timeout and testing on staging.") -> String { "{\"done\":\"\(done)\",\"next\":\"\(next)\",\"blocked\":\"\"}" }

    /// Shorter is shorter, or it says so. It is asked once more at most.
    @Test func shorterIsReallyShorter() async throws {
        let (store, fake, _) = try await sampleBoard(), chat = AIChat(), long = Self.answer("Yesterday I finished two Invoices PRs."), short = Self.answer("Yesterday: two Invoices PRs.", "Today: the login timeout.")
        _ = await ask(store, fake, chat, "write my standup", answer: long); let first = chat.messages[1].text; #expect(chat.messages[1].isStandup && chat.messages[1].intro == "Here’s a short version, about 5 seconds:")
        func shorter(_ answers: [String]) async -> (AIChat.Message, Int) { fake.asked = []; fake.answers = answers.map { .success($0) }; chat.follow("Shorter", store); await chat.task?.value; return (chat.messages.last!, fake.asked.count) }
        var (m, n) = await shorter([long, long, short]); #expect(m.text == "This is already short." && !m.copies && n == 2 && fake.asked[1].user.contains("must have at most"))
        (m, n) = await shorter([long, short]); #expect(m.copies && n == 2 && StandupBrief.words(m.text) <= StandupBrief.words(first) * 4 / 5) // still about the text before the remark
        #expect(fake.asked[0].user.contains("They now say: Shorter.") && chat.messages.last { $0.from == .you }?.tags == [.standup])
    }

    @Test func aMessageGetsItsBox() async throws {
        let (store, fake, _) = try await sampleBoard(), chat = AIChat()
        _ = await ask(store, fake, chat, "write Ana that the demo moved to friday", answer: #"{"actions":[],"needs":null,"draft":"Hi Ana, the demo moved to Friday.\nSee you there!","reply":"Here's a message for Ana:"}"#)
        var m = chat.messages[1]; #expect(m.copies && !m.isStandup && m.text == "Hi Ana, the demo moved to Friday.\nSee you there!" && m.intro == "Here's a message for Ana:" && m.rows.isEmpty && m.note == nil)
        let sent = await ask(store, fake, chat, "shorter", answer: #"{"text":"Ana, the demo is on Friday."}"#); m = chat.messages[3]
        #expect(m.copies && m.text == "Ana, the demo is on Friday." && tasks(in: sent).isEmpty && chat.messages[2].tags.isEmpty) // only that text goes
        fake.answers = [.success(#"{"text":"Dear Ana, I would like to tell you that the demo is on Friday."}"#), .success(#"{"text":"Dear Ana, I would like to tell you that the demo is on Friday."}"#)]; fake.asked = []
        chat.follow("Shorter", store); await chat.task?.value; #expect(chat.messages.last?.text == "This is already short." && fake.asked.count == 2)
    }

    /// AI's words go on the card, and the full list is never lost.
    @Test func theCardGoesBackToItsList() async throws {
        let (store, _, _) = try await sampleBoard(), list = await store.standup().text
        store.putOnStandup("Yesterday I finished two PRs."); await store.settled(); #expect(store.standupEdit == "Yesterday I finished two PRs." && store.standupSpoken)
        #expect(await store.standupNotes() == list && list.contains("#310")) // AI still gets the list, not its own words
        store.undo(); await store.settled(); #expect(store.standupEdit == nil && !store.standupSpoken)
        store.redo(); await store.settled(); store.standupBackToList(); await store.settled(); #expect(store.standupEdit == nil)
        store.undo(); await store.settled(); #expect(store.standupEdit != nil)
        store.editStandup("mine"); await store.settled(); store.putOnStandup("AI's"); await store.settled(); store.undo(); await store.settled(); #expect(store.standupEdit == "mine" && !store.standupSpoken) // your own notes come back too
    }

    func board() async throws -> (DaykeepStore, FakeAI, UUID) {
        let (store, fake, _) = try await sampleBoard(), id = store.newNote(); store.setText(id, title: "Garden plans", body: ""); await store.settled(); return (store, fake, id)
    }

    /// It once saved "Add this 'test' task to the Daykeep card" as a task on Today.
    @Test func aTaskGoesToTheCardYouName() async throws {
        let (store, _, card) = try await board()
        for text in ["Add this 'test' task to the Garden plans card", "add test to garden plans card", "put test on my Garden plans list please", "in the garden plans card add test", "add to the Garden plans note: test", "add a task called test to the garden plans card."] {
            let p = store.parse(text); #expect(p.card == card && p.text == "test", "\(text) → \(p.text)")
        }
        store.add("add call Sam tomorrow at 3pm to the garden plans card"); await store.settled(); let t = try #require(store.board.first { $0.id == card }?.tasks.first)
        #expect(t.text == "call Sam" && t.remindAt == today.adding(days: 1).at(TimeOfDay(15)!, calendar: cal) && store.notice?.text == "Added to Garden plans")
        store.undo(); await store.settled(); #expect(store.board.first { $0.id == card }?.tasks.isEmpty == true)
        // Ordinary tasks stay as they are.
        for text in ["Add dark mode to Garden plans", "buy a card for Leo", "write the list of guests", "add test to the Nowhere card", "add it to the garden plans card"] { let p = store.parse(text); #expect(p.card == nil && p.text == text, "\(text)") }
        // Two cards with that name: no guess.
        store.setText(store.newNote(), title: "garden plans", body: ""); await store.settled(); #expect(store.parse("add test to the garden plans card").card == nil)
    }

    @Test func aiPutsTasksOnCards() async throws {
        let (store, fake, card) = try await board(), chat = AIChat()
        chat.draft = "add test to the garden plans card"; #expect(names(store, chat.showing(store)) == ["Today", "Garden plans"])
        for given in [#","card":"Garden plans""#, #","card":null"#] { // also when AI forgets which card
            _ = await ask(store, fake, chat, "add test to the garden plans card", answer: "{\"reply\":\"ok\",\"actions\":[{\"action\":\"add\",\"text\":\"test\",\"date\":null\(given)}]}")
            let m = try #require(chat.messages.last), p = try #require(m.rows.first?.adding); #expect(m.rows.count == 1 && store.details(p) == "Garden plans card")
            chat.agree(m.id, store); await store.settled(); #expect(store.board.first { $0.id == card }?.tasks.map(\.text) == ["test"]); store.undo(); await store.settled()
        }
        let milk = store.board.flatMap(\.tasks).first { $0.text == "Buy milk" }!.id, n = 1 + (store.board.filter { $0.card.day == today }.flatMap(\.open).firstIndex { $0.id == milk } ?? 0)
        _ = await ask(store, fake, chat, "move the milk to my garden plans card", answer: "{\"reply\":\"ok\",\"actions\":[{\"action\":\"move\",\"tasks\":[\(n)],\"card\":\"Garden plans\"}]}")
        let m = try #require(chat.messages.last); #expect(m.rows.map(\.words) == ["Move “Buy milk” to the Garden plans card"]); chat.agree(m.id, store); await store.settled(); #expect(store.board.first { $0.id == card }?.tasks.map(\.text) == ["Buy milk"])
    }

    /// The words while it works are true, and Stop gives your text back.
    @Test func itSaysWhatItDoes() async throws {
        let (store, _, _) = try await sampleBoard(), chat = AIChat()
        for (text, tags, words) in [("what is first?", [AITag.today], "Looking at today’s 3 tasks"), ("what is first?", [], "Thinking"), ("what is first?", [.today, .leftOver], "Looking at 4 tasks"), ("how do I say this in standup?", [.today], "Reading your standup")] {
            chat.startOver(); chat.remove(.today); tags.forEach(chat.add); chat.draft = text; chat.send(store); #expect(chat.waiting && chat.doing == words); chat.stop(); #expect(!chat.waiting && chat.draft == text && chat.messages.isEmpty)
        }
        chat.startOver(); chat.draft = ""; chat.ask("Plan my day", .planDay, in: store); #expect(chat.doing == "Looking at today’s 3 tasks"); chat.stop(); #expect(chat.draft.isEmpty)
    }

    /// One sentence on what went wrong, and the text is kept.
    @Test func errorsAreOneSentence() async throws {
        for e in [AIError.badKey, .unknownKey, .badAddress, .noModels, .busy, .limit(900), .noCredit, .offline, .tooSlow, .tooLong, .badAnswer, .badModel, .server(500)] {
            let s = e.message("Groq"); #expect(s.hasSuffix(".") && s.dropLast().range(of: ". ") == nil, "\(s)")
        }
        let (store, fake, _) = try await sampleBoard(), chat = AIChat(); fake.answers = [.failure(.offline)]; chat.draft = "what is first?"; chat.send(store); await chat.task?.value
        #expect(chat.messages.map(\.from) == [.you, .problem] && chat.messages[0].text == "what is first?")
        fake.answers = [.success(#"{"reply":"The login.","actions":[]}"#)]; chat.tryAgain(store); await chat.task?.value; #expect(chat.messages.map(\.text) == ["what is first?", "The login."])
    }

    @Test func namesAreFoundWhileTyping() async throws {
        let (store, _, _) = try await sampleBoard(), chat = AIChat()
        store.setText(store.newNote(), title: "Ideas", body: "a boat"); await store.settled()
        func found(_ s: String) -> [String] { chat.draft = s; return names(store, chat.named(store)) }
        #expect(found("move the dentist to friday") == ["Call the dentist"] && found("move the quote to tomorrow") == ["Send the quote to Acme"] && found("change yoga to 8am") == ["Yoga"])
        #expect(found("what do i have tomorrow?") == ["Tomorrow"] && found("clear my left overs") == ["Left over"] && found("add this to my ideas") == ["Ideas"] && found("show me all my tasks") == ["All open tasks"])
        // Nothing for what is already shown, for new things, or for ordinary words.
        for s in ["finish the login one", "call mom tomorrow at 5pm", "any ideas for lunch?", "make it urgent", "thanks", "buy 3 eggs", "notes from the call:\n- send the quote\n- renew the passport"] { #expect(found(s).isEmpty, "\(s)") }
        chat.draft = "move the dentist to friday"; chat.remove(chat.named(store)[0]); #expect(chat.named(store).isEmpty)
        chat.add(.everything); #expect(chat.tags == [.everything] && found("move the dentist to friday").isEmpty); chat.add(.leftOver); #expect(chat.tags == [.leftOver])
    }

    @Test func itStillKnowsWhatItIsAbout() async throws {
        let (store, fake, _) = try await sampleBoard(), chat = AIChat()
        _ = await ask(store, fake, chat, "is the dentist booked?"); let s = await ask(store, fake, chat, "move it to monday"); #expect(s.contains("Call the dentist [") && chat.messages[2].tags.count == 2)
        #expect(!tasks(in: await ask(store, fake, chat, "buy eggs")).contains("Renew the passport") && chat.tags == [.today])
    }

    /// Without a tag AI knows nothing, says what it needs, and you decide.
    @Test func withNoTagsItAsks() async throws {
        let (store, fake, _) = try await sampleBoard(), chat = AIChat(); chat.remove(.today)
        let s = await ask(store, fake, chat, "what should I do first?", answer: #"{"actions":[],"needs":"today","reply":"I'd have to see today's tasks for that."}"#)
        #expect(tasks(in: s).isEmpty && s.contains("They let you see nothing of their board.") && chat.messages[1].needs == .today && chat.messages[1].note == nil && chat.messages[0].tags.isEmpty)
        fake.asked = []; fake.answers = [.success(#"{"actions":[],"needs":"today","reply":"Start with the login."}"#)]; chat.allow(chat.messages[1].id, store); await chat.task?.value
        #expect(tasks(in: fake.asked[0].user) == ["Fix the login", "Test on staging", "Buy milk"] && fake.asked[0].user.hasSuffix("They say now: what should I do first?"))
        #expect(chat.messages.count == 2 && chat.messages[1].text == "Start with the login." && chat.messages[1].needs == nil && chat.messages[0].tags == [.today] && chat.tags == [.today])
    }

    /// It once said "You have no tasks". Whatever AI says, that is never shown when it just can't see them.
    @Test(arguments: ["You have no tasks on your board.", "Your board is empty.", "I can't see any tasks."]) func notSeeingIsNotHavingNone(_ reply: String) async throws {
        let (store, fake, _) = try await sampleBoard(), chat = AIChat(); chat.remove(.today)
        _ = await ask(store, fake, chat, "what are my tasks?", answer: "{\"actions\":[],\"needs\":null,\"reply\":\"\(reply)\"}"); #expect(chat.messages[1].text.hasPrefix("I can’t see any of your tasks") && chat.messages[1].needs == .today)
        _ = await ask(store, fake, chat, "what is 2 plus 2?", answer: #"{"actions":[],"needs":null,"reply":"Four."}"#); #expect(chat.messages.last?.text == "Four.")
    }

    @Test func answersReadLikeWords() {
        let ai = AIAssistant(provider: FakeAI(), today: today); #expect(ai.friendly("Renew the passport (Wed 2026-12-16, mid, home)\nYoga [every Mon at 7am, mid, home]\nThe quote is on Mon 2026-12-21, the demo (with Ana) on 2026-12-18.") == "Renew the passport\nYoga\nThe quote is on Mon 21 Dec, the demo (with Ana) tomorrow.")
    }

    @Test func thePaletteWaitsWhenYouNameSomethingNew() async throws {
        let (store, fake, _) = try await sampleBoard(), chat = AIChat(); fake.answers = [.success(#"{"reply":"ok","actions":[]}"#)]
        chat.typed("move the dentist to friday", in: store); #expect(chat.messages.isEmpty && chat.draft == "move the dentist to friday"); chat.startOver()
        chat.typed("finish the login one", in: store); await chat.task?.value; #expect(chat.messages.count == 2 && chat.draft.isEmpty)
    }

    /// The small window says what goes, and that is what goes.
    @Test func theWindowTellsTheTruth() async throws {
        let (store, _, _) = try await sampleBoard()
        for tag in store.tagChoices where tag != .standup { let s = await store.sight([tag]); #expect(store.lines(tag).count == s.tasks.count + s.notes.count) }
    }
}

/// The chat with a real AI and the made-up board, only when asked for.
@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["DAYKEEP_LIVE_CHAT"] != nil)) func realChat() async throws {
    let env = ProcessInfo.processInfo.environment, key = try String(contentsOfFile: env["DAYKEEP_LIVE_KEY"]!, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
    let r = Recorder(AISetup(service: .groq, key: key, model: env["DAYKEEP_LIVE_MODEL"]!).provider)
    func talk(_ title: String, _ tags: [AITag], _ lines: [String]) async throws {
        let (store, _, _) = try await sampleBoard(), secrets = FakeSecrets(); secrets.secret = "k"; store.ai = AIController(store: store, secrets: secrets) { _ in r }
        store.setText(store.newNote(), title: "Garden plans", body: ""); await store.settled(); let chat = AIChat(); chat.remove(.today); tags.forEach(chat.add); print("LIVE --- \(title)")
        for l in lines {
            chat.draft = l; chat.send(store); await chat.task?.value; guard let m = chat.messages.last, let q = chat.messages.last(where: { $0.from == .you }) else { continue }
            print("LIVE you [\(q.tags.map(store.name).joined(separator: ", "))]: \(l)\nLIVE ai: \(m.text.replacingOccurrences(of: "\n", with: " / ")) \(m.rows.map(\.words)) \(m.needs.map { "needs \(store.name($0))" } ?? "")")
            if m.needs != nil { chat.allow(m.id, store); await chat.task?.value; print("LIVE after the button: \(chat.messages.last!.text.replacingOccurrences(of: "\n", with: " / "))") }
        }
    }
    if env["DAYKEEP_LIVE_ONLY"] == "look" { // a few requests only
        try await talk("look", [.today], ["how do I say this in standup?", "shorter", "add this 'test' task to the garden plans card"]); print("LIVE requests used: \(r.said.count)"); return
    }
    try await talk("standup", [.today], ["how do I say this in standup?", "shorter", "more casual"])
    try await talk("a task elsewhere", [.today], ["move the dentist to monday"])
    try await talk("no tags", [], ["what are my tasks?"])
    try await talk("no tags", [], ["what should I do first?", "remind me to call Ana tomorrow at 5"])
    try await talk("only today", [.today], ["do I have anything old left?", "which of my tasks is urgent?"])
}
