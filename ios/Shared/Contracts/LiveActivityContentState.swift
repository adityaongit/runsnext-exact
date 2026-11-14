import Foundation

struct LiveActivityContentState: Codable, Hashable {
    let status: String
    let branch: String
    let projectName: String
    let updatedAt: Double
}
