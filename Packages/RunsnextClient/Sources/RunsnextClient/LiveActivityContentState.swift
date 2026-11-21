import Foundation

public struct LiveActivityContentState: Codable, Hashable {
    public let status: String
    public let branch: String
    public let projectName: String
    public let updatedAt: Double

    public init(status: String, branch: String, projectName: String, updatedAt: Double) {
        self.status = status
        self.branch = branch
        self.projectName = projectName
        self.updatedAt = updatedAt
    }
}
