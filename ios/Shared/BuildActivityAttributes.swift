import ActivityKit
import Foundation

struct BuildActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        let status: String
        let branch: String
        let projectName: String
        let updatedAt: Double
    }
    let buildId: String
}
