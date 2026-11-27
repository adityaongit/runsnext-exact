import Foundation
import RunsnextClient
import XCTest
@testable import RunsnextMac

@MainActor
final class MacStoreTests: XCTestCase {
    func testMacStoreMergesRepoCardsTracksDeployHoldsAndUpdatesAutoApproveAndFollowMode() async throws {
        var requests: [(method: String, path: String)] = []
        let workspaceJSON = """
        {
          "connections": [
            { "id": "c1", "provider": "circleci", "label": "octocat", "needsReconnect": false },
            { "id": "c2", "provider": "vercel", "label": "octocat", "needsReconnect": false }
          ],
          "projects": [
            { "id": "p1", "connectionId": "c1", "provider": "circleci", "name": "api", "repository": "https://github.com/org/api", "isWatched": true, "monitoringMode": "webhook", "followMode": "all" },
            { "id": "p2", "connectionId": "c2", "provider": "vercel", "name": "api-web", "repository": "https://github.com/org/api", "isWatched": true, "monitoringMode": "webhook", "followMode": "all" }
          ],
          "preferences": { "success": true, "failure": true, "approval": true, "started": false },
          "armedBuildIds": [],
          "watchLimit": 10,
          "repositories": {
            "items": [
              {
                "id": "repo-1",
                "name": "api",
                "repository": "https://github.com/org/api",
                "builds": [
                  {
                    "id": "b-hold", "projectId": "p1", "provider": "circleci", "projectName": "api",
                    "branch": "feat/pay", "status": "approval", "workflowName": "devnet-manual-deploy",
                    "updatedAt": "2026-10-16T08:02:00Z", "environment": "devnet"
                  },
                  {
                    "id": "b-run", "projectId": "p1", "provider": "circleci", "projectName": "api",
                    "branch": "main", "status": "running", "workflowName": "test",
                    "updatedAt": "2026-10-16T08:03:00Z"
                  },
                  {
                    "id": "v-1", "projectId": "p2", "provider": "vercel", "projectName": "api-web",
                    "branch": "feat/pay", "status": "success", "environment": "preview",
                    "previewUrl": "https://api-git-feat-pay.vercel.app",
                    "updatedAt": "2026-10-16T08:02:30Z"
                  }
                ]
              }
            ],
            "updatedAt": "2026-10-16T08:03:00Z"
          }
        }
        """

        MacMockURLProtocol.handler = { request in
            let method = request.httpMethod ?? "GET"
            let path = request.url?.path ?? ""
            requests.append((method, path))
            if path == "/v1/workspace" {
                return (200, Data(workspaceJSON.utf8))
            }
            if path == "/v1/builds/b-run/auto-approve", method == "POST" {
                return (200, Data(#"{"buildId":"b-run","armed":true}"#.utf8))
            }
            if path == "/v1/builds/b-run/auto-approve", method == "DELETE" {
                return (204, Data())
            }
            if path == "/v1/projects/p1/watch", method == "PUT" {
                return (200, Data(#"{"id":"p1","connectionId":"c1","provider":"circleci","name":"api","repository":"https://github.com/org/api","isWatched":true,"followMode":"mine"}"#.utf8))
            }
            return (404, Data(#"{"error":{"code":"not_found","message":"Not found"}}"#.utf8))
        }
        defer { MacMockURLProtocol.handler = nil }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MacMockURLProtocol.self]
        let client = APIClient(baseURL: URL(string: "https://runsnext.example"), session: URLSession(configuration: config), vault: MacStubSession())
        let store = MacStore(api: client)

        let loaded = expectation(description: "Workspace presentation loaded")
        store.presentationDidChange = { presentation in
            if !presentation.repoCards.isEmpty { loaded.fulfill() }
        }
        store.updateVisibility(windowVisible: true, popoverVisible: false)
        await fulfillment(of: [loaded], timeout: 3)
        store.presentationDidChange = nil

        XCTAssertEqual(store.repoCards.count, 1)
        XCTAssertEqual(store.repoCards[0].providersLabel, "CircleCI + Vercel")
        XCTAssertEqual(store.deployHolds.map(\.id), ["b-hold"])
        XCTAssertTrue(store.presentation.hasActiveBuilds)

        await store.setAutoApprove(buildID: "b-run", armed: true)
        XCTAssertTrue(store.armedBuildIDs.contains("b-run"))
        XCTAssertTrue(requests.contains { $0.method == "POST" && $0.path == "/v1/builds/b-run/auto-approve" })

        await store.setAutoApprove(buildID: "b-run", armed: false)
        XCTAssertFalse(store.armedBuildIDs.contains("b-run"))
        XCTAssertTrue(requests.contains { $0.method == "DELETE" && $0.path == "/v1/builds/b-run/auto-approve" })

        let circleProject = try XCTUnwrap(store.repoCards[0].circleCIProject)
        try await store.setFollowMode(circleProject, followMode: .mine)
        XCTAssertTrue(requests.contains { $0.method == "PUT" && $0.path == "/v1/projects/p1/watch" })
    }
}

private struct MacStubSession: SessionStorage {
    func read() throws -> SessionTokens? { .init(accessToken: "test-access", refreshToken: "test-refresh") }
    func save(_ tokens: SessionTokens) throws {}
    func clear() throws {}
}

private final class MacMockURLProtocol: URLProtocol {
    static var handler: ((URLRequest) throws -> (Int, Data))?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            let (status, data) = try Self.handler?(request) ?? (500, Data())
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }
    override func stopLoading() {}
}
