#if DEBUG
import Foundation
import UIKit

enum DemoData {
    private static let now = Date()
    static let projects: [ProjectSummary] = [
        .init(id: "circleci:api", connectionId: "demo-circle", provider: .circleci, name: "API", repository: "fntune / api", isWatched: true),
        .init(id: "circleci:web", connectionId: "demo-circle", provider: .circleci, name: "Web", repository: "fntune / web", isWatched: true),
        .init(id: "vercel:docs", connectionId: "demo-vercel", provider: .vercel, name: "Docs", repository: "fntune / docs", isWatched: true)
    ]
    static let connections: [Connection] = [
        .init(id: "demo-circle", provider: .circleci, label: "fntune", needsReconnect: false),
        .init(id: "demo-vercel", provider: .vercel, label: "fntune", needsReconnect: false)
    ]
    static let repositories: [RepositorySummary] = [
        .init(id: "fntune/api", name: "API", repository: "fntune / api", builds: [
            build(id: "circleci:demo-running", projectID: "circleci:api", project: "API", branch: "feat/faster-pipelines", status: "running", provider: .circleci, age: 163),
            build(id: "circleci:api-main", projectID: "circleci:api", project: "API", branch: "main", status: "success", provider: .circleci, age: 1200),
            build(id: "circleci:api-develop", projectID: "circleci:api", project: "API", branch: "develop", status: "success", provider: .circleci, age: 3600)
        ]),
        .init(id: "fntune/web", name: "Web", repository: "fntune / web", builds: [
            build(id: "circleci:demo-approval", projectID: "circleci:web", project: "Web", branch: "release/1.4", status: "approval", provider: .circleci, age: 420),
            build(id: "circleci:web-failed", projectID: "circleci:web", project: "Web", branch: "fix/navigation", status: "failed", provider: .circleci, age: 1800)
        ]),
        .init(id: "fntune/docs", name: "Docs", repository: "fntune / docs", builds: [
            build(id: "vercel:docs-main", projectID: "vercel:docs", project: "Docs", branch: "main", status: "success", provider: .vercel, age: 2400)
        ])
    ]
    static let activity: [ActivityEvent] = repositories.flatMap(\.builds).map {
        ActivityEvent(id: "event-\($0.id)", buildId: $0.id, projectName: $0.projectName, branch: $0.branch, status: $0.status, occurredAt: $0.updatedAt)
    }.sorted { $0.occurredAt > $1.occurredAt }

    static func detail(_ id: String) -> BuildDetail? {
        guard let build = repositories.flatMap(\.builds).first(where: { $0.id == id }) else { return nil }
        return BuildDetail(summary: build, jobs: [
                            .init(id: "install", name: "Install dependencies", status: "success", approvalRequestId: nil),
                            .init(id: "test", name: "Run tests", status: "success", approvalRequestId: nil),
                            .init(id: "deploy", name: "Deploy to production", status: build.status, approvalRequestId: build.status == "approval" ? "approval-demo" : nil)
                           ], availableActions: build.provider == .circleci ? (build.status == "approval" ? ["approve", "cancel"] : build.status == "running" ? ["cancel"] : ["retry"]) : [])
    }
    private static func build(id: String, projectID: String, project: String, branch: String, status: String, provider: Provider, age: TimeInterval) -> BuildSummary {
        .init(id: id, projectId: projectID, provider: provider, projectName: project, branch: branch, status: status,
              commit: "a4c19e87b302", author: "Alex", startedAt: now.addingTimeInterval(-age),
              finishedAt: status == "success" || status == "failed" ? now.addingTimeInterval(-age + 92) : nil,
              updatedAt: now.addingTimeInterval(-max(age - 92, 15)), url: nil, environment: "production")
    }
}
#endif

#if DEBUG
extension AppStore {
    func installDemoFixtures() {
        isSignedIn = true
        isStarting = false
        repositories = DemoData.repositories
        activity = DemoData.activity
        projects = DemoData.projects
        connections = DemoData.connections
        updatedAt = .now
        didLoadSettings = true
        notificationPermission = .authorized
        notificationRegistration = .registered
        guard let screen = configuration.screenshotScreen else { return }
        UIApplication.shared.isIdleTimerDisabled = true
        switch screen {
        case "activity": selectedTab = 1
        case "settings": selectedTab = 2
        case "onboarding": isSettingUp = true
        case "project-detail": dashboardPath = [.project("circleci:api")]
        case "build-detail": dashboardPath = [.build("circleci:demo-approval")]
        default: break
        }
    }
}
#endif
