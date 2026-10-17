import Foundation
import BuildNotifierCore

/// A branch is represented by its latest run, even when an older run is still active.
struct ProjectBranchModel: Identifiable {
    let name: String
    let builds: [BuildSummary]

    var id: String { name }
    var latestBuild: BuildSummary { builds[0] }
    var lastRunAt: Date { latestBuild.startedAt ?? latestBuild.updatedAt }

    fileprivate init(name: String, builds: [BuildSummary]) {
        precondition(!builds.isEmpty)
        self.name = name
        self.builds = builds.sorted(by: ProjectCardModel.latestFirst)
    }

    fileprivate var attentionPriority: Int {
        if latestBuild.normalizedStatus.isPending { return 0 }
        if latestBuild.normalizedStatus.isRunning { return 1 }
        return 2
    }
}

/// Presentation only: provider identity and project identity both scope the runs.
struct ProjectCardModel: Identifiable {
    let project: ProjectSummary
    let builds: [BuildSummary]
    let branches: [ProjectBranchModel]

    var id: String { "\(project.provider.rawValue):\(project.id)" }
    var visibleBranches: [ProjectBranchModel] { Array(branches.prefix(3)) }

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
            ProjectBranchModel(name: $0.key, builds: $0.value)
        }.sorted { lhs, rhs in
            if lhs.attentionPriority != rhs.attentionPriority {
                return lhs.attentionPriority < rhs.attentionPriority
            }
            if lhs.lastRunAt != rhs.lastRunAt { return lhs.lastRunAt > rhs.lastRunAt }
            return lhs.name < rhs.name
        }
    }

    func matches(search: String) -> Bool {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        let fields = [project.name, project.repository ?? "", project.provider.title] + branches.map(\.name)
        return fields.contains { $0.localizedCaseInsensitiveContains(query) }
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
