import Foundation

// MARK: - Follow Mode

public enum FollowMode: String, Codable, CaseIterable {
    case all = "all"
    case mine = "mine"

    public var displayName: String {
        switch self {
        case .all: return "All builds"
        case .mine: return "My builds only"
        }
    }
}

// MARK: - Watched Project

public struct WatchedProject: Codable, Identifiable, Equatable, Hashable {
    public let id: String  // "gh/org/repo" format
    public let vcsType: String
    public let orgName: String
    public let repoName: String
    public var followMode: FollowMode
    public var isEnabled: Bool

    public init(from project: Project, followMode: FollowMode = .all) {
        self.id = "\(project.vcsTypePrefix)/\(project.username)/\(project.reponame)"
        self.vcsType = project.vcsTypePrefix
        self.orgName = project.username
        self.repoName = project.reponame
        self.followMode = followMode
        self.isEnabled = true
    }

    public init(id: String, vcsType: String, orgName: String, repoName: String, followMode: FollowMode = .all, isEnabled: Bool = true) {
        self.id = id
        self.vcsType = vcsType
        self.orgName = orgName
        self.repoName = repoName
        self.followMode = followMode
        self.isEnabled = isEnabled
    }

    public var displayName: String {
        "\(orgName)/\(repoName)"
    }

    public var slug: String {
        "\(orgName)/\(repoName)"
    }

    /// Source repository page. `vcsType` is CircleCI's short prefix ("gh"/"bb"); anything
    /// unrecognized falls back to GitHub, matching the CircleCI project defaults.
    public var repositoryURL: URL? {
        let host = vcsType == "bb" ? "bitbucket.org" : "github.com"
        return URL(string: "https://\(host)/\(orgName)/\(repoName)")
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    public static func == (lhs: WatchedProject, rhs: WatchedProject) -> Bool {
        lhs.id == rhs.id
    }
}
