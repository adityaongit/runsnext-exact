import Foundation

/// One repository, with everything both providers report about it. A card exists for a watched
/// CircleCI project, for a watched Vercel project, or for the two of them linked by repository.
public struct RepoCard: Identifiable {
    /// The CircleCI project id (`gh/org/repo`), or `vercel:<projectId>` with no CircleCI side.
    public let id: String
    public let title: String
    public let circleCI: WatchedProject?
    public let vercel: [WatchedVercelProject]
    public let branches: [BranchActivity]

    public init(
        id: String,
        title: String,
        circleCI: WatchedProject?,
        vercel: [WatchedVercelProject],
        branches: [BranchActivity]
    ) {
        self.id = id
        self.title = title
        self.circleCI = circleCI
        self.vercel = vercel
        self.branches = branches
    }
}

/// One branch, with the build and the deployments shown for it. Either side can be empty: a
/// branch can have a build and no deployment, or a deployment and no build.
public struct BranchActivity: Identifiable {
    public let branch: String
    public let build: Build?
    public let span: WorkflowSpan?
    public let deployments: [BranchDeployment]

    public var id: String { branch }

    public init(
        branch: String,
        build: Build?,
        span: WorkflowSpan?,
        deployments: [BranchDeployment]
    ) {
        self.branch = branch
        self.build = build
        self.span = span
        self.deployments = deployments
    }
}

/// The newest deployment of one branch on one Vercel project and target.
public struct BranchDeployment: Identifiable {
    public let project: WatchedVercelProject
    public let deployment: VercelDeployment

    public var id: String { deployment.uid }

    public init(
        project: WatchedVercelProject,
        deployment: VercelDeployment
    ) {
        self.project = project
        self.deployment = deployment
    }
}

/// When a workflow started and, once every job it has reported is done, when it stopped.
///
/// The v1.1 builds endpoint is job-level, so a workflow spans the earliest job start to
/// the latest job stop. Reading either timestamp off one job gives the wrong answer: the
/// newest job of a long workflow starts seconds before the workflow ends.
public struct WorkflowSpan: Equatable {
    public let started: Date?
    public let stopped: Date?

    public init(jobs: [Build]) {
        started = jobs.compactMap(\.startedDate).min()
        stopped = jobs.allSatisfy(\.buildStatus.isTerminal) ? jobs.compactMap(\.stoppedDate).max() : nil
    }

    /// `inProgress` decides which end of the span to show, because the v2 workflow status
    /// knows about jobs that have not been created yet and the job list does not.
    public func label(inProgress: Bool) -> String {
        if inProgress {
            guard let started else { return "queued" }
            return "running \(Self.elapsed(since: started))"
        }
        guard let stamp = stopped ?? started else { return "unknown" }
        return "\(Self.elapsed(since: stamp)) ago"
    }

    private static func elapsed(since date: Date) -> String {
        let seconds = max(0, Date().timeIntervalSince(date))
        if seconds < 60 { return "\(Int(seconds))s" }
        if seconds < 3600 { return "\(Int(seconds / 60))m" }
        if seconds < 86400 { return "\(Int(seconds / 3600))h" }
        return "\(Int(seconds / 86400))d"
    }
}
