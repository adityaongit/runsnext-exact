import XCTest
#if canImport(BuildNotifier)
@testable import BuildNotifier
#else
@testable import BuildNotifierClient
#endif

final class ContractTests: XCTestCase {
    private func fixture(_ name: String) throws -> Data {
        #if canImport(BuildNotifier)
        let bundle = Bundle(for: Self.self)
        let url = try XCTUnwrap(bundle.url(forResource: name, withExtension: "json", subdirectory: "examples"))
        #else
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("contracts/examples/\(name).json")
        #endif
        return try Data(contentsOf: url)
    }

    func testRepositoryContractDecodesFractionalAndWholeSecondsWithMissingOptionalFields() throws {
        let response = try APIJSON.decoder().decode(RepositoriesResponse.self, from: fixture("repositories"))
        XCTAssertEqual(response.items.count, 1)
        let builds = try XCTUnwrap(response.items.first?.builds)
        XCTAssertEqual(builds.count, 2)
        XCTAssertTrue(builds[0].normalizedStatus.isPending)
        XCTAssertNil(builds[1].author)
        XCTAssertEqual(builds[1].provider, .vercel)
        XCTAssertTrue(builds[1].normalizedStatus.isSuccess)
    }

    func testBuildContractIncludesActionScopedApprovalIdentifier() throws {
        let detail = try APIJSON.decoder().decode(BuildDetail.self, from: fixture("build-detail"))
        XCTAssertEqual(detail.jobs[1].approvalRequestId, "approval-42")
        XCTAssertEqual(detail.environment, "devnet")
        XCTAssertNil(detail.finishedAt)
        XCTAssertEqual(detail.summary.id, detail.id)
    }

    func testLiveActivityWireStateUsesEpochSeconds() throws {
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: fixture("live-activity")) as? [String: Any])
        let aps = try XCTUnwrap(root["aps"] as? [String: Any])
        let state = try XCTUnwrap(aps["content-state"] as? [String: Any])
        XCTAssertEqual(state["updatedAt"] as? Double, 1_792_137_720)
        #if canImport(BuildNotifier)
        let data = try JSONSerialization.data(withJSONObject: state)
        let decoded = try JSONDecoder().decode(BuildActivityAttributes.ContentState.self, from: data)
        XCTAssertEqual(decoded.status, "running")
        XCTAssertEqual(decoded.updatedAt, 1_792_137_720)
        #endif
    }

    func testBuildDeepLinkRoundTripsProviderQualifiedIdentifiers() {
        let identifier = "circleci:gh/fntune/api:run?x=1&y=2"
        XCTAssertEqual(SafeLink.buildID(SafeLink.build(identifier)), identifier)
        XCTAssertNil(SafeLink.buildID(URL(string: "https://example.com/build?id=123")!))
        XCTAssertNil(SafeLink.web("javascript:alert(1)"))
        XCTAssertNil(SafeLink.web("file:///tmp/private"))
        XCTAssertNotNil(SafeLink.web("https://app.circleci.com/pipelines"))
    }

    func testUnknownStatusIsNotActionable() throws {
        let response = try APIJSON.decoder().decode(RepositoriesResponse.self, from: fixture("repositories"))
        let data = try APIJSON.encoder().encode(response).utf8String.replacingOccurrences(of: "approval", with: "future_status")
        let decoded = try APIJSON.decoder().decode(RepositoriesResponse.self, from: Data(data.utf8))
        XCTAssertFalse(decoded.items[0].builds[0].isActive)
    }
}

private extension Data { var utf8String: String { String(decoding: self, as: UTF8.self) } }

final class InMemorySessionVault: SessionStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var value: SessionTokens?
    init(_ value: SessionTokens?) { self.value = value }
    func read() throws -> SessionTokens? { lock.lock(); defer { lock.unlock() }; return value }
    func save(_ tokens: SessionTokens) throws { lock.lock(); defer { lock.unlock() }; value = tokens }
    func clear() throws { lock.lock(); defer { lock.unlock() }; value = nil }
}

final class MockURLProtocol: URLProtocol {
    static let lock = NSLock()
    static var handler: ((URLRequest) throws -> (Int, Data))?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            Self.lock.lock()
            let handler = Self.handler
            Self.lock.unlock()
            let (status, data) = try XCTUnwrap(handler)(request)
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}

final class APIClientTests: XCTestCase {
    private func makeClient(handler: @escaping (URLRequest) throws -> (Int, Data)) -> (APIClient, InMemorySessionVault) {
        MockURLProtocol.lock.lock()
        MockURLProtocol.handler = handler
        MockURLProtocol.lock.unlock()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        let vault = InMemorySessionVault(.init(accessToken: "old-access", refreshToken: "old-refresh"))
        return (APIClient(baseURL: URL(string: "https://api.example.com"), session: URLSession(configuration: config), vault: vault), vault)
    }

