import RunsnextCore
import SwiftUI

/// How a run's status is drawn. Running and queued stay distinct for labels but both count as
/// in progress.
public enum RowStatus: Equatable {
    case success, running, queued, failed, onHold, canceled, neutral

    public init(_ status: BuildStatus) {
        switch status {
        case .success, .fixed: self = .success
        case .running, .notRunning: self = .running
        case .queued, .scheduled: self = .queued
        case .failed, .timedout, .infrastructureFail: self = .failed
        case .onHold: self = .onHold
        case .canceled: self = .canceled
        case .retried, .noTests, .notRun, .unknown: self = .neutral
        }
    }

    public init(status: String) { self.init(BuildStatus(from: status)) }

    public var isInProgress: Bool { self == .running || self == .queued }

    /// The glyph when nothing animates. In-progress runs show a spinner while visible.
    public var symbol: String {
        switch self {
        case .success: return "checkmark.circle.fill"
        case .failed: return "xmark.circle.fill"
        case .onHold: return "pause.circle.fill"
        case .canceled: return "slash.circle"
        case .neutral: return "circle.dashed"
        case .running, .queued: return "arrow.triangle.2.circlepath"
        }
    }

    public var color: Color {
        switch self {
        case .success: return Palette.success
        case .failed: return Palette.danger
        case .onHold: return Palette.warning
        case .canceled, .running, .queued, .neutral: return Palette.textMuted
        }
    }

    /// A Vercel deployment's mark: in progress reads as warning so it stands out from muted.
    public var vercelColor: Color {
        switch self {
        case .success: return Palette.success
        case .failed: return Palette.danger
        case .running, .queued: return Palette.warning
        case .onHold, .canceled, .neutral: return Palette.textMuted
        }
    }

    public var label: String {
        switch self {
        case .success: return "Succeeded"
        case .running: return "Running"
        case .queued: return "Queued"
        case .failed: return "Failed"
        case .onHold: return "Needs approval"
        case .canceled: return "Canceled"
        case .neutral: return "Unknown status"
        }
    }
}
