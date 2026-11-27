import XCTest
import RunsnextCore

final class StatusAndGroupingTests: XCTestCase {
    func testTerminalOutcomeWinsOverStaleRunningStatus() {
        XCTAssertEqual(BuildStatus(status: "running", outcome: "success", lifecycle: "finished"), .success)
        XCTAssertEqual(BuildStatus(status: "success", outcome: "cancelled", lifecycle: "finished"), .canceled)
        XCTAssertEqual(BuildStatus(status: "running", outcome: nil, lifecycle: "CANCELLED"), .canceled)
        XCTAssertTrue(BuildStatus(from: "infrastructure_fail").isFailure)
        XCTAssertTrue(BuildStatus(from: "on_hold").isPending)
        XCTAssertFalse(BuildStatus(from: "on_hold").isTerminal)
        XCTAssertEqual(BuildStatus(from: "future_provider_state"), .unknown)
    }

    func testVercelStatusesAcceptProviderCasing() {
        XCTAssertTrue(VercelDeploymentStatus(from: "ready").isSuccess)
        XCTAssertTrue(VercelDeploymentStatus(from: "ERROR").isFailure)
        XCTAssertTrue(VercelDeploymentStatus(from: "initializing").isRunning)
        XCTAssertFalse(VercelDeploymentStatus(from: "CANCELED").isRunning)
        XCTAssertEqual(VercelDeploymentStatus(from: nil), .unknown)
    }

