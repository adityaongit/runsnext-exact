import Foundation

/// Groups provider activity into repository cards using identical ordering on every platform.
/// Inputs are value snapshots; networking, observation and persistence belong to the caller.
public struct RepositoryGrouper {
    public let watchedProjects: [WatchedProject]
    public let watchedVercelProjects: [WatchedVercelProject]
    public let buildsByProject: [String: [Build]]
    public let deploymentsByProject: [String: [VercelDeployment]]
    public let deployedBranchBySlugByEnv: [DeployEnvironment: [String: String]]
    public let deployingBranchBySlugByEnv: [DeployEnvironment: [String: String]]
    public let maxBranchesPerProject: Int

    public init(
        watchedProjects: [WatchedProject],
        watchedVercelProjects: [WatchedVercelProject],
        buildsByProject: [String: [Build]],
        deploymentsByProject: [String: [VercelDeployment]],
        deployedBranchBySlugByEnv: [DeployEnvironment: [String: String]] = [:],
        deployingBranchBySlugByEnv: [DeployEnvironment: [String: String]] = [:],
        maxBranchesPerProject: Int = 5
    ) {
        self.watchedProjects = watchedProjects
        self.watchedVercelProjects = watchedVercelProjects
        self.buildsByProject = buildsByProject
        self.deploymentsByProject = deploymentsByProject
        self.deployedBranchBySlugByEnv = deployedBranchBySlugByEnv
        self.deployingBranchBySlugByEnv = deployingBranchBySlugByEnv
        self.maxBranchesPerProject = max(0, maxBranchesPerProject)
    }

    public func cards() -> [RepoCard] {
        var vercelByRepoSlug: [String: [WatchedVercelProject]] = [:]
        var unlinkedVercel: [WatchedVercelProject] = []
        for project in watchedVercelProjects {
            if let slug = project.repoSlug?.lowercased() {
                vercelByRepoSlug[slug, default: []].append(project)
            } else {
                unlinkedVercel.append(project)
            }
        }

        var result: [(card: RepoCard, latest: Date)] = []

        for project in watchedProjects {
            let vercel = vercelByRepoSlug.removeValue(forKey: project.slug.lowercased()) ?? []
            result.append(makeCard(
                id: project.id,
                title: project.repoName,
                circleCI: project,
                vercel: vercel
            ))
        }

        // Vercel projects deploying a repository CircleCI isn't watching get their own card,
        // one per repository so two projects on the same repo (e.g. web and docs) stay together.
        for slug in vercelByRepoSlug.keys.sorted() {
            let projects = vercelByRepoSlug[slug] ?? []
            guard let first = projects.first else { continue }
            result.append(makeCard(
                id: "vercel:\(first.id)",
                title: slug.split(separator: "/").last.map(String.init) ?? slug,
                circleCI: nil,
                vercel: projects
            ))
        }

        for project in unlinkedVercel {
            result.append(makeCard(
                id: "vercel:\(project.id)",
                title: project.projectName,
                circleCI: nil,
                vercel: [project]
            ))
        }

        return result
            .filter { !$0.card.branches.isEmpty }
            .sorted { lhs, rhs in
                if lhs.latest != rhs.latest { return lhs.latest > rhs.latest }
                if lhs.card.title != rhs.card.title {
                    return lhs.card.title.lowercased() < rhs.card.title.lowercased()
                }
                return lhs.card.id < rhs.card.id
            }
            .map(\.card)
    }

