import DaykeepDomain
import Foundation
import Testing
@testable import DaykeepServices

/// Answers from a list, and remembers what it was asked.
final class FakeAI: AIProvider, @unchecked Sendable {
    var answers: [Result<String, AIError>] = [], asked: [(system: String, user: String)] = [], list = ["model-b", "model-c"], keyWorks = true
    func models() async throws -> [String] { if keyWorks { return list }; throw AIError.badKey }
    func answer(system: String, user: String) async throws -> Data { asked.append((system, user)); return Data(try (answers.isEmpty ? .failure(.offline) : answers.removeFirst()).get().utf8) }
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
        await say(chat, "make it saturday"); #expect(fake.asked[1].user.contains("Earlier in this chat:\nThey: move login\nYou: Moving it. [suggested: Move “Fix login”") && fake.asked[1].user.hasSuffix("They say: make it saturday"))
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
        await add("Fix login"); fake.answers = [.success(#"{"text":"Today I’m fixing the login."}"#)]; await say(chat, "Write my standup", .standup)
        #expect(chat.messages.last?.text == "Today I’m fixing the login." && chat.messages.last?.copies == true && store.standupEdit == nil)
    }

    // MARK: Ask AI

    @Test func aPlanIsOnlyASuggestion() async throws {
        store.updateSettings { $0.aiTimes = false; $0.aiLabels = false }; await add("Fix login @work"); await add("Buy milk"); await add("Old idea"); fake.asked = []
        fake.answers = [.success(#"{"reply":"I’d move two and add one.","actions":[{"action":"move","tasks":[1,2,99],"date":"2026-12-21"},{"action":"add","text":"Demo","date":"2026-12-18","time":"10:00","label":"work"},{"action":"delete","tasks":[3]},{"action":"priority","tasks":[1],"priority":"high"},{"action":"move","tasks":[1],"date":"2020-01-01"},{"action":"explode","tasks":[1]},{"action":"label","tasks":[2],"label":"invented"}]}"#)]
        let plan = try await store.plan("sort it out"); await store.settled()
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

    @Test func aQuestionGetsAnAnswer() async throws {
        fake.answers = [.success(#"{"reply":"Nothing is due today.","actions":[]}"#)]; let plan = try await store.plan("what's due?"); #expect(plan == AIPlan(reply: "Nothing is due today.", steps: []))
        fake.answers = [.success("{}"), .success("{}")]; await #expect(throws: AIError.badAnswer) { try await store.plan("hm") }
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
    nonisolated(unsafe) static var replies: [(Int, String)] = [], failure: URLError?, asked: [(request: URLRequest, body: [String: Any])] = []
    override class func canInit(with _: URLRequest) -> Bool { true }
    override class func canonicalRequest(for r: URLRequest) -> URLRequest { r }
    override func startLoading() {
        var body = Data()
        if let s = request.httpBodyStream { s.open(); var b = [UInt8](repeating: 0, count: 4096); while case let n = s.read(&b, maxLength: 4096), n > 0 { body.append(contentsOf: b[..<n]) } }
        Self.asked.append((request, (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]))
        if let f = Self.failure { client?.urlProtocol(self, didFailWithError: f); return }
        let (code, text) = Self.replies.count > 1 ? Self.replies.removeFirst() : Self.replies[0]
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(text.utf8)); client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@Suite(.serialized) struct ServiceTests {
    let session: URLSession
    init() { let c = URLSessionConfiguration.ephemeral; c.protocolClasses = [StubServer.self]; session = URLSession(configuration: c); StubServer.failure = nil; StubServer.asked = []; StubServer.replies = [(200, "{}")] }
    func open(_ s: AIService, _ address: String = "") -> OpenAIProvider { OpenAIProvider(AISetup(service: s, address: address, key: "k", model: "m"), session: session) }
    var claude: ClaudeProvider { ClaudeProvider(AISetup(service: .claude, key: "k", model: "m"), session: session) }
    var last: (request: URLRequest, body: [String: Any]) { StubServer.asked.last! }

    @Test(arguments: [(AIService.openAI, "https://api.openai.com/v1/chat/completions"), (.gemini, "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions"), (.groq, "https://api.groq.com/openai/v1/chat/completions"), (.openRouter, "https://openrouter.ai/api/v1/chat/completions"), (.xAI, "https://api.x.ai/v1/chat/completions"), (.mistral, "https://api.mistral.ai/v1/chat/completions"), (.deepSeek, "https://api.deepseek.com/chat/completions"), (.other, "http://localhost:11434/v1/chat/completions")])
    func servicesLikeOpenAI(_ s: AIService, _ url: String) async throws {
        StubServer.replies = [(200, #"{"choices":[{"message":{"content":"{\"steps\":[\"a\"]}"}}]}"#)]
        #expect(try await open(s, "http://localhost:11434/v1").answer(system: "s", user: "u") == Data(#"{"steps":["a"]}"#.utf8))
        #expect(last.request.url?.absoluteString == url && last.request.value(forHTTPHeaderField: "Authorization") == "Bearer k" && last.body["model"] as? String == "m")
        #expect((last.body["response_format"] as? [String: String]) == ["type": "json_object"] && (last.body["temperature"] != nil) == (s == .groq))
    }

    @Test func claudeHasItsOwnWay() async throws {
        StubServer.replies = [(200, #"{"content":[{"type":"thinking","thinking":"{no}"},{"type":"text","text":"Here you are:\n```json\n{\"a\":1}\n```"}]}"#)]
        #expect(try await claude.answer(system: "s", user: "u") == Data(#"{"a":1}"#.utf8))
        #expect(last.request.url?.absoluteString == "https://api.anthropic.com/v1/messages" && last.request.value(forHTTPHeaderField: "x-api-key") == "k" && last.request.value(forHTTPHeaderField: "anthropic-version") == "2026-10-21" && last.request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(last.body["temperature"] == nil && last.body["max_tokens"] as? Int == 8000 && (last.body["system"] as? String)?.hasPrefix("s") == true && (last.body["messages"] as? [[String: String]])?.map { $0["role"] } == ["user"])
        StubServer.replies = [(200, #"{"data":[{"id":"claude-opus-5-6"},{"id":"claude-haiku-5-5"}]}"#)]; #expect(try await claude.models() == ["claude-opus-5-6", "claude-haiku-5-5"])
    }

    @Test func aModelWithoutJSONModeIsAskedPlainly() async throws {
        StubServer.replies = [(400, #"{"error":"response_format is not supported"}"#), (200, #"{"choices":[{"message":{"content":"Sure! {\"a\":1}"}}]}"#)]
        #expect(try await open(.other, "https://x.test/v1").answer(system: "", user: "") == Data(#"{"a":1}"#.utf8) && StubServer.asked.count == 2 && last.body["response_format"] == nil)
    }

    @Test func onlyChatModels() async throws {
        StubServer.replies = [(200, #"{"data":[{"id":"openai/gpt-oss-20b","active":true,"context_window":131072},{"id":"whisper-large-v3","active":true,"context_window":448},{"id":"meta-llama/llama-prompt-guard-2-86m","context_window":512},{"id":"old","active":false,"context_window":131072}]}"#)]
        #expect(try await open(.groq).models() == ["openai/gpt-oss-20b"])
        StubServer.replies = [(200, #"{"data":[{"id":"models/gemini-3-flash"},{"id":"models/gemini-embedding-001"},{"id":"models/imagen-4"},{"id":"models/gemini-3-pro-image-preview"}]}"#)]; #expect(try await open(.gemini).models() == ["gemini-3-flash"])
        StubServer.replies = [(200, #"{"data":[{"id":"gpt-6.1-mini"},{"id":"gpt-realtime-2"},{"id":"text-embedding-3-small"},{"id":"o5"},{"id":"omni-moderation-latest"},{"id":"gpt-4o-transcribe"}]}"#)]; #expect(try await open(.openAI).models() == ["gpt-6.1-mini", "o5"])
        StubServer.asked = []; StubServer.replies = [(401, "{}")]; await #expect(throws: AIError.badKey) { try await open(.openRouter).models() }; #expect(last.request.url?.path == "/api/v1/key") // its list is public, so the key is checked first
    }

    @Test(arguments: [(401, "{}", AIError.badKey), (400, #"[{"error":{"message":"Please pass a valid API key"}}]"#, .badKey), (400, #"{"error":"Incorrect API key provided."}"#, .badKey), (429, "{}", .busy), (529, "{}", .busy), (402, "{}", .noCredit), (404, "{}", .badModel), (400, "{}", .badAnswer), (503, "{}", .server(503)), (200, "{}", .badAnswer)])
    func whatGoesWrong(_ code: Int, _ text: String, _ e: AIError) async { StubServer.replies = [(code, text)]; await #expect(throws: e) { try await open(.gemini).answer(system: "", user: "") }; await #expect(throws: e) { try await claude.answer(system: "", user: "") } }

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
        #expect(AIController.usual(["llama-x", "openai/gpt-oss-20b"]) == "openai/gpt-oss-20b" && AIController.usual(["a", "b"]) == "a" && AIController.usual([]) == nil)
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
