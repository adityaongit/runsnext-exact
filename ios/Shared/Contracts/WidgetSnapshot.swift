import Foundation

struct WidgetBuild: Codable, Identifiable {
    let id: String
    let repositoryID: String
    let projectName: String
    let branch: String
    let status: String
}

struct WidgetSnapshot: Codable {
    let updatedAt: Date
    let builds: [WidgetBuild]
    let credentialFingerprint: String?
    init(updatedAt: Date, builds: [WidgetBuild], credentialFingerprint: String? = nil) {
        self.updatedAt = updatedAt
        self.builds = builds
        self.credentialFingerprint = credentialFingerprint
    }
    init(repositories: RepositoriesResponse, credentialFingerprint: String?) {
        self.init(updatedAt: repositories.updatedAt, builds: repositories.items.flatMap { repository in
            repository.builds.map { build in
                WidgetBuild(id: build.id, repositoryID: repository.id, projectName: build.projectName,
                            branch: build.branch, status: build.status)
            }
        }, credentialFingerprint: credentialFingerprint)
    }
    static let empty = WidgetSnapshot(updatedAt: .distantPast, builds: [])
}

