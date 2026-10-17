import SwiftUI
import BuildNotifierCore

struct StatusLabel: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let status: String
    var compact = false
    private var normalized: BuildStatus { BuildStatus(from: status == "approval" ? "on_hold" : status) }
    private var statusColor: Color {
        switch normalized.color { case "green": .green; case "red": .red; case "orange": .orange; case "yellow": .orange; case "blue": RunTheme.accent; default: .secondary }
    }
    var body: some View {
        Label(status == "approval" ? "Needs approval" : normalized.displayName, systemImage: normalized.iconName)
            .font(compact ? .caption : .subheadline)
            .fontWeight(.medium)
            .foregroundStyle(statusColor)
            .contentTransition(.opacity)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: status)
            .accessibilityLabel("Status: \(status == "approval" ? "Needs approval" : normalized.displayName)")
    }
}

struct BuildRow: View {
    let build: BuildSummary
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Label(build.provider.title, systemImage: build.provider.symbol)
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                StatusLabel(status: build.status, compact: true)
            }
            Text(build.branch).font(.headline).lineLimit(2)
            HStack {
                if let commit = build.commit { Text(String(commit.prefix(7))).font(.caption.monospaced()) }
                if let author = build.author { Text(author).font(.caption).lineLimit(1) }
                Spacer()
                BuildDurationView(build: build).font(.caption.monospacedDigit())
            }
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }
}

struct FreshnessView: View {
    let date: Date?
    let offline: Bool
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: offline ? "wifi.slash" : "clock")
            if let date, date.timeIntervalSince1970 > 0 {
                Text(offline ? "Saved snapshot ·" : "Updated")
                Text(date, style: .relative)
                Text("ago")
            } else { Text("Waiting for first sync") }
        }
        .font(.caption)
        .foregroundStyle(offline ? .orange : .secondary)
        .accessibilityElement(children: .combine)
    }
}
