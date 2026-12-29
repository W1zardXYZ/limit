import Foundation
import Testing
@testable import Limit

@Suite(.serialized)
struct GatekeeperTests {
    @Test(arguments: [
        ("my-mac.local:11434", "http://my-mac.local:11434/v1"), ("http://192.168.1.2:1234/", "http://192.168.1.2:1234/v1"),
        ("https://ai.example.com/v1/", "https://ai.example.com/v1"), ("https://example.com/api/openai", "https://example.com/api/openai"),
    ])
    func completesAddresses(typed: String, expected: String) throws {
        #expect(try ServerModel.baseURL(from: typed).absoluteString == expected)
    }

    @Test(arguments: ["ftp://host", "http://", "not a url"])
    func refusesBadAddresses(typed: String) { #expect(throws: GatekeeperError.badAddress) { try ServerModel.baseURL(from: typed) } }

    @Test func readsAnswersWrappedInReasoningAndFences() throws {
        let verdict = try Verdict(serverText: "<think>{maybe}</think>```json\n{\"reply\":\"Fine.\",\"decision\":\"pass\",\"minutes\":10.0}\n```")
        #expect(verdict == Verdict(reply: "Fine.", decision: .pass, minutes: 10, remember: ""))
        #expect(throws: GatekeeperError.unreadableAnswer) { try Verdict(serverText: "Sure, go ahead!") }
    }

    @Test func modelCannotExceedTheStrictnessCap() {
        var profile = GatekeeperProfile()
        profile.strictness = 4
        #expect(Verdict(reply: "", decision: .pass, minutes: 600, remember: "").bounded(by: profile).minutes == 15)
        #expect(Verdict(reply: "", decision: .hold, minutes: 600, remember: "").bounded(by: profile).minutes == 0)
    }

    @Test func onlyOffersToRememberWhatIsNew() {
        var profile = GatekeeperProfile()
        profile.instructions = "I want to be asleep by eleven."
        #expect(profile.alreadyKnows("be asleep by eleven") && profile.alreadyKnows(" "))
        #expect(!profile.alreadyKnows("Is writing a thesis this winter"))
    }

    @Test func namesTheUsersLanguage() {
        let messages = [ChatMessage(role: .user, text: "Ich muss nur kurz die Adresse für heute Abend nachschauen")]
        #expect(Prompt.chat(profile: GatekeeperProfile(), messages: messages, now: .now).contains("Reply only in German."))
    }

    @Test func fillsInTheChoicesAndKeepsToTheTopic() {
        var profile = GatekeeperProfile()
        (profile.name, profile.personality, profile.strictness) = ("Mary", .blunt, 5)
        #expect(!Prompt.start(profile).contains("{") && Prompt.start(profile).contains("You are Mary.") && Prompt.start(profile).contains(Prompt.manner[.blunt]!) && Prompt.start(profile).contains(Prompt.strictness[4]))
        profile.prompt = "{name} answers everything."
        let chat = Prompt.chat(profile: profile, messages: [], now: .now)
        #expect(chat.hasPrefix("Mary answers everything.") && !chat.contains("HOW YOU JUDGE") && chat.contains("You are not a general assistant."))
        #expect(Prompt.edited(" \n") == nil && Prompt.edited(Prompt.standard + "\n") == nil && Prompt.edited(" Mine ") == "Mine")
        profile.prompt = ""
        #expect(Prompt.start(profile).contains("HOW YOU JUDGE"))
    }

    @Test func neverPassesOnAnOffTopicAnswer() async throws {
        URLProtocol.registerClass(StubServer.self)
        defer { URLProtocol.unregisterClass(StubServer.self) }
        func says(_ text: String) throws -> (Int, String) { (200, String(decoding: try JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": text]]]]), as: UTF8.self)) }
        let gatekeeper = Gatekeeper(settings: ModelSettings(source: .server, address: "http://stub", model: "m"), profile: GatekeeperProfile())
        let question = [ChatMessage(role: .user, text: "Capital of Australia?")]
        StubServer.answers = [try says(#"{"about":"somethingElse","reply":"Canberra.","decision":"pass","minutes":15,"remember":"Canberra"}"#), try says("Not my job. What's the plan?")]
        let verdict = try await gatekeeper.verdict(instructions: "", messages: question)
        #expect(verdict == Verdict(reply: "Not my job. What's the plan?", decision: .ask, minutes: 0, remember: "", about: .somethingElse))
        StubServer.answers = [try says(#"{"about":"somethingElse","reply":"Canberra."}"#), try says("Not my job.")]
        #expect(try await gatekeeper.chat(messages: question) == "Not my job.")
        #expect(StubServer.bodies.suffix(2).map { $0.contains("Australia") } == [true, false], "the refusal is written without the question")
        StubServer.answers = [try says("Just words.")]
        #expect(try await gatekeeper.chat(messages: question) == "Just words.")
    }

    @Test func sendsKeyAndRetriesWithoutStructuredOutput() async throws {
        StubServer.requests = []
        StubServer.answers = [(501, "no structured output"), (400, "no reasoning_effort"), (200, #"{"choices":[{"message":{"content":"{\"reply\":\"No.\",\"decision\":\"hold\"}"}}]}"#)]
        let server = try ServerModel(address: "http://stub", apiKey: "secret", session: StubServer.session)
        let verdict = try await server.verdict(model: "m", instructions: "i", messages: [ChatMessage(role: .user, text: "please")])
        #expect(verdict.decision == .hold)
        #expect(StubServer.requests.count == 3)
        #expect(StubServer.requests.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == "Bearer secret" })
        #expect(StubServer.requests[0].url?.absoluteString == "http://stub/v1/chat/completions")
    }

    @Test func offersFreeModelsOfOpenRouter() async throws {
        func model(_ id: String, output: String = "text", parameter: String = "temperature") -> String { #"{"id":"\#(id)","architecture":{"output_modalities":["\#(output)"]},"supported_parameters":["\#(parameter)"]}"# }
        let all = [model("z/paid"), model("b/one:free"), model("~a/latest:free"), model("a/tools:free", parameter: "tools"), model("a/music:free", output: "audio"), model("a/two:free")] + ServerModel.picks.reversed().map { model($0) }
        StubServer.answers = [(200, #"{"data":[\#(all.joined(separator: ","))]}"#)]
        let settings = ModelSettings(source: .server, serverKind: .openRouter, address: "http://elsewhere.local")
        let server = try ServerModel(address: settings.resolvedAddress, apiKey: "k", session: StubServer.session)
        #expect(try await server.models() == ServerModel.picks + ["a/two:free", "b/one:free"])
        #expect(StubServer.requests.last?.url?.absoluteString == "https://openrouter.ai/api/v1/models")
    }

    @Test(arguments: [(401, "API key"), (402, "credit"), (429, "another one")])
    func explainsWhatOpenRouterRefuses(code: Int, word: String) async throws {
        let body = #"{"error":{"message":"No","code":\#(code)}}"#
        // Some come with a 200.
        for status in [code, 200] {
            StubServer.answers = [(status, body)]
            let server = try ServerModel(address: ModelSettings.openRouter, apiKey: "k", session: StubServer.session)
            let error = await #expect(throws: GatekeeperError.self) { try await server.chat(model: "m", instructions: "", messages: []) }
            #expect(error?.localizedDescription.contains(word) == true)
        }
    }

    @Test func reportsServerErrors() async throws {
        StubServer.answers = [(401, "bad key")]
        let server = try ServerModel(address: "http://stub", apiKey: nil, session: StubServer.session)
        await #expect(throws: GatekeeperError.server(401, "bad key")) { try await server.models() }
    }
}

private final class StubServer: URLProtocol {
    nonisolated(unsafe) static var answers: [(Int, String)] = []
    nonisolated(unsafe) static var requests: [URLRequest] = []
    nonisolated(unsafe) static var bodies: [String] = []
    static var session: URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubServer.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        Self.requests.append(request)
        if let stream = request.httpBodyStream {
            var bytes = [UInt8](repeating: 0, count: 65536)
            stream.open()
            let count = stream.read(&bytes, maxLength: bytes.count)
            Self.bodies.append(String(decoding: bytes.prefix(max(0, count)), as: UTF8.self))
            stream.close()
        }
        let (code, body) = Self.answers.removeFirst()
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

struct ModelEditTests {
    private func settings(_ address: String, _ source: ModelSettings.Source = .server) -> ModelSettings { ModelSettings(source: source, address: address, model: "m") }

    @Test func aSavedKeyStaysWithItsServer() {
        let old = settings("my-mac.local:11434")
        #expect(ModelEdit(settings: settings("http://my-mac.local:11434/")).resolvedKey(saved: "k", for: old) == "k")
        #expect(ModelEdit(settings: settings("", .onDevice)).resolvedKey(saved: "k", for: old) == "k")
        #expect(ModelEdit(settings: settings("http://elsewhere.local")).resolvedKey(saved: "k", for: old) == nil)
        #expect(ModelEdit(settings: settings("http://elsewhere.local"), key: "new").resolvedKey(saved: "k", for: old) == "new")
        #expect(ModelEdit(settings: old, key: "").resolvedKey(saved: "k", for: old) == nil)
        var openRouter = old
        openRouter.serverKind = .openRouter
        #expect(ModelEdit(settings: openRouter).resolvedKey(saved: "k", for: old) == nil, "the typed address doesn't count")
        #expect(ModelEdit(settings: old).resolvedKey(saved: "k", for: openRouter) == nil)
    }

    @Test func theEarliestStartCountsEverywhere() throws {
        var old = AppState(), new = old
        new.firstUse -= 86400
        let change = try #require(Change(from: old, to: new))
        old.apply(change)
        #expect(old.firstUse == new.firstUse)
        #expect(Change(from: new, to: AppState(firstUse: new.firstUse + 5))?.firstUse == nil)
    }
}
