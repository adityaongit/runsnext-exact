import Foundation
import RunsnextCore

/// The time a branch row shows: "running 4m" while a run is in progress, otherwise "3h ago".
/// It is computed when the row renders, so nothing ticks between workspace updates.
public enum RunSpan {
    public static func label(for build: BuildSummary?, fallback: Date, now: Date = .now) -> String {
        if let build, build.normalizedStatus.isRunning, let started = build.startedAt {
            return "running \(short(now.timeIntervalSince(started)))"
        }
        let date = build.map { $0.finishedAt ?? $0.updatedAt } ?? fallback
        let elapsed = now.timeIntervalSince(date)
        return elapsed < 60 ? "just now" : "\(short(elapsed)) ago"
    }

    public static func short(_ interval: TimeInterval) -> String {
        let seconds = max(0, Int(interval))
        if seconds < 60 { return "\(seconds)s" }
        if seconds < 3600 { return "\(seconds / 60)m" }
        if seconds < 86_400 { return "\(seconds / 3600)h" }
        return "\(seconds / 86_400)d"
    }
}

extension DeployEnvironment {
    /// A shape per environment, so the badges differ by more than color.
    public var badgeIcon: String {
        switch self {
        case .devnet: return "hexagon.fill"
        case .sigma: return "diamond.fill"
        }
    }
}
