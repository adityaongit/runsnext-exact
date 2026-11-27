import RunsnextClient
import ActivityKit

struct BuildActivityAttributes: ActivityAttributes {
    typealias ContentState = LiveActivityContentState
    let buildId: String
}
