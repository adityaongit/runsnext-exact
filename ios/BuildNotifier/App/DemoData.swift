import RunsnextClient
#if DEBUG
import Foundation
import UIKit

enum DemoDataScenario: String, CaseIterable, Identifiable {
    case demo, worst, empty, one

    static let preferenceKey = "runsnext.debug.demoData"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .demo: "Demo"
        case .worst: "Worst case"
        case .empty: "Empty"
        case .one: "One"
        }
    }

    init?(argument: String) {
        switch argument.lowercased() {
        case "demo", "normal": self = .demo
        case "worst", "worst-case", "worstcase": self = .worst
        case "empty": self = .empty
        case "one": self = .one
        default: return nil
        }
    }
}

struct DemoDataset {
    let projects: [ProjectSummary]
    let connections: [Connection]
    let repositories: [RepositorySummary]

    var activity: [ActivityEvent] {
        repositories.flatMap(\.builds).map {
            ActivityEvent(id: "event-\($0.id)", buildId: $0.id, projectName: $0.projectName,
                          branch: $0.branch, status: $0.status, occurredAt: $0.updatedAt)
        }.sorted { $0.occurredAt > $1.occurredAt }
    }
}

enum DemoData {
    private static let now = Date()

    // Keep these IDs stable for previews and the screenshot capture contract.
    static var projects: [ProjectSummary] { standard.projects }
    static var connections: [Connection] { standard.connections }
    static var repositories: [RepositorySummary] { standard.repositories }
    static var activity: [ActivityEvent] { standard.activity }

    static func dataset(_ scenario: DemoDataScenario) -> DemoDataset {
        switch scenario {
        case .demo: standard
        case .worst: worstCase
        case .empty: .init(projects: [], connections: [], repositories: [])
        case .one: singleProject
        }
    }

