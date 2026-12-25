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
        let f = fake; ai = AIController(store: store, secrets: secrets) { _, _ in f }; store.ai = ai
        try await ai.connect(" key "); await store.settled()
    }

    func add(_ s: String, _ answer: String? = nil) async { if let answer { fake.answers = [.success(answer)] }; store.add(s); await store.settled(); await store.aiTask?.value; await store.settled() }
    func only(_ s: String) async throws -> (TaskItem, Card) { let t = try #require(try await repo.everything().tasks.first { $0.text == s }); return (t, try #require(try await repo.card(t.cardID)?.card)) }

    @Test func aKeyIsOnlySavedWhenItWorks() async throws {
        #expect(ai.isOn && secrets.secret == "key" && store.settings.aiModel == "model-b")
        try ai.disconnect(); #expect(!ai.isOn && secrets.secret == nil)
        fake.keyWorks = false; await #expect(throws: AIError.badKey) { try await ai.connect("bad") }
        #expect(secrets.secret == nil && !ai.isOn)
    }

    @Test func theKeyIsNeverInAnExport() async throws { try await ai.connect("very-secret"); let file = String(decoding: try await store.exportData(), as: UTF8.self); #expect(!file.contains("very-secret")) }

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
        #expect(card.laneLabelID == store.labels[0].id && a.labelIDs == [store.labels[0].id] && other.laneLabelID == nil && b.labelIDs.isEmpty)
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
        #expect(store.board[0].tasks.count == 1 && store.notice?.text == AIError.busy.message && ai.busy == nil)
    }
}

@Test func keychainRoundTrip() throws {
    let k = Keychain(service: "com.daykeep.tests.\(UUID())")
    defer { try? k.save(nil) }
    #expect(k.read() == nil)
    try k.save("one"); try k.save("two"); #expect(k.read() == "two")
    try k.save(nil); #expect(k.read() == nil)
}

/// Stands in for Groq's server.
final class StubServer: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var reply: (Int, String) = (200, "{}"), failure: URLError?, last: URLRequest?, body = Data()
    override class func canInit(with _: URLRequest) -> Bool { true }
    override class func canonicalRequest(for r: URLRequest) -> URLRequest { r }
    override func startLoading() {
        Self.last = request; Self.body = Data()
        if let s = request.httpBodyStream { s.open(); var b = [UInt8](repeating: 0, count: 4096); while case let n = s.read(&b, maxLength: 4096), n > 0 { Self.body.append(contentsOf: b[..<n]) } }
        if let f = Self.failure { client?.urlProtocol(self, didFailWithError: f); return }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: Self.reply.0, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(Self.reply.1.utf8)); client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@Suite(.serialized) struct GroqTests {
    let groq: GroqProvider
    init() { let c = URLSessionConfiguration.ephemeral; c.protocolClasses = [StubServer.self]; groq = GroqProvider(key: "k", model: "m", session: URLSession(configuration: c)); StubServer.failure = nil }

    @Test func requestAndAnswer() async throws {
        StubServer.reply = (200, #"{"choices":[{"message":{"content":"{\"steps\":[\"a\"]}"}}]}"#)
        #expect(try await groq.answer(system: "s", user: "u") == Data(#"{"steps":["a"]}"#.utf8))
        #expect(StubServer.last?.url?.absoluteString == "https://api.groq.com/openai/v1/chat/completions" && StubServer.last?.value(forHTTPHeaderField: "Authorization") == "Bearer k")
        let body = try #require(JSONSerialization.jsonObject(with: StubServer.body) as? [String: Any])
        #expect(body["model"] as? String == "m" && (body["response_format"] as? [String: String]) == ["type": "json_object"] && (body["messages"] as? [[String: String]])?.map { $0["role"] } == ["system", "user"])
    }

    @Test func onlyChatModels() async throws {
        StubServer.reply = (200, #"{"data":[{"id":"openai/gpt-oss-20b","active":true,"context_window":131072},{"id":"whisper-large-v3","active":true,"context_window":448},{"id":"meta-llama/llama-prompt-guard-2-86m","context_window":512},{"id":"canopylabs/orpheus-v1-english","context_window":4000},{"id":"old","active":false,"context_window":131072}]}"#)
        #expect(try await groq.models() == ["openai/gpt-oss-20b"])
    }

    @Test(arguments: [(401, AIError.badKey), (429, .busy), (400, .badAnswer), (503, .server(503)), (200, .badAnswer)]) func errors(_ code: Int, _ e: AIError) async {
        StubServer.reply = (code, "{}"); await #expect(throws: e) { try await groq.answer(system: "", user: "") }
    }

    @Test func networkProblems() async {
        StubServer.failure = URLError(.timedOut); await #expect(throws: AIError.tooSlow) { try await groq.models() }
        StubServer.failure = URLError(.notConnectedToInternet); await #expect(throws: AIError.offline) { try await groq.models() }
        #expect(GroqProvider.session.configuration.timeoutIntervalForResource == 10 && GroqProvider.session.configuration.urlCache?.diskCapacity ?? 0 == 0)
    }
}
