import Foundation
import BuildNotifierCore

struct ProjectBranchModel: Identifiable {
    let name: String
    let latestBuild: BuildSummary

    var id: String { name }
    var lastRunAt: Date { latestBuild.startedAt ?? latestBuild.updatedAt }

    fileprivate var attentionPriority: Int {
        if latestBuild.normalizedStatus.isPending { return 0 }
        if latestBuild.normalizedStatus.isRunning { return 1 }
        return 2
    }
}

struct ProjectCardModel: Identifiable {
    let project: ProjectSummary
    let builds: [BuildSummary]
    let branches: [ProjectBranchModel]

    var id: String { "\(project.provider.rawValue):\(project.id)" }

    var aggregateStatus: BuildStatus {
        let statuses = branches.map { $0.latestBuild.normalizedStatus }
        if statuses.contains(where: \.isPending) { return .onHold }
        if statuses.contains(where: \.isRunning) { return .running }
        if statuses.contains(where: \.isFailure) { return .failed }
        if statuses.contains(where: \.isSuccess) { return .success }
        if statuses.contains(.canceled) { return .canceled }
        return .unknown
    }

    init(project: ProjectSummary, builds: [BuildSummary]) {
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

    func visibleBranches(search: String = "", filter: BuildFilter = .all) -> [ProjectBranchModel] {
        Array(matchingBranches(search: search, filter: filter).prefix(3))
    }

    func matches(search: String, filter: BuildFilter = .all) -> Bool {
        if branches.isEmpty { return filter == .all && matchesProject(search: search) }
        return !matchingBranches(search: search, filter: filter).isEmpty
    }

    private func matchingBranches(search: String, filter: BuildFilter) -> [ProjectBranchModel] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let projectMatches = matchesProject(search: query)
        return branches.filter { filter.includes($0.latestBuild) && (projectMatches || $0.name.localizedCaseInsensitiveContains(query)) }
    }

    private func matchesProject(search: String) -> Bool {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty || [project.name, project.repository ?? "", project.provider.title].contains { $0.localizedCaseInsensitiveContains(query) }
    }

    static func watchedProjects(_ projects: [ProjectSummary], builds: [BuildSummary]) -> [ProjectCardModel] {
        projects.filter(\.isWatched).map { ProjectCardModel(project: $0, builds: builds) }.sorted {
            let comparison = $0.project.name.localizedCaseInsensitiveCompare($1.project.name)
            return comparison == .orderedSame ? $0.id < $1.id : comparison == .orderedAscending
        }
    }

    fileprivate static func latestFirst(_ lhs: BuildSummary, _ rhs: BuildSummary) -> Bool {
        let leftDate = lhs.startedAt ?? lhs.updatedAt
        let rightDate = rhs.startedAt ?? rhs.updatedAt
        return leftDate == rightDate ? lhs.id < rhs.id : leftDate > rightDate
    }
}

enum BuildFilter: String, CaseIterable, Identifiable {
    case all = "All", running = "Running", failed = "Failed", approval = "Approvals"
    var id: String { rawValue }

    func includes(_ build: BuildSummary) -> Bool {
        switch self {
        case .all: true
        case .running: build.normalizedStatus.isRunning
        case .failed: build.normalizedStatus.isFailure
        case .approval: build.normalizedStatus.isPending
        }
    }
}
