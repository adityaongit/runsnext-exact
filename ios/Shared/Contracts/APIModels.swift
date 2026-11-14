import Foundation
import BuildNotifierCore

enum Provider: String, Codable, CaseIterable, Identifiable {
    case circleci, vercel
    var id: String { rawValue }
    var title: String { self == .circleci ? "CircleCI" : "Vercel" }
    var symbol: String { self == .circleci ? "circle.circle" : "triangle.fill" }
}

struct BuildSummary: Codable, Identifiable, Hashable {
    let id: String
    let projectId: String
    let provider: Provider
    let projectName: String
    let branch: String
    let status: String
    let commit: String?
    let author: String?
    let startedAt: Date?
    let finishedAt: Date?
    let updatedAt: Date
    let url: String?
    let environment: String?

    var normalizedStatus: BuildStatus { BuildStatus(from: status) }
    var isActive: Bool { normalizedStatus.isRunning || normalizedStatus.isPending }
    var safeURL: URL? { SafeLink.web(url) }
}

struct BuildDetail: Codable {
    let summary: BuildSummary
    let jobs: [BuildJob]
    let availableActions: [String]

    init(summary: BuildSummary, jobs: [BuildJob], availableActions: [String]) {
        self.summary = summary
        self.jobs = jobs
        self.availableActions = availableActions
    }

    private enum CodingKeys: String, CodingKey { case jobs, availableActions }

    init(from decoder: Decoder) throws {
        summary = try BuildSummary(from: decoder)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        jobs = try container.decode([BuildJob].self, forKey: .jobs)
        availableActions = try container.decode([String].self, forKey: .availableActions)
    }

    func encode(to encoder: Encoder) throws {
        try summary.encode(to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(jobs, forKey: .jobs)
        try container.encode(availableActions, forKey: .availableActions)
    }
}

struct BuildJob: Codable, Identifiable {
    let id: String
    let name: String
    let status: String
    let approvalRequestId: String?
}

struct RepositorySummary: Codable, Identifiable {
    let id: String
    let name: String
    let repository: String?
    let builds: [BuildSummary]
}

struct RepositoriesResponse: Codable {
    let items: [RepositorySummary]
    let updatedAt: Date
}

struct Connection: Codable, Identifiable {
    let id: String
    let provider: Provider
    let label: String
    let needsReconnect: Bool
}

struct ProjectSummary: Codable, Identifiable {
    let id: String
    let connectionId: String
    let provider: Provider
    let name: String
    let repository: String?
    var isWatched: Bool
}

struct ProjectListResponse: Decodable {
    let items: [ProjectSummary]
    let watchLimit: Int?
}

struct ActivityEvent: Codable, Identifiable {
    let id: String
    let buildId: String
    let projectName: String
    let branch: String
    let status: String
    let occurredAt: Date
}

struct ActivityResponse: Decodable {
    let items: [ActivityEvent]
    let nextCursor: String?
}

struct NotificationPreferences: Codable, Equatable {
    var success = true
    var failure = true
    var approval = true
    var started = false
}

struct ItemList<T: Decodable>: Decodable { let items: [T] }
struct SessionTokens: Codable { let accessToken: String; let refreshToken: String }
struct ActionResponse: Decodable { let id: String; let status: String }
struct OAuthResponse: Decodable { let url: URL }
struct EmptyResponse: Decodable {}

struct APIError: LocalizedError, Equatable {
    let code: String
    let message: String
    let status: Int
    var errorDescription: String? { message }
    var requiresSignIn: Bool { status == 401 }
}

struct ErrorEnvelope: Decodable {
    struct Detail: Decodable { let code: String; let message: String }
    let error: Detail
}
