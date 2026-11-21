import RunsnextClient
import BuildNotifierCore
import SwiftUI

struct BuildStatusPresentation {
    enum Style { case app, widget }

    let status: String
    var style: Style = .app
    private var normalized: BuildStatus { BuildStatus(from: status) }

    var title: String {
        if style == .app, normalized == .onHold { return "Needs approval" }
        if status == "approval" { return "Needs approval" }
        return style == .app ? normalized.displayName : status.capitalized
    }

    var symbol: String {
        if style == .app { return normalized.iconName }
        switch status {
        case "success": return "checkmark.circle.fill"
        case "failed": return "xmark.circle.fill"
        case "approval": return "hand.raised.fill"
        case "running": return "arrow.trianglehead.2.clockwise.rotate.90"
        case "queued": return "clock"
        case "canceled": return "minus.circle"
        default: return "questionmark.circle"
        }
    }

    var color: Color {
        if style == .widget {
            switch status {
            case "success": return .green
            case "failed": return .red
            case "approval": return .orange
            case "running", "queued": return .blue
            default: return .secondary
            }
        }
        switch normalized.color {
        case "green": return .green
        case "red": return .red
        case "orange", "yellow": return .orange
        case "blue": return .blue
        default: return .secondary
        }
    }
}