    func testApprovalWaitsForUpstreamJobs() throws {
        let blocked = try JSONDecoder().decode(WorkflowJob.self, from: Data(#"{"id":"hold","name":"Deploy","status":"blocked","type":"approval"}"#.utf8))
        let held = try JSONDecoder().decode(WorkflowJob.self, from: Data(#"{"id":"hold","name":"Deploy","status":"on_hold","type":"approval"}"#.utf8))
        XCTAssertFalse(blocked.isPendingApproval)
        XCTAssertTrue(blocked.canStillRequireApproval)
        XCTAssertTrue(held.isPendingApproval)
    }

    func testRawProviderFixtureRoundTripsAndKeepsIdentity() throws {
        let build = try makeBuild(branch: "main", number: 7)
        let roundTrip = try JSONDecoder().decode(Build.self, from: JSONEncoder().encode(build))
        XCTAssertEqual(roundTrip, build)
        XCTAssertEqual(roundTrip.id, "Acme/API/7")
        XCTAssertEqual(roundTrip.buildStatus, .success)
        XCTAssertEqual(roundTrip.workflows?.workflowId, "workflow-7")
    }

    func testSameRepositoryMergesAcrossProvidersAndPreservesBranchUnion() throws {
        let circle = WatchedProject(id: "gh/Acme/API", vcsType: "gh", orgName: "Acme", repoName: "API")
        let vercel = WatchedVercelProject(id: "web", teamId: nil, projectName: "web", repoSlug: "acme/api")
        let cards = RepositoryGrouper(
            watchedProjects: [circle],
            watchedVercelProjects: [vercel],
            buildsByProject: [circle.slug: [try makeBuild(branch: "main")]],
            deploymentsByProject: [vercel.id: [try makeDeployment(id: "preview", branch: "feature/ui")]]
        ).cards()
        XCTAssertEqual(cards.count, 1)
        XCTAssertEqual(cards.first?.title, "API")
        XCTAssertEqual(Set(cards[0].branches.map(\.branch)), ["main", "feature/ui"])
        XCTAssertEqual(cards[0].vercel.map(\.id), ["web"])
        XCTAssertNil(cards[0].branches.first { $0.branch == "feature/ui" }?.build)
    }

    func testVercelProjectsShareCardWithoutCircleCIAndKeepNewestPerTarget() throws {
        let web = WatchedVercelProject(id: "web", teamId: nil, projectName: "web", repoSlug: "acme/site")
        let docs = WatchedVercelProject(id: "docs", teamId: nil, projectName: "docs", repoSlug: "ACME/SITE")
        let cards = RepositoryGrouper(
            watchedProjects: [], watchedVercelProjects: [web, docs], buildsByProject: [:],
            deploymentsByProject: [
                "web": [
                    try makeDeployment(id: "old", branch: "main", createdAt: 1000),
                    try makeDeployment(id: "new", branch: "main", createdAt: 3000),
                    try makeDeployment(id: "prod", branch: "main", createdAt: 2000, target: "production")
                ],
                "docs": [try makeDeployment(id: "docs-new", branch: "main")]
            ]
        ).cards()
        XCTAssertEqual(cards.count, 1)
        XCTAssertEqual(cards[0].branches[0].deployments.map(\.id), ["prod", "new", "docs-new"])
    }

    func testProductionBranchRemainsVisibleBeyondRecencyLimit() throws {
        let project = WatchedVercelProject(id: "web", teamId: nil, projectName: "web")
        let cards = RepositoryGrouper(
            watchedProjects: [], watchedVercelProjects: [project], buildsByProject: [:],
            deploymentsByProject: ["web": [
                try makeDeployment(id: "prod", branch: "main", createdAt: 1000, target: "production"),
                try makeDeployment(id: "new", branch: "feature/one", createdAt: 3000),
                try makeDeployment(id: "newer", branch: "feature/two", createdAt: 4000)
            ]], maxBranchesPerProject: 1
        ).cards()
        XCTAssertEqual(cards[0].branches.map(\.branch), ["feature/two", "main"])
    }

    func testCurrentDeploymentBranchRemainsVisible() throws {
        let circle = WatchedProject(id: "gh/Acme/API", vcsType: "gh", orgName: "Acme", repoName: "API")
        let cards = RepositoryGrouper(
            watchedProjects: [circle], watchedVercelProjects: [],
            buildsByProject: [circle.slug: [
                try makeBuild(branch: "deployed", number: 1, start: "2026-10-15T10:00:00Z"),
                try makeBuild(branch: "latest", number: 2, start: "2026-10-16T10:00:00Z")
            ]], deploymentsByProject: [:],
            deployedBranchBySlugByEnv: [.sigma: [circle.slug: "deployed"]], maxBranchesPerProject: 1
        ).cards()
        XCTAssertEqual(cards[0].branches.map(\.branch), ["latest", "deployed"])
    }

    func testEmptyProjectsDoNotCreateEmptyCards() {
        let cards = RepositoryGrouper(
            watchedProjects: [],
            watchedVercelProjects: [WatchedVercelProject(id: "web", teamId: nil, projectName: "web")],
            buildsByProject: [:], deploymentsByProject: [:]
        ).cards()
        XCTAssertTrue(cards.isEmpty)
    }

    func testProductionMatcherRetainsWildcardBehavior() {
        XCTAssertTrue(ProductionBranchMatcher.isProduction(branch: " RELEASE/v3 ", patterns: ["release/*"]))
        XCTAssertFalse(ProductionBranchMatcher.isProduction(branch: "feature/release", patterns: ["release/*"]))
        XCTAssertFalse(ProductionBranchMatcher.isProduction(branch: nil, patterns: ["*"]))
    }

    func testBuildAndDeployFollowsTheProductionPatternsItIsGiven() throws {
        func deploy(_ branch: String, workflow: String = "build-and-deploy") throws -> Build {
            let object: [String: Any] = [
                "build_num": 1, "branch": branch, "username": "Acme", "reponame": "API", "status": "success",
                "workflows": ["workflow_id": "workflow-1", "workflow_name": workflow]
            ]
            return try JSONDecoder().decode(Build.self, from: JSONSerialization.data(withJSONObject: object))
        }
        XCTAssertNil(DeployEnvironment.target(of: try deploy("main"), productionBranches: ["main", "master"]))
        XCTAssertEqual(DeployEnvironment.target(of: try deploy("main"), productionBranches: ["trunk", "release/*"]), .devnet)
        XCTAssertNil(DeployEnvironment.target(of: try deploy("Release/2.4"), productionBranches: ["trunk", "release/*"]))
        XCTAssertEqual(DeployEnvironment.target(of: try deploy("release/2.4", workflow: "sigma-manual-deploy"),
                                                productionBranches: ["release/*"]), .sigma)
    }

    private func makeBuild(branch: String, number: Int = 1, start: String = "2026-10-16T10:00:00Z") throws -> Build {
        let object: [String: Any] = [
            "build_num": number, "branch": branch, "username": "Acme", "reponame": "API",
            "start_time": start, "stop_time": start, "status": "success",
            "workflows": ["workflow_id": "workflow-\(number)"]
        ]
        return try JSONDecoder().decode(Build.self, from: JSONSerialization.data(withJSONObject: object))
    }

    private func makeDeployment(id: String, branch: String, createdAt: Int = 1_792_145_000_000, target: String = "preview") throws -> VercelDeployment {
        let object: [String: Any] = [
            "uid": id, "name": "web", "createdAt": createdAt, "readyState": "READY",
            "target": target, "meta": ["githubCommitRef": branch]
        ]
        return try JSONDecoder().decode(VercelDeployment.self, from: JSONSerialization.data(withJSONObject: object))
    }
}