    /// One repository's card, and the timestamp it ranks by: the newest activity on it from
    /// either provider.
    private func makeCard(
        id: String,
        title: String,
        circleCI: WatchedProject?,
        vercel: [WatchedVercelProject]
    ) -> (card: RepoCard, latest: Date) {
        var buildsByBranch: [String: [Build]] = [:]
        for build in circleCI.flatMap({ buildsByProject[$0.slug] }) ?? [] {
            buildsByBranch[build.branch ?? "unknown", default: []].append(build)
        }

        var deploymentsByBranch: [String: [BranchDeployment]] = [:]
        for project in vercel {
            for deployment in deploymentsByProject[project.id] ?? [] {
                let branch = deployment.meta?.branch ?? "unknown"
                deploymentsByBranch[branch, default: []]
                    .append(BranchDeployment(project: project, deployment: deployment))
            }
        }

        // Keep the most recently active branches so feature branches surface alongside
        // main/develop instead of being crowded out. Rank and pick by timestamp rather than
        // trusting either API's response order, so the right branch wins even if the stored
        // builds or deployments are ever reordered.
        var latestByBranch: [String: Date] = [:]
        for (branch, builds) in buildsByBranch {
            latestByBranch[branch] = builds.compactMap(\.activityDate).max() ?? .distantPast
        }
        for (branch, deployments) in deploymentsByBranch {
            let latest = deployments.map(\.deployment.createdDate).max() ?? .distantPast
            latestByBranch[branch] = max(latestByBranch[branch] ?? .distantPast, latest)
        }

        let branchesByRecency = latestByBranch.keys.sorted { b1, b2 in
            let d1 = latestByBranch[b1] ?? .distantPast
            let d2 = latestByBranch[b2] ?? .distantPast
            if d1 != d2 { return d1 > d2 }
            return b1 < b2
        }

        let pinned = pinnedBranches(circleCI: circleCI, vercel: vercel)
        var selectedBranches = Array(branchesByRecency.prefix(maxBranchesPerProject))
        for branch in branchesByRecency where pinned.contains(branch) && !selectedBranches.contains(branch) {
            selectedBranches.append(branch)
        }

        let branches: [BranchActivity] = selectedBranches.map { branch in
            let jobs = buildsByBranch[branch] ?? []
            let build = jobs.max(by: {
                ($0.activityDate ?? .distantPast) < ($1.activityDate ?? .distantPast)
            })
            return BranchActivity(
                branch: branch,
                build: build,
                span: build.map { WorkflowSpan(jobs: siblings(of: $0, in: jobs)) },
                deployments: newestPerTarget(deploymentsByBranch[branch] ?? [], order: vercel)
            )
        }

        return (
            card: RepoCard(id: id, title: title, circleCI: circleCI, vercel: vercel, branches: branches),
            latest: latestByBranch.values.max() ?? .distantPast
        )
    }

    /// Branches that must show even when they are older than the top-N by recency: the branch
    /// live (or mid-deploy) on each environment, and the branch in production on Vercel.
    /// Otherwise a long-lived deploy branch silently drops off and its badge never renders.
    private func pinnedBranches(circleCI: WatchedProject?, vercel: [WatchedVercelProject]) -> Set<String> {
        var pinned: Set<String> = []

        if let slug = circleCI?.slug {
            for env in DeployEnvironment.allCases {
                if let branch = deployedBranchBySlugByEnv[env]?[slug] { pinned.insert(branch) }
                if let branch = deployingBranchBySlugByEnv[env]?[slug] { pinned.insert(branch) }
            }
        }

        for project in vercel {
            let production = (deploymentsByProject[project.id] ?? [])
                .filter(\.isProduction)
                .max(by: { $0.createdDate < $1.createdDate })
            if let branch = production?.meta?.branch { pinned.insert(branch) }
        }

        return pinned
    }

    /// One deployment per project and target, newest first, so a branch redeployed ten times
    /// shows one chip per environment rather than ten. Ordered by the project's position in the
    /// watchlist, and production before preview within a project.
    private func newestPerTarget(
        _ deployments: [BranchDeployment],
        order: [WatchedVercelProject]
    ) -> [BranchDeployment] {
        var newest: [String: BranchDeployment] = [:]
        for item in deployments {
            let key = "\(item.project.id)#\(item.deployment.target ?? "preview")"
            if let existing = newest[key], existing.deployment.createdDate >= item.deployment.createdDate {
                continue
            }
            newest[key] = item
        }

        let projectRank = Dictionary(
            uniqueKeysWithValues: order.enumerated().map { ($0.element.id, $0.offset) }
        )
        return newest.values.sorted { lhs, rhs in
            let lhsRank = projectRank[lhs.project.id] ?? order.count
            let rhsRank = projectRank[rhs.project.id] ?? order.count
            if lhsRank != rhsRank { return lhsRank < rhsRank }
            if lhs.deployment.isProduction != rhs.deployment.isProduction { return lhs.deployment.isProduction }
            return lhs.deployment.createdDate > rhs.deployment.createdDate
        }
    }

    /// The other jobs of `build`'s workflow. A build with no workflow id stands alone rather
    /// than matching every other id-less build on the branch.
    private func siblings(of build: Build, in jobs: [Build]) -> [Build] {
        guard let id = build.workflows?.workflowId else { return [build] }
        return jobs.filter { $0.workflows?.workflowId == id }
    }

}
