import Foundation
import RunsnextClient
import XCTest
@testable import RunsnextMac

@MainActor
final class VisibilityTests: XCTestCase {
    func testWorkspaceReadIsSharedByVisibleSurfacesAndCanceledWhenBothClose() async {
        let started = expectation(description: "First visible workspace read")
        let canceled = expectation(description: "Closing both surfaces cancels the active read")
        let extraRequest = expectation(description: "No duplicate or hidden read")
        extraRequest.isInverted = true
        VisibilityTransport.setCallbacks(started: started, canceled: canceled, extraRequest: extraRequest)
        defer { VisibilityTransport.clearCallbacks() }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [VisibilityTransport.self]
        let session = URLSession(configuration: configuration)
        let client = APIClient(baseURL: URL(string: "https://runsnext.example"), session: session, vault: StubSession())
        let store = MacStore(api: client)

        let restored = expectation(description: "Restored account can register for remote notifications at login")
        store.accountDidLoad = { restored.fulfill() }
        store.restoreSession()
        await fulfillment(of: [restored], timeout: 3)
        XCTAssertTrue(store.isSignedIn)
        XCTAssertFalse(store.loadingWorkspace, "Launch at login does not fetch the hidden workspace")
        store.accountDidLoad = nil

        store.updateVisibility(windowVisible: true, popoverVisible: false)
        await fulfillment(of: [started], timeout: 3)
        store.updateVisibility(windowVisible: true, popoverVisible: true)
        store.updateVisibility(windowVisible: false, popoverVisible: true)
        XCTAssertTrue(store.loadingWorkspace, "The remaining popover still needs the read")
        XCTAssertFalse(store.loadingActivity, "Opening Projects must not fetch Activity")

        store.updateVisibility(windowVisible: false, popoverVisible: false)
        await fulfillment(of: [canceled], timeout: 3)
        XCTAssertFalse(store.loadingWorkspace)
        store.receivedPush()
        await fulfillment(of: [extraRequest], timeout: 0.15)
    }
}

private struct StubSession: SessionStorage {
    func read() throws -> SessionTokens? { .init(accessToken: "test-access", refreshToken: "test-refresh") }
    func save(_ tokens: SessionTokens) throws {}
    func clear() throws {}
}

private final class VisibilityTransport: URLProtocol {
    private static let lock = NSLock()
    private static var callbacks: (started: XCTestExpectation, canceled: XCTestExpectation, extraRequest: XCTestExpectation)?
    private static var didStart = false

    static func setCallbacks(started: XCTestExpectation, canceled: XCTestExpectation, extraRequest: XCTestExpectation) {
        lock.lock()
        defer { lock.unlock() }
        callbacks = (started, canceled, extraRequest)
        didStart = false
    }

    static func clearCallbacks() {
        lock.lock()
        defer { lock.unlock() }
        callbacks = nil
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        let observer = Self.didStart ? Self.callbacks?.extraRequest : Self.callbacks?.started
        Self.didStart = true
        Self.lock.unlock()
        XCTAssertEqual(request.url?.path, "/v1/workspace")
        observer?.fulfill()
    }

    override func stopLoading() {
        Self.lock.lock()
        let observer = Self.callbacks?.canceled
        Self.lock.unlock()
        observer?.fulfill()
    }
}