    private static let standard = DemoDataset(
        projects: [
            .init(id: "circleci:api", connectionId: "demo-circle", provider: .circleci, name: "API", repository: "fntune / api", isWatched: true),
            .init(id: "circleci:web", connectionId: "demo-circle", provider: .circleci, name: "Web", repository: "fntune / web", isWatched: true),
            .init(id: "vercel:docs", connectionId: "demo-vercel", provider: .vercel, name: "Docs", repository: "fntune / docs", isWatched: true)
        ],
        connections: [
            .init(id: "demo-circle", provider: .circleci, label: "fntune", needsReconnect: false),
            .init(id: "demo-vercel", provider: .vercel, label: "fntune", needsReconnect: false)
        ],
        repositories: [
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
    )

    // No string limits exist in the wire models. Use realistic names and branch
    // paths, including identifiers whose distinguishing part comes at the end.
    private static let settlement = "International Settlement & Reconciliation Platform"
    private static let settlementRepository = "northwind-financial-services / international-settlement-reconciliation"
    private static let releaseBranch = "release/2026-11-european-merchant-settlement-and-reconciliation"

    private static let worstCase = DemoDataset(
        projects: [
            .init(id: "circleci:api", connectionId: "demo-circle", provider: .circleci, name: settlement, repository: settlementRepository, isWatched: true),
            .init(id: "circleci:web", connectionId: "demo-circle", provider: .circleci, name: "Operations", repository: "northwind-financial-services / merchant-operations-console-europe", isWatched: true),
            .init(id: "circleci:operations-apac", connectionId: "demo-circle-apac", provider: .circleci, name: "Operations", repository: "northwind-asia-platform / merchant-operations-console", isWatched: true),
            .init(id: "vercel:docs", connectionId: "demo-vercel", provider: .vercel, name: "Operations", repository: "northwind-financial-services / merchant-operations-console-asia-pacific", isWatched: true),
            .init(id: "vercel:unwatched", connectionId: "demo-vercel", provider: .vercel, name: "文档与开发者体验", repository: nil, isWatched: false)
        ],
        connections: [
            .init(id: "demo-circle", provider: .circleci, label: "Northwind Financial Services — Platform Engineering", needsReconnect: true),
            .init(id: "demo-circle-apac", provider: .circleci, label: "Northwind Financial Services — Asia Pacific Engineering", needsReconnect: false),
            .init(id: "demo-vercel", provider: .vercel, label: "Northwind International Merchant Operations", needsReconnect: false)
        ],
        repositories: [
            .init(id: "fntune/api", name: settlement, repository: settlementRepository, builds: [
                build(id: "circleci:demo-running", projectID: "circleci:api", project: settlement, branch: releaseBranch, status: "running", provider: .circleci, age: 156780, author: "Aleksandra Wiśniewska-Kowalczyk", environment: "production-europe-west"),
                build(id: "circleci:api-main", projectID: "circleci:api", project: settlement, branch: "main", status: "success", provider: .circleci, age: 300, author: "J"),
                build(id: "circleci:api-develop", projectID: "circleci:api", project: settlement, branch: "fix/idempotent-reconciliation-after-provider-timeout", status: "infrastructure_fail", provider: .circleci, age: 1800, author: nil, commit: nil, environment: nil),
                build(id: "circleci:api-queued", projectID: "circleci:api", project: settlement, branch: "develop", status: "queued", provider: .circleci, age: 60, author: "Đặng Thị Ngọc Hân", hasStarted: false),
                build(id: "circleci:api-fixed", projectID: "circleci:api", project: settlement, branch: "hotfix/settlement-report-rounding", status: "fixed", provider: .circleci, age: 3600, duration: 624, author: "👩🏽‍💻 Priya"),
                build(id: "circleci:api-scheduled", projectID: "circleci:api", project: settlement, branch: "release/overnight-settlement-validation", status: "scheduled", provider: .circleci, age: 30, hasStarted: false),
                build(id: "circleci:api-pending", projectID: "circleci:api", project: settlement, branch: "main", status: "not_running", provider: .circleci, age: 30, author: nil, commit: nil, environment: nil, hasStarted: false)
            ]),
            .init(id: "fntune/web", name: "Operations", repository: "northwind-financial-services / merchant-operations-console-europe", builds: [
                build(id: "circleci:demo-approval", projectID: "circleci:web", project: "Operations", branch: releaseBranch, status: "approval", provider: .circleci, age: 420, author: "Christopher Alexander Montgomery III", environment: "production-europe-west"),
                build(id: "circleci:web-failed", projectID: "circleci:web", project: "Operations", branch: "fix/navigation-for-international-merchant-accounts", status: "failed", provider: .circleci, age: 1800, duration: 1038, author: "Seán O'Brien-Ó Súilleabháin"),
                build(id: "circleci:web-timeout", projectID: "circleci:web", project: "Operations", branch: "feature/merchant-account-migration", status: "timedout", provider: .circleci, age: 86400, duration: 7200, author: nil),
                build(id: "circleci:web-canceled", projectID: "circleci:web", project: "Operations", branch: "main", status: "canceled", provider: .circleci, age: 172800, author: "Jo", environment: nil),
                build(id: "circleci:web-not-run", projectID: "circleci:web", project: "Operations", branch: "docs/operations-runbook", status: "not_run", provider: .circleci, age: 1036800, author: nil, commit: nil, environment: nil, hasStarted: false),
                build(id: "circleci:web-retried", projectID: "circleci:web", project: "Operations", branch: "fix/notification-settings", status: "retried", provider: .circleci, age: 7200, author: "Ólafur Darri Ólafsson"),
                build(id: "circleci:web-no-tests", projectID: "circleci:web", project: "Operations", branch: "docs/international-deployment-guide", status: "no_tests", provider: .circleci, age: 2592000, author: "نور الهدى عبد الرحمن", environment: nil)
            ]),
            .init(id: "northwind/operations-apac", name: "Operations", repository: "northwind-asia-platform / merchant-operations-console", builds: [
                build(id: "circleci:operations-apac-main", projectID: "circleci:operations-apac", project: "Operations", branch: "main", status: "success", provider: .circleci, age: 900, author: "Konstantin Oberhauser-Wettstein", environment: "production-asia-pacific")
            ]),
            .init(id: "fntune/docs", name: "Operations", repository: "northwind-financial-services / merchant-operations-console-asia-pacific", builds: [
                build(id: "vercel:docs-main", projectID: "vercel:docs", project: "Operations", branch: "feature/亚太地区商户工作台", status: "success", provider: .vercel, age: 2400, author: "王秀英", environment: "preview"),
                build(id: "vercel:docs-unknown", projectID: "vercel:docs", project: "Operations", branch: "chore/provider-platform-upgrade", status: "unknown", provider: .vercel, age: 345600, author: nil, commit: nil, environment: nil, hasStarted: false)
            ])
        ]
    )

    private static let singleProject = DemoDataset(
        projects: [.init(id: "circleci:api", connectionId: "demo-circle", provider: .circleci, name: "API", repository: "fntune / api", isWatched: true)],
        connections: [.init(id: "demo-circle", provider: .circleci, label: "fntune", needsReconnect: false)],
        repositories: [.init(id: "fntune/api", name: "API", repository: "fntune / api", builds: [
            build(id: "circleci:demo-approval", projectID: "circleci:api", project: "API", branch: "main", status: "approval", provider: .circleci, age: 60)
        ])]
    )

    static func detail(_ id: String, scenario: DemoDataScenario = .demo) -> BuildDetail? {
        guard let build = dataset(scenario).repositories.flatMap(\.builds).first(where: { $0.id == id }) else { return nil }
        let jobs: [BuildJob]
        if scenario == .worst {
            jobs = [
                .init(id: "install", name: "Restore cached dependencies and verify package signatures", status: "success", approvalRequestId: nil),
                .init(id: "test", name: "Run cross-region reconciliation and backward compatibility tests", status: "success", approvalRequestId: nil),
                .init(id: "deploy", name: "Approve and deploy the merchant settlement platform to Europe West production", status: build.status, approvalRequestId: build.status == "approval" ? "approval-demo" : nil),
                .init(id: "verify", name: "Validate post-deployment health checks for all merchant regions", status: "not_run", approvalRequestId: nil)
            ]
        } else {
            jobs = [
                .init(id: "install", name: "Install dependencies", status: "success", approvalRequestId: nil),
                .init(id: "test", name: "Run tests", status: "success", approvalRequestId: nil),
                .init(id: "deploy", name: "Deploy to production", status: build.status, approvalRequestId: build.status == "approval" ? "approval-demo" : nil)
            ]
        }
        let actions: [String] = build.provider != .circleci ? [] : build.status == "approval" ? ["approve", "cancel"] : build.isActive ? ["cancel"] : ["retry"]
        return BuildDetail(summary: build, jobs: jobs, availableActions: actions)
    }

    private static func build(id: String, projectID: String, project: String, branch: String, status: String,
                              provider: Provider, age: TimeInterval, duration: TimeInterval = 92,
                              author: String? = "Alex", commit: String? = "a4c19e87b302",
                              environment: String? = "production", hasStarted: Bool = true) -> BuildSummary {
        let terminal = ["success", "fixed", "failed", "timedout", "infrastructure_fail", "canceled", "retried", "no_tests"].contains(status)
        return .init(id: id, projectId: projectID, provider: provider, projectName: project, branch: branch, status: status,
                     commit: commit, author: author, startedAt: hasStarted ? now.addingTimeInterval(-age) : nil,
                     finishedAt: terminal ? now.addingTimeInterval(-age + duration) : nil,
                     updatedAt: now.addingTimeInterval(-max(age - duration, 0)), url: nil, environment: environment)
    }
}

extension AppStore {
    func installDemoFixtures(scenario: DemoDataScenario? = nil) {
        guard configuration.isDemo else { return }
        let selected = scenario ?? configuration.demoDataScenario
        let dataset = DemoData.dataset(selected)
        demoDataScenario = selected
        isSignedIn = true
        isStarting = false
        repositories = dataset.repositories
        activity = dataset.activity
        projects = dataset.projects
        connections = dataset.connections
        nextActivityCursor = nil
        updatedAt = selected == .empty ? nil : .now
        isOffline = false
        didLoadSettings = true
        notificationPermission = .authorized
        notificationRegistration = .registered

        // Stay on the current screen when its item exists in the new fixture.
        if scenario != nil {
            dashboardPath = validDemoPath(dashboardPath)
            activityPath = validDemoPath(activityPath)
            settingsPath = validDemoPath(settingsPath)
            return
        }
        guard let screen = configuration.screenshotScreen else { return }
        UIApplication.shared.isIdleTimerDisabled = true
        switch screen {
        case "activity": selectedTab = 1
        case "settings", "connections", "notifications", "connect-circleci", "connect-vercel": selectedTab = 2
        case "onboarding": isSettingUp = true
        case "project-detail": dashboardPath = [.project("circleci:api")]
        case "build-detail": dashboardPath = [.build("circleci:demo-approval")]
        case "manage-projects": dashboardPath = [.manageProjects]
        default: break
        }
    }

    private func validDemoPath(_ path: [AppRoute]) -> [AppRoute] {
        let projectIDs = Set(projects.map(\.id))
        let buildIDs = Set(repositories.flatMap(\.builds).map(\.id))
        return path.filter { route in
            switch route {
            case .project(let id): projectIDs.contains(id)
            case .build(let id): buildIDs.contains(id)
            case .manageProjects: true
            }
        }
    }
}
#endif
