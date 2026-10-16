import Foundation

// MARK: - Vercel Deployment Model

public struct VercelDeployment: Codable, Identifiable, Equatable {
    public let uid: String
    public let name: String
    public let url: String?
    public let state: String?
    public let readyState: String?
    public let createdAt: Int
    public let buildingAt: Int?
    public let ready: Int?
    public let meta: VercelDeploymentMeta?
    public let creator: VercelDeploymentCreator?
    public let target: String?

    public var id: String { uid }

    /// Vercel marks production deployments with `target == "production"`;
    /// preview deployments have `target == "preview"` or null.
    public var isProduction: Bool { target == "production" }

    enum CodingKeys: String, CodingKey {
        case uid
        case name
        case url
        case state
        case readyState
        case createdAt
        case buildingAt
        case ready
        case meta
        case creator
        case target
    }

    public init(
        uid: String,
        name: String,
        url: String?,
        state: String?,
        readyState: String?,
        createdAt: Int,
        buildingAt: Int?,
        ready: Int?,
        meta: VercelDeploymentMeta?,
        creator: VercelDeploymentCreator?,
        target: String?
    ) {
        self.uid = uid
        self.name = name
        self.url = url
        self.state = state
        self.readyState = readyState
        self.createdAt = createdAt
        self.buildingAt = buildingAt
        self.ready = ready
        self.meta = meta
        self.creator = creator
        self.target = target
    }
}

// MARK: - Deployment Meta

public struct VercelDeploymentMeta: Codable, Equatable {
    public let githubCommitRef: String?
    public let githubCommitSha: String?
    public let githubCommitMessage: String?
    public let githubCommitAuthorName: String?
    public let githubCommitAuthorLogin: String?
    public let githubPrId: String?
    public let gitBranch: String?
    public let gitSha: String?
    /// The host Vercel aliases to the newest deployment on this branch. Vercel truncates and hashes
    /// it past 63 characters, so it cannot be derived from the project, branch and scope names.
    public let branchAlias: String?

    public var branch: String? {
        githubCommitRef ?? gitBranch
    }

    public var commitSha: String? {
        let sha = githubCommitSha ?? gitSha
        return sha.map { String($0.prefix(7)) }
    }

    public var prNumber: String? {
        githubPrId
    }

    public var commitMessage: String? {
        githubCommitMessage
    }

    public var authorName: String? {
        githubCommitAuthorName
    }

    public var authorLogin: String? {
        githubCommitAuthorLogin
    }

    public init(
        githubCommitRef: String?,
        githubCommitSha: String?,
        githubCommitMessage: String?,
        githubCommitAuthorName: String?,
        githubCommitAuthorLogin: String?,
        githubPrId: String?,
        gitBranch: String?,
        gitSha: String?,
        branchAlias: String?
    ) {
        self.githubCommitRef = githubCommitRef
        self.githubCommitSha = githubCommitSha
        self.githubCommitMessage = githubCommitMessage
        self.githubCommitAuthorName = githubCommitAuthorName
        self.githubCommitAuthorLogin = githubCommitAuthorLogin
        self.githubPrId = githubPrId
        self.gitBranch = gitBranch
        self.gitSha = gitSha
        self.branchAlias = branchAlias
    }
}

// MARK: - Deployment Creator

public struct VercelDeploymentCreator: Codable, Equatable {
    public let uid: String?
    public let username: String?
    public let email: String?

    public init(
        uid: String?,
        username: String?,
        email: String?
    ) {
        self.uid = uid
        self.username = username
        self.email = email
    }
}

// MARK: - Deployment Status

public enum VercelDeploymentStatus: String {
    case building = "BUILDING"
    case queued = "QUEUED"
    case ready = "READY"
    case error = "ERROR"
    case canceled = "CANCELED"
    case initializing = "INITIALIZING"
    case unknown

    public init(from state: String?) {
        if let state = state?.uppercased() {
            self = VercelDeploymentStatus(rawValue: state) ?? .unknown
        } else {
            self = .unknown
        }
    }

    public var isSuccess: Bool {
        self == .ready
    }

    public var isFailure: Bool {
        self == .error
    }

    public var isRunning: Bool {
        self == .building || self == .queued || self == .initializing
    }

    public var displayName: String {
        switch self {
        case .building: return "Building"
        case .queued: return "Queued"
        case .ready: return "Ready"
        case .error: return "Error"
        case .canceled: return "Canceled"
        case .initializing: return "Initializing"
        case .unknown: return "Unknown"
        }
    }

    public var iconName: String {
        switch self {
        case .ready: return "checkmark.circle.fill"
        case .error: return "xmark.circle.fill"
        case .canceled: return "slash.circle.fill"
        case .building, .queued, .initializing: return "arrow.triangle.2.circlepath"
        case .unknown: return "questionmark.circle"
        }
    }

    public var color: String {
        switch self {
        case .ready: return "green"
        case .error: return "red"
        case .canceled: return "gray"
        case .building, .queued, .initializing: return "yellow"
        case .unknown: return "gray"
        }
    }
}

// MARK: - Deployment Extensions

extension VercelDeployment {
    public var deploymentStatus: VercelDeploymentStatus {
        VercelDeploymentStatus(from: readyState ?? state)
    }

    public var projectName: String {
        name
    }

    public var deploymentUrl: String? {
        if let url = url {
            return "https://\(url)"
        }
        return nil
    }

    public var vercelDashboardUrl: String {
        "https://vercel.com/deployments/\(uid)"
    }

    /// The branch URL, which always serves the newest deployment on that branch, unlike
    /// `deploymentUrl` which is pinned to one commit.
    public var branchPreviewUrl: String? {
        guard !isProduction, let alias = meta?.branchAlias, !alias.isEmpty else { return nil }
        return "https://\(alias)"
    }

    /// Human-readable commit author for notifications. Prefers the GitHub login (username).
    public var authorDisplayName: String? {
        for candidate in [meta?.authorLogin, meta?.authorName] {
            if let name = candidate?.trimmingCharacters(in: .whitespaces), !name.isEmpty {
                return name
            }
        }
        return nil
    }

    public var truncatedCommitMessage: String {
        guard let message = meta?.commitMessage else { return "No commit message" }
        let firstLine = message.components(separatedBy: .newlines).first ?? message
        if firstLine.count > 50 {
            return String(firstLine.prefix(47)) + "..."
        }
        return firstLine
    }

    public var createdDate: Date {
        Date(timeIntervalSince1970: TimeInterval(createdAt) / 1000)
    }

    /// When the deployment reached the state a notification would be about.
    public var stateChangeDate: Date {
        guard let ready else { return createdDate }
        return Date(timeIntervalSince1970: TimeInterval(ready) / 1000)
    }

    public var relativeTime: String {
        let now = Date()
        let interval = now.timeIntervalSince(createdDate)

        if interval < 60 {
            return "just now"
        } else if interval < 3600 {
            let minutes = Int(interval / 60)
            return "\(minutes)m ago"
        } else if interval < 86400 {
            let hours = Int(interval / 3600)
            return "\(hours)h ago"
        } else {
            let days = Int(interval / 86400)
            return "\(days)d ago"
        }
    }
}

// MARK: - Deployments Response

public struct VercelDeploymentsResponse: Codable {
    public let deployments: [VercelDeployment]

    public init(
        deployments: [VercelDeployment]
    ) {
        self.deployments = deployments
    }
}
