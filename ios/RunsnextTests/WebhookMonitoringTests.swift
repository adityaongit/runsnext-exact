import XCTest
@testable import RunsnextClient

final class WebhookMonitoringTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try APIJSON.decoder().decode(type, from: Data(json.utf8))
    }

    func testMonitoringFromAServerBeforeSharedSourcesKeepsTheManualFlow() throws {
        let status = try decode(ProjectMonitoring.self, """
        { "mode": "legacy", "hooks": [
          { "id": "hook-1", "kind": "provider", "configured": true, "verified": false, "lastDeliveryAt": null }
        ] }
        """)
        let hook = try XCTUnwrap(status.providerHook)
        XCTAssertNil(status.pending)
        XCTAssertNil(hook.automatic)
        XCTAssertNil(hook.shared)
        XCTAssertNil(hook.setupError)
        XCTAssertFalse(status.supportsAutomaticSetup)
        XCTAssertFalse(status.isPending)
        XCTAssertFalse(status.canRequestWebhooks, "an older server switches only after a verified delivery")
        XCTAssertEqual(MonitoringState.resolve(status), .polling(.legacy))
        XCTAssertTrue(status.showsManualSetup(.resolve(status)))
        XCTAssertNil(hook.setupMethod)
        XCTAssertFalse(hook.isShared)
        XCTAssertTrue(hook.canReplaceSecret)

        let verified = try decode(ProjectMonitoring.self, """
        { "mode": "legacy", "hooks": [
          { "id": "hook-1", "kind": "provider", "configured": true, "verified": true, "lastDeliveryAt": "2026-11-20T10:00:00Z" }
        ] }
        """)
        XCTAssertTrue(verified.canRequestWebhooks)
    }

    func testPendingSharedSourceWaitsForItsFirstDeliveryAndHidesTheManualFlow() throws {
        let status = try decode(ProjectMonitoring.self, """
        { "mode": "legacy", "pending": true, "hooks": [
          { "id": "source-1", "kind": "provider", "configured": true, "verified": false, "lastDeliveryAt": null,
            "automatic": true, "pending": true, "shared": true, "setupError": null }
        ] }
        """)
        let hook = try XCTUnwrap(status.providerHook)
        let state = MonitoringState.resolve(status)
        XCTAssertTrue(status.supportsAutomaticSetup)
        XCTAssertTrue(status.isPending)
        XCTAssertEqual(state, .pending)
        XCTAssertEqual(state.detail, "Waiting for the first delivery. Polling continues until then.")
        XCTAssertFalse(status.canRequestWebhooks)
        XCTAssertFalse(status.showsManualSetup(state))
        XCTAssertEqual(hook.setupMethod, "Set up automatically")
        XCTAssertTrue(hook.isShared)
        XCTAssertFalse(hook.canReplaceSecret)
    }

    func testSwitchedProjectReadsWebhooks() throws {
        let status = try decode(ProjectMonitoring.self, """
        { "mode": "webhook", "pending": false, "hooks": [
          { "id": "source-1", "kind": "provider", "configured": true, "verified": true, "lastDeliveryAt": "2026-11-28T06:00:00.123Z",
            "automatic": false, "pending": false, "shared": false, "setupError": null }
        ] }
        """)
        let state = MonitoringState.resolve(status)
        XCTAssertEqual(state, .webhooks)
        XCTAssertNil(state.detail)
        XCTAssertEqual(status.mode.title, "Webhooks")
        XCTAssertFalse(status.canRequestWebhooks)
        XCTAssertEqual(status.providerHook?.setupMethod, "Set up by hand")
        XCTAssertTrue(status.showsManualSetup(state), "a webhook set up by hand keeps its delivery URL on screen")
        XCTAssertFalse(status.providerHook?.canReplaceSecret ?? true, "a verified key is not replaced")
    }

    func testRefusedRegistrationAsksForTheManualSetupInTheServersWords() throws {
        let status = try decode(ProjectMonitoring.self, """
        { "mode": "legacy", "pending": false, "hooks": [
          { "id": "source-1", "kind": "provider", "configured": false, "verified": false, "lastDeliveryAt": null,
            "automatic": false, "pending": false, "shared": false,
            "setupError": "CircleCI did not allow runsnext to add a webhook (HTTP 403)." }
        ] }
        """)
        let stored = MonitoringState.resolve(status)
        XCTAssertEqual(stored, .setupRequired("CircleCI did not allow runsnext to add a webhook (HTTP 403)."))
        XCTAssertTrue(status.showsManualSetup(stored))
        XCTAssertTrue(status.canRequestWebhooks, "the person can try again once the token can add webhooks")
        XCTAssertNil(status.providerHook?.setupMethod, "nothing is set up yet")

        let answered = MonitoringState.resolve(status, setupMessage: "Set it up by hand instead.")
        XCTAssertEqual(answered.detail, "Set it up by hand instead.")
    }

    func testHookConfigurationSaysWhenTheSigningKeyIsWithheld() throws {
        let shared = try decode(HookConfiguration.self, #"{"id":"source-1","kind":"provider","secret":null,"lastDeliveryAt":null,"shared":true}"#)
        XCTAssertTrue(shared.secretWithheld)
        let old = try decode(HookConfiguration.self, #"{"id":"hook-1","kind":"provider","secret":null,"lastDeliveryAt":null}"#)
        XCTAssertNil(old.shared)
        XCTAssertFalse(old.secretWithheld)
        let issued = try decode(HookConfiguration.self, #"{"id":"hook-1","kind":"provider","secret":"generated","lastDeliveryAt":null}"#)
        XCTAssertFalse(issued.secretWithheld)
    }

    func testSwitchResultsUseTheMonitoringScreensWords() throws {
        let list = try decode(ItemList<WebhookSwitchResult>.self, """
        { "items": [
          { "projectId": "p1", "outcome": "switched" },
          { "projectId": "p2", "outcome": "pending" },
          { "projectId": "p3", "outcome": "setup_required", "message": "Vercel did not allow runsnext to add a webhook to this project." },
          { "projectId": "p4", "outcome": "error", "message": "CircleCI is temporarily unavailable. Try again." },
          { "projectId": "p5", "outcome": "something_new" }
        ] }
        """)
        XCTAssertEqual(list.items.map(\.outcome), [.switched, .pending, .setupRequired, .error, .error])
        XCTAssertEqual(list.items.map(\.detail), [
            "Webhooks",
            "Waiting for the first delivery. Polling continues until then.",
            "Vercel did not allow runsnext to add a webhook to this project.",
            "CircleCI is temporarily unavailable. Try again.",
            "Not switched"
        ])
    }

    func testBothAppsUseTheSameMonitoringWords() {
        XCTAssertEqual(RunCopy.useWebhooks, "Use webhooks")
        XCTAssertEqual(RunCopy.useManualRefresh, "Use manual refresh")
        XCTAssertEqual(RunCopy.waitingForFirstDelivery, "Waiting for the first delivery. Polling continues until then.")
        XCTAssertEqual(RunCopy.setUpAutomatically, "Set up automatically")
        XCTAssertEqual(RunCopy.setUpByHand, "Set up by hand")
        XCTAssertEqual(RunCopy.sharedWithOthers, "Shared with other runsnext users")
        XCTAssertEqual(RunCopy.switchAllProjects, "Switch all projects to webhooks")
        XCTAssertTrue(RunCopy.switchAllConfirmMessage.hasPrefix(
            "The server will add a webhook to each project in CircleCI or Vercel using the saved token."))
    }
}

final class WebhookRequestTests: XCTestCase {
    private func makeClient(handler: @escaping (URLRequest) throws -> (Int, Data)) async throws -> APIClient {
        MockURLProtocol.lock.lock()
        MockURLProtocol.handler = handler
        MockURLProtocol.headers = [:]
        MockURLProtocol.lock.unlock()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        let vault = InMemorySessionVault(.init(accessToken: "access", refreshToken: "refresh"))
        let client = APIClient(baseURL: URL(string: "https://api.example.com"), session: URLSession(configuration: config), vault: vault)
        _ = try await client.restore()
        return client
    }

    func testUseWebhooksTurnsTheProvidersRefusalIntoTheManualSetup() async throws {
        let message = "CircleCI did not allow runsnext to add a webhook to this project. Your token may need admin access. Set it up by hand instead."
        let client = try await makeClient { request in
            XCTAssertEqual(request.httpMethod, "PUT")
            XCTAssertEqual(request.url?.path, "/v1/projects/circleci:api/monitoring")
            return (409, Data(#"{"error":{"code":"webhook_setup_required","message":"\#(message)"}}"#.utf8))
        }
        let result = try await client.requestWebhooks("circleci:api")
        XCTAssertEqual(result, .setupRequired(message))
    }

    func testUseWebhooksReportsPendingAndLeavesOtherConflictsAsErrors() async throws {
        var reconnect = false
        let client = try await makeClient { _ in
            if reconnect {
                return (409, Data(#"{"error":{"code":"provider_reconnect","message":"Reconnect CircleCI."}}"#.utf8))
            }
            return (200, Data(#"{"mode":"legacy","pending":true,"hooks":[{"id":"s1","kind":"provider","configured":true,"verified":false,"lastDeliveryAt":null,"automatic":true,"pending":true,"shared":false,"setupError":null}]}"#.utf8))
        }
        guard case .updated(let status) = try await client.requestWebhooks("p1") else { return XCTFail("Expected the pending status") }
        XCTAssertEqual(MonitoringState.resolve(status), .pending)

        reconnect = true
        do {
            _ = try await client.requestWebhooks("p1")
            XCTFail("Expected the reconnect conflict to reach the caller")
        } catch let error as APIError {
            XCTAssertEqual(error.code, "provider_reconnect")
            XCTAssertFalse(error.isWebhookSetupRequired)
        }
    }

    func testSwitchAllPostsOnceAndReturnsOneResultPerProject() async throws {
        var requests: [String] = []
        let client = try await makeClient { request in
            requests.append("\(request.httpMethod ?? "") \(request.url?.path ?? "")")
            return (200, Data(#"{"items":[{"projectId":"p1","outcome":"switched"},{"projectId":"p2","outcome":"setup_required","message":"Set it up by hand instead."}]}"#.utf8))
        }
        let results = try await client.switchAllToWebhooks()
        XCTAssertEqual(requests, ["POST /v1/monitoring/webhooks"])
        XCTAssertEqual(results, [
            WebhookSwitchResult(projectId: "p1", outcome: .switched),
            WebhookSwitchResult(projectId: "p2", outcome: .setupRequired, message: "Set it up by hand instead.")
        ])
    }
}
