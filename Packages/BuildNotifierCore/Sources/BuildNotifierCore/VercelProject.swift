import Foundation

// MARK: - Vercel Project Model

public struct VercelProject: Codable, Identifiable, Equatable, Hashable {
    public let id: String
    public let name: String
    public let accountId: String?
    public let framework: String?
    public let createdAt: Int?
    public let updatedAt: Int?
    public let link: VercelProjectLink?

    public var displayName: String {
        name
    }

    /// The repository this project deploys, in `WatchedProject.slug` form, for the projects
    /// connected to a GitHub repo. CLI-deployed projects have no link and group on their own.
    public var repoSlug: String? {
        link?.repoSlug
    }

    public init(
        id: String,
        name: String,
        accountId: String?,
        framework: String?,
        createdAt: Int?,
        updatedAt: Int?,
        link: VercelProjectLink?
    ) {
        self.id = id
        self.name = name
        self.accountId = accountId
        self.framework = framework
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.link = link
    }
}

/// The git repository a Vercel project deploys from. Only the GitHub shape is decoded; GitLab
/// names the same fields differently and nothing in the app reads it.
public struct VercelProjectLink: Codable, Equatable, Hashable {
    public let type: String?
    public let org: String?
    public let repo: String?
    public let productionBranch: String?

    public var repoSlug: String? {
        guard type == "github", let org, let repo else { return nil }
        return "\(org)/\(repo)".lowercased()
    }

    public init(
        type: String?,
        org: String?,
        repo: String?,
        productionBranch: String?
    ) {
        self.type = type
        self.org = org
        self.repo = repo
        self.productionBranch = productionBranch
    }
}

// MARK: - Projects Response

public struct VercelProjectsResponse: Codable {
    public let projects: [VercelProject]

    public init(
        projects: [VercelProject]
    ) {
        self.projects = projects
    }
}
