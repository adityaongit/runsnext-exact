#if DEBUG
import Foundation
import RunsnextClient

// Debug fixtures shared by the iPhone app and the Mac app (see `ios/project.yml`).

enum DemoDataScenario: String, CaseIterable, Identifiable {
    case demo, worst, empty, one, team

    static let preferenceKey = "runsnext.debug.demoData"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .demo: "Demo"
        case .worst: "Worst case"
        case .empty: "Empty"
        case .one: "One"
        case .team: "Team workflow"
        }
    }

    init?(argument: String) {
        switch argument.lowercased() {
        case "demo", "normal": self = .demo
        case "worst", "worst-case", "worstcase": self = .worst
        case "empty": self = .empty
        case "one": self = .one
        case "team": self = .team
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
        case .team: teamWorkflow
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
        if let own = build.jobs, !own.isEmpty {
            jobs = own
        } else if scenario == .worst {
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

    // A team that deploys through approval gates: CircleCI and Vercel on one repository, deploy
    // holds for devnet and sigma, pull requests, an armed auto-approve and a failed run.
    private static let teamWorkflow: DemoDataset = {
        let payments = "https://github.com/example/payments-api"
        let web = "https://github.com/example/web-app"
        func run(_ id: String, _ project: String, _ name: String, _ branch: String, _ status: String, age: TimeInterval,
                 provider: Provider = .circleci, workflow: String? = nil, pr: Int? = nil, title: String? = nil,
                 message: String, author: String, preview: String? = nil, environment: String? = nil,
                 armed: Bool? = nil, gate: (name: String, status: String)? = nil) -> BuildSummary {
            let terminal = ["success", "fixed", "failed", "timedout", "infrastructure_fail", "canceled"].contains(status)
            let repo = project.contains("web") ? "web-app" : "payments-api"
            return BuildSummary(
                id: id, projectId: project, provider: provider, projectName: name, branch: branch, status: status,
                commit: "9f2c41ab77d0", author: author, startedAt: now.addingTimeInterval(-age),
                finishedAt: terminal ? now.addingTimeInterval(-age + 240) : nil,
                updatedAt: now.addingTimeInterval(-max(age - 240, 0)),
                url: provider == .circleci ? "https://app.circleci.com/pipelines/github/example/\(repo)" : "https://vercel.com/example/\(repo)",
                environment: environment, commitMessage: message, workflowName: workflow,
                pullRequestNumber: pr, pullRequestTitle: title,
                pullRequestUrl: pr.map { "https://github.com/example/\(repo)/pull/\($0)" },
                previewUrl: preview, autoApproveArmed: armed,
                jobs: provider == .vercel ? [] : [
                    BuildJob(id: "\(id)-build", name: "build", status: status == "approval" ? "success" : status, approvalRequestId: nil)
                ] + (gate.map { [BuildJob(id: "\(id)-gate", name: $0.name, status: $0.status, approvalRequestId: "\(id)-request")] } ?? [])
            )
        }
        return DemoDataset(
            projects: [
                .init(id: "circleci:payments", connectionId: "demo-circle", provider: .circleci, name: "payments-api", repository: payments, isWatched: true),
                .init(id: "vercel:payments-docs", connectionId: "demo-vercel", provider: .vercel, name: "payments-docs", repository: payments, isWatched: true),
                .init(id: "circleci:web", connectionId: "demo-circle", provider: .circleci, name: "web-app", repository: web, isWatched: true)
            ],
            connections: [
                .init(id: "demo-circle", provider: .circleci, label: "priya-raman", needsReconnect: false),
                .init(id: "demo-vercel", provider: .vercel, label: "Example", needsReconnect: false)
            ],
            repositories: [
                .init(id: "example/payments-api", name: "payments-api", repository: payments, builds: [
                    run("team:ledger", "circleci:payments", "payments-api", "feat/ledger-export", "running", age: 260,
                        workflow: "build-and-deploy", pr: 482, title: "Export ledger entries as CSV",
                        message: "Stream the export instead of buffering it", author: "priya-raman"),
                    run("team:ledger-docs", "vercel:payments-docs", "payments-docs", "feat/ledger-export", "success", age: 300,
                        provider: .vercel, message: "Document the CSV export", author: "priya-raman",
                        preview: "https://payments-docs-git-feat-ledger-export.vercel.app", environment: "preview"),
                    run("team:release-hold", "circleci:payments", "payments-api", "release/2.15", "approval", age: 900,
                        workflow: "sigma-manual-deploy", pr: 486, title: "Release 2.15",
                        message: "Bump version to 2.15.0", author: "mbianchi", gate: ("approve-sigma-deploy", "approval")),
                    run("team:release-live", "circleci:payments", "payments-api", "release/2.14", "success", age: 86_400,
                        workflow: "sigma-manual-deploy", message: "Bump version to 2.14.0", author: "mbianchi"),
                    run("team:develop-hold", "circleci:payments", "payments-api", "develop", "approval", age: 5_400,
                        workflow: "devnet-manual-deploy", message: "Merge pull request #480", author: "lenafischer",
                        gate: ("approve-devnet-deploy", "approval")),
                    run("team:develop", "circleci:payments", "payments-api", "develop", "success", age: 1_800,
                        workflow: "build-and-test", message: "Merge pull request #481", author: "lenafischer"),
                    run("team:webhooks", "circleci:payments", "payments-api", "fix/webhook-retries", "failed", age: 2_700,
                        workflow: "build-and-test", pr: 479, title: "Retry webhooks with backoff",
                        message: "Cap retries at five attempts", author: "tortega"),
                    run("team:main", "circleci:payments", "payments-api", "main", "success", age: 10_800,
                        workflow: "build-and-test", message: "Release 2.14", author: "mbianchi")
                ]),
                .init(id: "example/web-app", name: "web-app", repository: web, builds: [
                    run("team:web-release", "circleci:web", "web-app", "release/web-3.8", "approval", age: 600,
                        workflow: "release", pr: 1204, title: "Web release 3.8",
                        message: "Bump web to 3.8.0", author: "aiko-t", gate: ("hold-for-release", "approval")),
                    run("team:web-hotfix", "circleci:web", "web-app", "hotfix/session-timeout", "running", age: 180,
                        workflow: "release", pr: 1207, title: "Extend idle session timeout",
                        message: "Read the timeout from config", author: "samokafor", armed: true,
                        gate: ("hold-for-release", "queued")),
                    run("team:web-deps", "circleci:web", "web-app", "chore/bump-deps", "canceled", age: 14_400,
                        workflow: "build-and-test", message: "Bump eslint to 9.12", author: "samokafor")
                ])
            ]
        )
    }()

    private static func build(id: String, projectID: String, project: String, branch: String, status: String,
                              provider: Provider, age: TimeInterval, duration: TimeInterval = 92,
                              author: String? = "Alex", commit: String? = "a4c19e87b302",
                              environment: String? = "production", hasStarted: Bool = true) -> BuildSummary {
        let terminal = ["success", "fixed", "failed", "timedout", "infrastructure_fail", "canceled", "retried", "no_tests"].contains(status)
        return .init(id: id, projectId: projectID, provider: provider, projectName: project, branch: branch, status: status,
                     commit: commit, author: author, startedAt: hasStarted ? now.addingTimeInterval(-age) : nil,
                     finishedAt: terminal ? now.addingTimeInterval(-age + duration) : nil,
                     updatedAt: now.addingTimeInterval(-max(age - duration, 0)), url: nil, environment: environment,
                     jobs: provider == .circleci ? pipeline(id: id, status: status) : [])
    }

    /// A five-job workflow stopped where the run's status says: tests fail or run, the deploy waits
    /// at its gate, or everything passed.
    private static func pipeline(id: String, status: String) -> [BuildJob] {
        let names = ["Install dependencies", "Lint", "Run tests", "Build image", "Deploy to production"]
        let statuses: [String]
        switch status {
        case "success", "fixed": statuses = Array(repeating: "success", count: 5)
        case "failed", "timedout", "infrastructure_fail": statuses = ["success", "success", "failed", "not_run", "not_run"]
        case "running", "queued": statuses = ["success", "success", "running", "not_run", "not_run"]
        case "approval", "on_hold": statuses = ["success", "success", "success", "success", "approval"]
        case "canceled": statuses = ["success", "success", "canceled", "not_run", "not_run"]
        default: return []
        }
        return zip(names, statuses).enumerated().map { index, job in
            BuildJob(id: "\(id)-job\(index)", name: job.0, status: job.1,
                     approvalRequestId: job.1 == "approval" ? "approval-demo" : nil)
        }
    }
}

// Project monitoring in the demo: API is on webhooks, Web waits for its first delivery, a Vercel project
// needs its webhook set up by hand, and any other project still polls until "Use webhooks" is pressed.
extension DemoData {
    static let webhookRefused =
        "Vercel did not allow runsnext to add a webhook to this project. Your token may need access to the project's team. Set it up by hand instead."

    private enum MonitoringFixture { case webhooks, pending, setupRequired, polling }

    private static func monitoringFixture(_ project: ProjectSummary) -> MonitoringFixture {
        if project.provider == .vercel { return .setupRequired }
        switch project.id {
        case "circleci:api", "circleci:payments": return .webhooks
        case "circleci:web": return .pending
        default: return .polling
        }
    }

    private static func project(_ id: String, scenario: DemoDataScenario) -> ProjectSummary? {
        dataset(scenario).projects.first { $0.id == id }
    }

    static func monitoring(_ projectID: String, scenario: DemoDataScenario) -> ProjectMonitoring {
        guard let project = project(projectID, scenario: scenario) else { return .init(mode: .legacy, hooks: [], pending: false) }
        let source = "demo-source-" + projectID.replacingOccurrences(of: ":", with: "-")
        switch monitoringFixture(project) {
        case .webhooks:
            return .init(mode: .webhook, hooks: [
                .init(id: source, kind: .provider, configured: true, verified: true, lastDeliveryAt: now.addingTimeInterval(-163),
                      automatic: true, pending: false, shared: true)
            ], pending: false)
        case .pending:
            return waiting(source)
        case .setupRequired:
            return .init(mode: .legacy, hooks: [
                .init(id: source, kind: .provider, configured: false, verified: false, lastDeliveryAt: nil,
                      automatic: false, pending: false, shared: false, setupError: "Vercel did not allow runsnext to add a webhook (HTTP 403).")
            ], pending: false)
        case .polling:
            return .init(mode: .legacy, hooks: [], pending: false)
        }
    }

    private static func waiting(_ source: String) -> ProjectMonitoring {
        .init(mode: .legacy, hooks: [
            .init(id: source, kind: .provider, configured: true, verified: false, lastDeliveryAt: nil,
                  automatic: true, pending: true, shared: false)
        ], pending: true)
    }

    /// What "Use webhooks" leads to for a demo project.
    static func requestWebhooks(_ projectID: String, scenario: DemoDataScenario) -> WebhookRequest {
        guard let project = project(projectID, scenario: scenario) else { return .updated(monitoring(projectID, scenario: scenario)) }
        switch monitoringFixture(project) {
        case .webhooks: return .updated(monitoring(projectID, scenario: scenario))
        case .setupRequired: return .setupRequired(webhookRefused)
        case .pending, .polling: return .updated(waiting("demo-source-" + projectID.replacingOccurrences(of: ":", with: "-")))
        }
    }

    /// One result per watched project, sorted by name the way the server sends them.
    static func switchResults(_ scenario: DemoDataScenario) -> [WebhookSwitchResult] {
        dataset(scenario).projects.filter(\.isWatched).sorted { $0.name < $1.name }.map { project in
            switch monitoringFixture(project) {
            case .webhooks: .init(projectId: project.id, outcome: .switched)
            case .setupRequired: .init(projectId: project.id, outcome: .setupRequired, message: webhookRefused)
            case .pending, .polling: .init(projectId: project.id, outcome: .pending)
            }
        }
    }
}
#endif
