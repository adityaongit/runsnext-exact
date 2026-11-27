import XCTest
@testable import RunsnextClient

final class ParityPresentationTests: XCTestCase {
    private func project(
        id: String,
        provider: Provider = .circleci,
        name: String,
        repository: String? = "https://github.com/org/app",
        watched: Bool = true,
        followMode: ProjectFollowMode = .all
    ) -> ProjectSummary {
        ProjectSummary(
            id: id, connectionId: "conn-\(provider.rawValue)", provider: provider,
            name: name, repository: repository, isWatched: watched,
            monitoringMode: .webhook, followMode: followMode
        )
    }

    private func build(
        id: String,
        projectId: String,
        provider: Provider = .circleci,
        projectName: String = "app",
        branch: String = "main",
        status: String = "success",
        started: TimeInterval = 100,
        updated: TimeInterval? = nil,
        workflowName: String? = nil,
        environment: String? = nil,
        commitMessage: String? = nil,
        prNumber: Int? = nil,
        prURL: String? = nil,
        previewURL: String? = nil
    ) -> BuildSummary {
        BuildSummary(
            id: id, projectId: projectId, provider: provider, projectName: projectName,
            branch: branch, status: status, commit: "abc1234", author: "octocat",
            startedAt: Date(timeIntervalSince1970: started), finishedAt: nil,
            updatedAt: Date(timeIntervalSince1970: updated ?? started),
            url: "https://app.circleci.com/pipelines/gh/org/app/1",
            environment: environment, commitMessage: commitMessage, workflowName: workflowName,
            pullRequestNumber: prNumber, pullRequestUrl: prURL, previewUrl: previewURL
        )
    }

    func testMergesCircleCIAndVercelByNormalizedRepositoryAndPreservesBranchUnion() {
        let circle = project(id: "c1", provider: .circleci, name: "app", repository: "https://github.com/org/app.git")
        let vercel = project(id: "v1", provider: .vercel, name: "app-web", repository: "https://github.com/org/app/")
        let presentation = WorkspacePresentation.build(projects: [circle, vercel], builds: [
            build(id: "b1", projectId: "c1", provider: .circleci, branch: "feat/pay", status: "running", started: 200,
                  commitMessage: "Add payments", prNumber: 42, prURL: "https://github.com/org/app/pull/42"),
            build(id: "d1", projectId: "v1", provider: .vercel, projectName: "app-web", branch: "feat/pay", status: "success",
                  started: 210, environment: "preview", previewURL: "https://app-git-feat-pay.vercel.app"),
            build(id: "d2", projectId: "v1", provider: .vercel, projectName: "app-web", branch: "docs-only", status: "success",
                  started: 150, environment: "preview"),
        ], armedBuildIDs: ["b1"])

        XCTAssertEqual(presentation.repoCards.count, 1)
        let card = presentation.repoCards[0]
        XCTAssertEqual(card.title, "app")
        XCTAssertEqual(card.providersLabel, "CircleCI + Vercel")
        XCTAssertEqual(card.branches.map(\.branch), ["feat/pay", "docs-only"])
        XCTAssertEqual(card.branches[0].circleCIBuild?.id, "b1")
        XCTAssertEqual(card.branches[0].vercelDeployments.map(\.id), ["d1"])
        XCTAssertEqual(card.branches[0].pullRequestNumber, 42)
        XCTAssertEqual(card.branches[0].previewURL?.absoluteString, "https://app-git-feat-pay.vercel.app")
        XCTAssertTrue(card.branches[0].isAutoApproveArmed)
        XCTAssertTrue(presentation.hasActiveBuilds)
    }

    func testSeparatesDeployHoldsFromRegularAttentionAndMarksSupersededHolds() {
        let circle = project(id: "c1", provider: .circleci, name: "api")
        let presentation = WorkspacePresentation.build(projects: [circle], builds: [
            build(id: "hold-old", projectId: "c1", branch: "feat/a", status: "approval", started: 100, workflowName: "devnet-manual-deploy"),
            build(id: "newer-on-a", projectId: "c1", branch: "feat/a", status: "running", started: 200, workflowName: "test"),
            build(id: "regular-approval", projectId: "c1", branch: "release", status: "approval", started: 150, workflowName: "release-pipeline"),
            build(id: "live-devnet", projectId: "c1", branch: "feat/live", status: "success", started: 300, workflowName: "devnet-manual-deploy"),
        ])

        XCTAssertEqual(presentation.deployHolds.count, 1)
        XCTAssertEqual(presentation.deployHolds[0].build.id, "hold-old")
        XCTAssertEqual(presentation.deployHolds[0].environment, .devnet)
        XCTAssertTrue(presentation.deployHolds[0].isSuperseded)

        XCTAssertEqual(presentation.attentionRuns.map(\.id), ["regular-approval"])
        XCTAssertTrue(presentation.hasPendingApproval)

        let liveRow = presentation.repoCards[0].branches.first { $0.branch == "feat/live" }
        XCTAssertEqual(liveRow?.deployBadges, [DeployBadgeModel(environment: .devnet, isDeploying: false)])
    }

    func testSafeLinkAcceptsBothRunsnextAndLegacyBuildNotifierSchemes() {
        XCTAssertEqual(SafeLink.buildID(URL(string: "runsnext://build?id=abc-123")!), "abc-123")
        XCTAssertEqual(SafeLink.buildID(URL(string: "buildnotifier://build?id=abc-123")!), "abc-123")
        XCTAssertEqual(SafeLink.build("abc-123").scheme, "runsnext")
    }
}
