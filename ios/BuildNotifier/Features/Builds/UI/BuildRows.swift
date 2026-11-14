import SwiftUI

struct BranchSummaryRow: View {
    let build: BuildSummary
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label {
                Text(build.branch).font(.body).foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "arrow.triangle.branch").foregroundStyle(.secondary)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    StatusLabel(status: build.status, compact: true)
                    Spacer(minLength: 8)
                    duration
                }
                VStack(alignment: .leading, spacing: 4) {
                    StatusLabel(status: build.status, compact: true)
                    duration
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var duration: some View {
        BuildDurationView(build: build).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
    }
}

struct BuildDurationView: View {
    let build: BuildSummary
    var showsAwaitingStart = true

    var body: some View {
        switch build.duration {
        case .notStarted:
            Text(showsAwaitingStart ? "Awaiting start" : "—").accessibilityLabel(showsAwaitingStart ? "Awaiting start" : "Duration unavailable")
        case .elapsed(let start):
            Text(start, style: .timer)
        case .completed(let duration):
            Text(duration.formattedDuration).accessibilityLabel("Duration \(duration.formattedDuration)")
        case .unavailable:
            Text("—").accessibilityLabel("Duration unavailable")
        }
    }
}
