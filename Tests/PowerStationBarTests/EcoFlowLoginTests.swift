import Foundation
@testable import PowerStationBar
import Testing

/// Answers instead of EcoFlow's servers.
private final class FakeServer: URLProtocol {
    typealias Answer = @Sendable (URLRequest) throws -> (status: Int, body: String)
    nonisolated(unsafe) static var answer: Answer = { _ in throw URLError(.badServerResponse) }
    nonisolated(unsafe) static var hosts: [String] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        do {
            Self.hosts.append(request.url!.host()!)
            let (status, body) = try Self.answer(request)
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }
}

/// One after another, because they share the server.
@Suite(.serialized) struct EcoFlowLoginTests {
    private static let america = "api.ecoflow.com", europe = "api-e.ecoflow.com"

    private func logIn(_ answer: @escaping FakeServer.Answer) async throws -> String {
        (FakeServer.answer, FakeServer.hosts) = (answer, [])
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeServer.self]
        return try await EcoFlowLogin.accountID(email: "me@example.com", password: "secret", configuration: configuration)
    }

    private func message(_ answer: @escaping FakeServer.Answer) async -> String? {
        do { _ = try await logIn(answer) } catch EcoFlowLogin.Failure.message(let message) { return message } catch {}
        return nil
    }

    @Test(arguments: ["\"1234567890123456789\"", "1234567890123456789"])
    func readsTheAccountID(id: String) async throws {
        #expect(try await logIn { _ in (200, #"{"message":"Success","data":{"user":{"userId":\#(id)}}}"#) } == "1234567890123456789")
        #expect(FakeServer.hosts == [Self.america])
    }

    @Test func asksTheOtherRegion() async throws {
        let id = try await logIn { request in
            request.url?.host() == Self.europe
                ? (200, #"{"data":{"user":{"userId":"1234567"}}}"#) : (200, #"{"message":"No such account","data":""}"#)
        }
        #expect(id == "1234567")
        #expect(FakeServer.hosts == [Self.america, Self.europe])
    }

    @Test func prefersTheComplaintAboutThePassword() async {
        for right in [Self.america, Self.europe] {
            let shown = await message { ($0.url?.host() == right) ? (200, #"{"message":"Wrong password"}"#) : (200, #"{"message":"No such account"}"#) }
            #expect(shown == "Wrong password")
        }
    }

    @Test func reportsAServerThatDoesNotSpeakJSON() async {
        await #expect { try await logIn { _ in (503, "<html>") } } throws: { error in
            if case EcoFlowLogin.Failure.server(503) = error { true } else { false }
        }
    }

    @Test func reportsAMissingNetwork() async {
        await #expect(throws: URLError.self) { try await logIn { _ in throw URLError(.notConnectedToInternet) } }
    }

    @Test(arguments: ["\"abc\"", "\"12\"", "null"])
    func doesNotAcceptAnythingElseAsAnID(id: String) async {
        await #expect(throws: EcoFlowLogin.Failure.self) { try await logIn { _ in (200, #"{"data":{"user":{"userId":\#(id)}}}"#) } }
    }
}

@Suite struct EcoFlowWebPageTests {
    @Test(arguments: [
        ("https://eu.ecoflow.com/", true), ("https://appleid.apple.com/auth/authorize", true), ("https://ecoflow.com", true),
        ("http://eu.ecoflow.com/", false), ("https://notecoflow.com/", false), ("https://ecoflow.com.example.com/", false),
        ("https://example.com/?ecoflow.com", false), ("file:///etc/hosts", false),
    ])
    func staysOnTheSignInSites(address: String, isAllowed: Bool) throws {
        #expect(EcoFlowWebPage.isAllowed(try #require(URL(string: address))) == isAllowed)
    }
}

@MainActor
@Suite struct EcoFlowSignInTests {
    @Test func savesTheAccountAndClosesTheWindow() async throws {
        var saved: [String] = []
        let signIn = EcoFlowSignIn { saved.append($0) }
        signIn.showWindow()
        try await signIn.makeHandler()("1234567")
        #expect(saved == ["1234567"])
        #expect(signIn.window == nil)
    }

    @Test func ignoresAnAnswerThatComesAfterTheWindowWasClosed() async throws {
        var saved: [String] = []
        let signIn = EcoFlowSignIn { saved.append($0) }
        signIn.showWindow()
        let handler = signIn.makeHandler()
        signIn.window?.close()
        signIn.showWindow()
        try await handler("1234567")
        #expect(saved.isEmpty)
        #expect(signIn.window != nil)
        signIn.window?.close()
    }
}
