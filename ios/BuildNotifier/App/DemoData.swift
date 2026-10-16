#if DEBUG
import Foundation

enum DemoData {
    static let repositories: [RepositorySummary] = [
        .init(id: "fntune/api", name: "fntune / api", repository: "github.com/fntune/api", builds: [
            build(id: "circleci:demo-running", project: "API", branch: "feat/faster-pipelines", status: "running", provider: .circleci),
            build(id: "vercel:demo-ready", project: "API", branch: "main", status: "success", provider: .vercel)
        ]),
        .init(id: "fntune/web", name: "fntune / web", repository: "github.com/fntune/web", builds: [
            build(id: "circleci:demo-approval", project: "Web", branch: "release/1.4", status: "approval", provider: .circleci),
            build(id: "vercel:demo-failed", project: "Web", branch: "fix/navigation", status: "failed", provider: .vercel)
        ])
    ]
    static let projects: [ProjectSummary] = [.init(id: "circleci:demo", connectionId: "demo", provider: .circleci, name: "API", repository: "github.com/fntune/api", isWatched: true)]
    static let activity: [ActivityEvent] = repositories.flatMap(\.builds).map {
        ActivityEvent(id: "event-\($0.id)", buildId: $0.id, projectName: $0.projectName, branch: $0.branch, status: $0.status, occurredAt: $0.updatedAt)
    }
    static func detail(_ id: String) -> BuildDetail? {
        guard let build = repositories.flatMap(\.builds).first(where: { $0.id == id }) else { return nil }
        return BuildDetail(id: build.id, projectId: build.projectId, provider: build.provider, projectName: build.projectName,
                           branch: build.branch, status: build.status, commit: build.commit, author: build.author,
                           startedAt: build.startedAt, finishedAt: build.finishedAt, updatedAt: build.updatedAt, url: build.url,
                           environment: build.environment, jobs: [
                            .init(id: "test", name: "Tests", status: "success", approvalRequestId: nil),
                            .init(id: "deploy", name: "Deploy", status: build.status, approvalRequestId: build.status == "approval" ? "approval-demo" : nil)
                           ], availableActions: build.provider == .circleci ? ["retry", "cancel", "approve"] : [])
    }
    private static func build(id: String, project: String, branch: String, status: String, provider: Provider) -> BuildSummary {
        .init(id: id, projectId: "circleci:demo", provider: provider, projectName: project, branch: branch, status: status,
              commit: "a4c19e87b302", author: "Dex", startedAt: Date().addingTimeInterval(-240),
              finishedAt: status == "success" || status == "failed" ? Date().addingTimeInterval(-90) : nil,
              updatedAt: Date().addingTimeInterval(-30), url: nil, environment: "preview")
    }
}
#endif
