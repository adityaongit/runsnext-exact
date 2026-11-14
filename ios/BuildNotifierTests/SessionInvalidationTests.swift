import XCTest
#if canImport(BuildNotifier)
@testable import BuildNotifier
#else
@testable import BuildNotifierClient
#endif

@MainActor
final class SessionInvalidationTests: XCTestCase {
    func testTerminalUnauthorizedAfterRefreshClearsSessionAndNotifiesItsOwner() async throws {
        let (client, vault) = makeClient { request, transport in
            let payload = request.url?.path == "/v1/auth/refresh"
                ? #"{"accessToken":"rotated-access","refreshToken":"rotated-refresh"}"#
                : #"{"error":{"code":"expired","message":"Sign in again"}}"#
            transport.reply(status: request.url?.path == "/v1/auth/refresh" ? 200 : 401, body: payload)
        }
        _ = try await client.restore()
        let currentSession = await client.currentSession()
        let session = try XCTUnwrap(currentSession)
        var rejected: [UUID] = []
        await client.setSessionInvalidationHandler { rejected.append($0) }
        do {
            let _: ItemList<Connection> = try await client.get("/v1/connections")
            XCTFail("Expected final unauthorized response")
        } catch { XCTAssertTrue((error as? APIError)?.requiresSignIn == true) }
        XCTAssertNil(try vault.read())
        let remainingSession = await client.currentSession()
        XCTAssertNil(remainingSession)
        XCTAssertEqual(rejected, [session.id])
    }

    func testOldUnauthorizedRequestCannotRejectANewerSignedInAccount() async throws {
        let started = expectation(description: "Old account request started")
        let held = HeldTransport()
        let (client, vault) = makeClient { request, transport in
            if request.url?.path == "/v1/slow" {
                held.set(transport)
                started.fulfill()
            } else {
                transport.reply(status: 200, body: #"{"accessToken":"new-account-access","refreshToken":"new-account-refresh"}"#)
            }
        }
        _ = try await client.restore()
        var rejected: [UUID] = []
        await client.setSessionInvalidationHandler { rejected.append($0) }
        let old = Task {
            let response: ItemList<Connection> = try await client.get("/v1/slow")
            return response
        }
        await fulfillment(of: [started], timeout: 2)
        try await client.signIn(identityToken: "apple-identity", nonce: "nonce", authorizationCode: "code")
        held.get()?.reply(status: 401, body: #"{"error":{"code":"expired","message":"Old session expired"}}"#)
        do {
            _ = try await old.value
            XCTFail("Old account response must be canceled")
        } catch { XCTAssertTrue(error is CancellationError) }
        XCTAssertEqual(try vault.read()?.accessToken, "new-account-access")
        XCTAssertTrue(rejected.isEmpty)
    }

    private func makeClient(_ handler: @escaping (URLRequest, SessionInvalidationURLProtocol) -> Void) -> (APIClient, InMemorySessionVault) {
        SessionInvalidationURLProtocol.lock.lock()
        SessionInvalidationURLProtocol.handler = handler
        SessionInvalidationURLProtocol.lock.unlock()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SessionInvalidationURLProtocol.self]
        let vault = InMemorySessionVault(.init(accessToken: "old-access", refreshToken: "old-refresh"))
        return (APIClient(baseURL: URL(string: "https://api.example.com"), session: URLSession(configuration: configuration), vault: vault), vault)
    }
}

private final class HeldTransport: @unchecked Sendable {
    private let lock = NSLock()
    private var transport: SessionInvalidationURLProtocol?
    func set(_ value: SessionInvalidationURLProtocol) { lock.lock(); defer { lock.unlock() }; transport = value }
    func get() -> SessionInvalidationURLProtocol? { lock.lock(); defer { lock.unlock() }; return transport }
}

private final class SessionInvalidationURLProtocol: URLProtocol {
    static let lock = NSLock()
    static var handler: ((URLRequest, SessionInvalidationURLProtocol) -> Void)?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lock.lock()
        let handler = Self.handler
        Self.lock.unlock()
        handler?(request, self)
    }
    override func stopLoading() {}
    func reply(status: Int, body: String) {
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