    func testConcurrentUnauthorizedRequestsRotateSessionOnceAndRetry() async throws {
        let counter = LockedCounter()
        let (client, vault) = makeClient { request in
            if request.url?.path == "/v1/auth/refresh" {
                counter.increment()
                return (200, Data(#"{"accessToken":"new-access","refreshToken":"new-refresh"}"#.utf8))
            }
            if request.value(forHTTPHeaderField: "Authorization") == "Bearer old-access" {
                return (401, Data(#"{"error":{"code":"expired","message":"expired"}}"#.utf8))
            }
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer new-access")
            return (200, Data(#"{"items":[]}"#.utf8))
        }
        _ = try await client.restore()
        async let first: ItemList<Connection> = client.get("/v1/connections")
        async let second: ItemList<Connection> = client.get("/v1/connections")
        _ = try await (first, second)
        XCTAssertEqual(counter.value, 1)
        XCTAssertEqual(try vault.read()?.refreshToken, "new-refresh")
    }

    func testRejectedRefreshClearsSessionAndDoesNotLoop() async throws {
        let counter = LockedCounter()
        let (client, vault) = makeClient { request in
            if request.url?.path == "/v1/auth/refresh" { counter.increment() }
            return (401, Data(#"{"error":{"code":"expired","message":"Sign in again"}}"#.utf8))
        }
        _ = try await client.restore()
        do {
            let _: ItemList<Connection> = try await client.get("/v1/connections")
            XCTFail("Expected unauthorized")
        } catch { XCTAssertTrue((error as? APIError)?.requiresSignIn == true) }
        XCTAssertEqual(counter.value, 1)
        XCTAssertNil(try vault.read())
    }

    func testMutationPreservesIdempotencyKeyWhenRefreshing() async throws {
        let counter = LockedCounter()
        let (client, _) = makeClient { request in
            if request.url?.path == "/v1/auth/refresh" {
                return (200, Data(#"{"accessToken":"new-access","refreshToken":"new-refresh"}"#.utf8))
            }
            XCTAssertEqual(request.value(forHTTPHeaderField: "Idempotency-Key"), "request-123")
            counter.increment()
            if request.value(forHTTPHeaderField: "Authorization") == "Bearer old-access" {
                return (401, Data(#"{"error":{"code":"expired","message":"expired"}}"#.utf8))
            }
            return (202, Data(#"{"id":"action-1","status":"uncertain"}"#.utf8))
        }
        _ = try await client.restore()
        let result: ActionResponse = try await client.mutate("/v1/builds/1/actions", body: ["action": "retry"], idempotencyKey: "request-123")
        XCTAssertEqual(result.status, "uncertain")
        XCTAssertEqual(counter.value, 2)
    }

    func testNetworkFailureDoesNotAutomaticallyRetryAction() async throws {
        let counter = LockedCounter()
        let (client, _) = makeClient { _ in counter.increment(); throw URLError(.networkConnectionLost) }
        _ = try await client.restore()
        do {
            let _: ActionResponse = try await client.mutate("/v1/projects/1/deploy", body: ["branch": "main"], idempotencyKey: "deploy-1")
            XCTFail("Expected connection loss")
        } catch { XCTAssertTrue(error is URLError) }
        XCTAssertEqual(counter.value, 1)
    }
}

private final class LockedCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.lock(); defer { lock.unlock() }; return count }
    func increment() { lock.lock(); defer { lock.unlock() }; count += 1 }
}

final class ProjectPresentationTests: XCTestCase {
    private func project(id: String = "project-1", provider: Provider = .circleci,
                         name: String = "API", watched: Bool = true) -> ProjectSummary {
        .init(id: id, connectionId: "connection-1", provider: provider, name: name,
              repository: "fntune/api", isWatched: watched)
    }

    private func build(_ id: String, projectId: String = "project-1", provider: Provider = .circleci,
                       branch: String = "main", status: String = "success", started: Double? = 100,
                       updated: Double = 200) -> BuildSummary {
        .init(id: id, projectId: projectId, provider: provider, projectName: "API", branch: branch,
              status: status, commit: nil, author: nil, startedAt: started.map(Date.init(timeIntervalSince1970:)),
              finishedAt: nil, updatedAt: Date(timeIntervalSince1970: updated), url: nil, environment: nil)
    }

    func testLatestRunUsesStartTimeInsteadOfOlderRunsRecentStatusUpdate() {
        let model = ProjectCardModel(project: project(), builds: [
            build("older-running", status: "running", started: 100, updated: 500),
            build("latest-success", started: 200, updated: 210)
        ])
        XCTAssertEqual(model.branches.count, 1)
        XCTAssertEqual(model.branches[0].latestBuild.id, "latest-success")
        XCTAssertEqual(model.branches[0].builds.map(\.id), ["latest-success", "older-running"])
        XCTAssertEqual(model.aggregateStatus.rawValue, "success")
    }

    func testMissingStartUsesUpdateTimeAndEqualTimestampsHaveStableOrder() {
        let builds = [build("z", started: 100), build("b", started: nil, updated: 200),
                      build("a", started: 200)]
        let first = ProjectCardModel(project: project(), builds: builds)
        let reversed = ProjectCardModel(project: project(), builds: builds.reversed())
        XCTAssertEqual(first.builds.map(\.id), ["a", "b", "z"])
        XCTAssertEqual(first.branches[0].latestBuild.id, reversed.branches[0].latestBuild.id)
    }

    func testProjectAndProviderIdentityBothScopeBranches() {
        let builds = [build("matching"), build("other-project", projectId: "project-2", branch: "develop"),
                      build("other-provider", provider: .vercel, branch: "preview")]
        let circle = ProjectCardModel(project: project(), builds: builds)
        let vercel = ProjectCardModel(project: project(provider: .vercel), builds: builds)
        XCTAssertEqual(circle.builds.map(\.id), ["matching"])
        XCTAssertEqual(vercel.builds.map(\.id), ["other-provider"])
        XCTAssertNotEqual(circle.id, vercel.id)
    }

    func testVisibleBranchesPrioritizeApprovalsThenActiveThenRecentRuns() {
        let model = ProjectCardModel(project: project(), builds: [
            build("recent", branch: "main", started: 500),
            build("failed", branch: "fix", status: "failed", started: 400),
            build("running", branch: "develop", status: "running", started: 300),
            build("queued", branch: "release", status: "queued", started: 200),
            build("approval", branch: "production", status: "approval", started: 100)
        ])
        XCTAssertEqual(model.branches.map(\.name), ["production", "develop", "release", "main", "fix"])
        XCTAssertEqual(model.visibleBranches.map(\.name), ["production", "develop", "release"])
        XCTAssertEqual(model.aggregateStatus.rawValue, "on_hold")
    }

    func testAggregateStatusUsesAttentionPrecedenceAcrossLatestBranchRuns() {
        let candidates = [build("success", branch: "main"),
                          build("failed", branch: "fix", status: "infrastructure_fail"),
                          build("active", branch: "develop", status: "queued"),
                          build("approval", branch: "release", status: "approval")]
        let expected = ["success", "failed", "running", "on_hold"]
        for count in 1...candidates.count {
            let model = ProjectCardModel(project: project(), builds: Array(candidates.prefix(count)))
            XCTAssertEqual(model.aggregateStatus.rawValue, expected[count - 1])
        }
    }

    func testWatchedProjectsRetainEmptyProjectsAndExcludeUnwatchedProjects() {
        let projects = [project(name: "Zulu"), project(id: "empty", name: "Alpha"),
                        project(id: "hidden", name: "Hidden", watched: false)]
        let models = ProjectCardModel.watchedProjects(projects, builds: [build("run")])
        XCTAssertEqual(models.map { $0.project.name }, ["Alpha", "Zulu"])
        XCTAssertTrue(models[0].branches.isEmpty)
        XCTAssertTrue(models[0].visibleBranches.isEmpty)
        XCTAssertEqual(models[0].aggregateStatus.rawValue, "unknown")
    }

    func testCanceledLatestRunsKeepTheirKnownAggregateStatus() {
        let model = ProjectCardModel(project: project(), builds: [
            build("canceled-main", branch: "main", status: "canceled"),
            build("canceled-develop", branch: "develop", status: "canceled")
        ])
        XCTAssertEqual(model.aggregateStatus.rawValue, "canceled")
    }

    func testSearchFindsProjectRepositoryProviderAndBranchesIncludingBeyondFirstThree() {
        let model = ProjectCardModel(project: project(), builds: [
            build("a", branch: "main", started: 400), build("b", branch: "develop", started: 300),
            build("c", branch: "staging", started: 200), build("d", branch: "feature/checkout", started: 100)
        ])
        for query in ["api", "FNTUNE", "CircleCI", "CHECKOUT", "  develop\n", " \n"] {
            XCTAssertTrue(model.matches(search: query), "Expected a match for \(query)")
        }
        XCTAssertFalse(model.matches(search: "missing-project"))
    }
}
