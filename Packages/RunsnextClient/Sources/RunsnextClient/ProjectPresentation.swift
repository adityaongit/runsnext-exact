import Foundation
import RunsnextCore

public struct ProjectBranchModel: Identifiable {
    public let name: String
    public let latestBuild: BuildSummary

    public var id: String { name }
    public var lastRunAt: Date { latestBuild.startedAt ?? latestBuild.updatedAt }

    fileprivate var attentionPriority: Int {
        if latestBuild.normalizedStatus.isPending { return 0 }
        if latestBuild.normalizedStatus.isRunning { return 1 }
        return 2
    }
}

public struct ProjectCardModel: Identifiable {
    public let project: ProjectSummary
    public let builds: [BuildSummary]
    public let branches: [ProjectBranchModel]

    public var id: String { "\(project.provider.rawValue):\(project.id)" }

    public var aggregateStatus: BuildStatus {
        let statuses = branches.map { $0.latestBuild.normalizedStatus }
        if statuses.contains(where: \.isPending) { return .onHold }
        if statuses.contains(where: \.isRunning) { return .running }
        if statuses.contains(where: \.isFailure) { return .failed }
        if statuses.contains(where: \.isSuccess) { return .success }
        if statuses.contains(.canceled) { return .canceled }
        return .unknown
    }

    public init(project: ProjectSummary, builds: [BuildSummary]) {
        self.project = project
        self.builds = builds.filter {
            $0.projectId == project.id && $0.provider == project.provider
        }.sorted(by: Self.latestFirst)
        branches = Dictionary(grouping: self.builds, by: \.branch).map {
            ProjectBranchModel(name: $0.key, latestBuild: $0.value[0])
        }.sorted { lhs, rhs in
            if lhs.attentionPriority != rhs.attentionPriority {
                return lhs.attentionPriority < rhs.attentionPriority
            }
            if lhs.lastRunAt != rhs.lastRunAt { return lhs.lastRunAt > rhs.lastRunAt }
            return lhs.name < rhs.name
        }
    }

    public func visibleBranches(search: String = "", filter: BuildFilter = .all) -> [ProjectBranchModel] {
        Array(matchingBranches(search: search, filter: filter).prefix(3))
    }

    public func matches(search: String, filter: BuildFilter = .all) -> Bool {
        if branches.isEmpty { return filter == .all && matchesProject(search: search) }
        return !matchingBranches(search: search, filter: filter).isEmpty
    }

    public func matchingBranches(search: String, filter: BuildFilter) -> [ProjectBranchModel] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let projectMatches = matchesProject(search: query)
        return branches.filter { filter.includes($0.latestBuild) && (projectMatches || $0.name.localizedCaseInsensitiveContains(query)) }
    }

    private func matchesProject(search: String) -> Bool {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty || [project.name, project.repository ?? "", project.provider.title].contains { $0.localizedCaseInsensitiveContains(query) }
    }

    public static func watchedProjects(_ projects: [ProjectSummary], builds: [BuildSummary]) -> [ProjectCardModel] {
        let byProject = Dictionary(grouping: builds, by: \.projectId)
        return projects.filter(\.isWatched).map {
            ProjectCardModel(project: $0, builds: byProject[$0.id] ?? [])
        }.sorted { lhs, rhs in
            switch (lhs.project.sortOrder, rhs.project.sortOrder) {
            case let (l?, r?) where l != r: return l < r
            case (_?, nil): return true
            case (nil, _?): return false
            default:
                let comparison = lhs.project.name.localizedCaseInsensitiveCompare(rhs.project.name)
                return comparison == .orderedSame ? lhs.id < rhs.id : comparison == .orderedAscending
            }
        }
    }

    public static func attentionRuns(in cards: [ProjectCardModel]) -> [BuildSummary] {
        cards.flatMap(\.branches).map(\.latestBuild).filter {
            $0.normalizedStatus.isPending || $0.normalizedStatus.isFailure
        }.sorted { left, right in
            let leftPending = left.normalizedStatus.isPending
            let rightPending = right.normalizedStatus.isPending
            if leftPending != rightPending { return leftPending }
            return left.updatedAt == right.updatedAt ? left.id < right.id : left.updatedAt > right.updatedAt
        }
    }

    fileprivate static func latestFirst(_ lhs: BuildSummary, _ rhs: BuildSummary) -> Bool {
        let leftDate = lhs.startedAt ?? lhs.updatedAt
        let rightDate = rhs.startedAt ?? rhs.updatedAt
        return leftDate == rightDate ? lhs.id < rhs.id : leftDate > rightDate
    }
}

public enum BuildFilter: String, CaseIterable, Identifiable {
    case all = "All", running = "Running", failed = "Failed", approval = "Approvals"
    public var id: String { rawValue }

    public func includes(_ build: BuildSummary) -> Bool {
        switch self {
        case .all: true
        case .running: build.normalizedStatus.isRunning
        case .failed: build.normalizedStatus.isFailure
        case .approval: build.normalizedStatus.isPending
        }
    }
}
