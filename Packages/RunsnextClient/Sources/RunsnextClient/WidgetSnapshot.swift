import Foundation

public struct WidgetBuild: Codable, Identifiable, Equatable {
    public let id: String
    public let repositoryID: String
    public let projectName: String
    public let branch: String
    public let status: String

    public init(id: String, repositoryID: String, projectName: String, branch: String, status: String) {
        self.id = id
        self.repositoryID = repositoryID
        self.projectName = projectName
        self.branch = branch
        self.status = status
    }
}

public struct WidgetSnapshot: Codable, Equatable {
    public let updatedAt: Date
    public let builds: [WidgetBuild]
    public let credentialFingerprint: String?
    public init(updatedAt: Date, builds: [WidgetBuild], credentialFingerprint: String? = nil) {
        self.updatedAt = updatedAt
        self.builds = builds
        self.credentialFingerprint = credentialFingerprint
    }
    public init(repositories: RepositoriesResponse, credentialFingerprint: String?) {
        self.init(updatedAt: repositories.updatedAt, builds: repositories.items.flatMap { repository in
            repository.builds.map { build in
                WidgetBuild(id: build.id, repositoryID: repository.id, projectName: build.projectName,
                            branch: build.branch, status: build.status)
            }
        }, credentialFingerprint: credentialFingerprint)
    }
    public static let empty = WidgetSnapshot(updatedAt: .distantPast, builds: [])
}
