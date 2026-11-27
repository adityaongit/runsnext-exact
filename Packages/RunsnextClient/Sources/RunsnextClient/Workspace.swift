import Foundation

public struct WorkspaceResponse: Codable {
    public let connections: [Connection]
    public let projects: [ProjectSummary]
    public let preferences: NotificationPreferences
    public let watchLimit: Int
    public let repositories: RepositoriesResponse
    public let armedBuildIds: [String]?

    public var armedBuildIDSet: Set<String> { Set(armedBuildIds ?? []) }

    public var productionBranches: [String] { preferences.effectiveProductionBranches }

    /// Whether the server stores production branches. Older servers leave them out and reject them.
    public var supportsProductionBranches: Bool { preferences.productionBranches != nil }

    public func replacing(preferences: NotificationPreferences) -> WorkspaceResponse {
        WorkspaceResponse(connections: connections, projects: projects, preferences: preferences,
                          watchLimit: watchLimit, repositories: repositories, armedBuildIds: armedBuildIds)
    }

    /// The signed-in person's logins, lowercased. A CircleCI connection's label is the login
    /// CircleCI returned for its token, the same value the server matches for "My builds only".
    /// CircleCI and Vercel both report GitHub logins as authors, so one set covers both.
    public var viewerLogins: Set<String> { connections.viewerLogins }

    public init(connections: [Connection], projects: [ProjectSummary], preferences: NotificationPreferences,
                watchLimit: Int, repositories: RepositoriesResponse, armedBuildIds: [String]? = nil) {
        self.connections = connections
        self.projects = projects
        self.preferences = preferences
        self.watchLimit = watchLimit
        self.repositories = repositories
        self.armedBuildIds = armedBuildIds
    }
}

extension Array where Element == Connection {
    /// The signed-in person's logins, lowercased. See `WorkspaceResponse.viewerLogins`.
    public var viewerLogins: Set<String> {
        Set(filter { $0.provider == .circleci }.map { $0.label.lowercased() })
    }
}

public enum WorkspaceRead {
    case unchanged
    case updated(WorkspaceResponse, etag: String?)
}

public struct CachedWorkspaceSnapshot: Codable {
    public static let key = "workspace-v2"
    public let workspace: WorkspaceResponse
    public let etag: String?

    public init(workspace: WorkspaceResponse, etag: String?) {
        self.workspace = workspace
        self.etag = etag
    }
}

public enum MonitoringMode: String, Codable, CaseIterable, Identifiable {
    case legacy, webhook, manual
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .legacy: "Scheduled checks"
        case .webhook: "Webhooks"
        case .manual: "Manual refresh"
        }
    }
}

public enum HookKind: String, Codable {
    case provider
    case circleciSignal = "circleci-signal"
}

public struct ProjectMonitoring: Decodable {
    public let mode: MonitoringMode
    public let hooks: [ProjectHook]
}

public struct ProjectHook: Decodable, Identifiable {
    public let id: String
    public let kind: HookKind
    public let configured: Bool
    public let verified: Bool
    public let lastDeliveryAt: Date?
}

public struct HookConfiguration: Decodable {
    public let id: String
    public let kind: HookKind
    public let secret: String?
    public let lastDeliveryAt: Date?
}

extension APIClient {
    public func projectMonitoring(_ projectID: String) async throws -> ProjectMonitoring {
        try await get("/v1/projects/\(Self.component(projectID))/monitoring")
    }

    public func configureHook(_ projectID: String, kind: HookKind, secret: String? = nil) async throws -> HookConfiguration {
        var body = ["kind": kind.rawValue]
        if let secret { body["secret"] = secret }
        return try await mutate("/v1/projects/\(Self.component(projectID))/hooks", body: body)
    }

    public func setMonitoringMode(_ projectID: String, mode: MonitoringMode) async throws -> ProjectMonitoring {
        try await mutate("/v1/projects/\(Self.component(projectID))/monitoring", method: "PUT", body: ["mode": mode.rawValue])
    }

    public func refreshProject(_ projectID: String) async throws {
        let _: EmptyResponse = try await mutate("/v1/projects/\(Self.component(projectID))/refresh")
    }

    public func refreshCatalog(_ connectionID: String) async throws -> ProjectListResponse {
        try await mutate("/v1/connections/\(Self.component(connectionID))/projects/refresh")
    }

    public func setFollowMode(_ projectID: String, followMode: ProjectFollowMode) async throws -> ProjectSummary {
        try await mutate("/v1/projects/\(Self.component(projectID))/watch", method: "PUT", body: ["followMode": followMode.rawValue])
    }

    /// Replaces the production branch patterns and leaves the alert switches as they are.
    public func setProductionBranches(_ patterns: [String]) async throws -> NotificationPreferences {
        try await mutate("/v1/preferences", method: "PUT", body: ["productionBranches": patterns])
    }

    public func armAutoApprove(_ buildID: String) async throws -> AutoApproveResponse {
        try await mutate("/v1/builds/\(Self.component(buildID))/auto-approve", method: "POST")
    }

    public func disarmAutoApprove(_ buildID: String) async throws {
        let _: EmptyResponse = try await mutate("/v1/builds/\(Self.component(buildID))/auto-approve", method: "DELETE")
    }
}
