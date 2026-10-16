import Foundation
import BuildNotifierCore

// API transport types are deliberately separate from provider-specific shared models.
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

    var normalizedStatus: BuildStatus { BuildStatus(from: status == "approval" ? "on_hold" : status) }
    var isActive: Bool { normalizedStatus.isRunning || normalizedStatus.isPending }
    var safeURL: URL? { SafeLink.web(url) }
}

struct BuildDetail: Codable {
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
    let jobs: [BuildJob]
    let availableActions: [String]

    var summary: BuildSummary {
        BuildSummary(id: id, projectId: projectId, provider: provider, projectName: projectName,
                     branch: branch, status: status, commit: commit, author: author,
                     startedAt: startedAt, finishedAt: finishedAt, updatedAt: updatedAt,
                     url: url, environment: environment)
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

enum APIJSON {
    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { value in
            let container = try value.singleValueContainer()
            let string = try container.decode(String.self)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: string) { return date }
            formatter.formatOptions = [.withInternetDateTime]
            if let date = formatter.date(from: string) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid ISO 8601 date")
        }
        return decoder
    }
    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}

enum SafeLink {
    static func web(_ string: String?) -> URL? {
        guard let string, let url = URL(string: string), url.scheme?.lowercased() == "https", url.host != nil else { return nil }
        return url
    }
    static func buildID(_ url: URL) -> String? {
        guard url.scheme == "buildnotifier", url.host == "build" else { return nil }
        return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "id" }?.value
    }
    static func build(_ id: String) -> URL {
        var components = URLComponents()
        components.scheme = "buildnotifier"
        components.host = "build"
        components.queryItems = [.init(name: "id", value: id)]
        return components.url!
    }
}
