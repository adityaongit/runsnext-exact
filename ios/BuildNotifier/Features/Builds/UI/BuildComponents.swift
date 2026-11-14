import SwiftUI

struct StatusLabel: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let status: String
    var compact = false
    private var presentation: BuildStatusPresentation { .init(status: status, style: .app) }
    var body: some View {
        Label(presentation.title, systemImage: presentation.symbol)
            .font(compact ? .caption : .subheadline)
            .fontWeight(.medium)
            .foregroundStyle(presentation.color)
            .contentTransition(.opacity)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: status)
            .accessibilityLabel("Status: \(presentation.title)")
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

