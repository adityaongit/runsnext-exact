import Foundation

// MARK: - Watched Vercel Project

public struct WatchedVercelProject: Codable, Identifiable, Equatable, Hashable {
    public let id: String
    public let teamId: String?
    public let projectName: String
    /// The repository this project deploys, as `org/repo` lowercased, so its deployments merge
    /// into the same card as the repository's CircleCI builds. Detected from the project's git
    /// link, and overridable in Settings for the projects Vercel reports no link for.
    public var repoSlug: String?
    public var followMode: FollowMode
    public var isEnabled: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case teamId
        case projectName
        case repoSlug
        case followMode
        case isEnabled
    }

    public init(
        from project: VercelProject,
        teamId: String?,
        followMode: FollowMode = .all
    ) {
        self.id = project.id
        self.teamId = teamId
        self.projectName = project.name
        self.repoSlug = project.repoSlug
        self.followMode = followMode
        self.isEnabled = true
    }

    public init(
        id: String,
        teamId: String?,
        projectName: String,
        repoSlug: String? = nil,
        followMode: FollowMode = .all,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.teamId = teamId
        self.projectName = projectName
        self.repoSlug = repoSlug
        self.followMode = followMode
        self.isEnabled = isEnabled
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        teamId = try container.decodeIfPresent(String.self, forKey: .teamId)
        projectName = try container.decode(String.self, forKey: .projectName)
        repoSlug = try container.decodeIfPresent(String.self, forKey: .repoSlug)
        followMode = try container.decodeIfPresent(FollowMode.self, forKey: .followMode) ?? .all
        isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
    }

    public var displayName: String {
        projectName
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    public static func == (lhs: WatchedVercelProject, rhs: WatchedVercelProject) -> Bool {
        lhs.id == rhs.id
    }
}
