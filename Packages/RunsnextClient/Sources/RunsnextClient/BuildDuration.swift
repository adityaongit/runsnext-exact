import Foundation

public enum BuildDuration {
    case notStarted
    case elapsed(since: Date)
    case completed(TimeInterval)
    case unavailable
}

extension BuildSummary {
    public var duration: BuildDuration {
        guard let startedAt else { return .notStarted }
        if let finishedAt { return .completed(max(0, finishedAt.timeIntervalSince(startedAt))) }
        return isActive ? .elapsed(since: startedAt) : .unavailable
    }
}

extension TimeInterval {
    public var formattedDuration: String {
        let seconds = max(0, Int(self))
        return seconds >= 3600 ? "\(seconds / 3600)h \((seconds % 3600) / 60)m" : "\(seconds / 60)m \(seconds % 60)s"
    }
}
