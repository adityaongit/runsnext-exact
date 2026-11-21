import RunsnextClient
import SwiftUI

struct BranchSummaryRow: View {
    let build: BuildSummary
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label {
                Text(build.branch).font(.body).foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "arrow.triangle.branch")
                    .foregroundStyle(Color.secondaryText)
                    .accessibilityHidden(true)
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    StatusLabel(status: build.status, compact: true).fixedSize()
                    Spacer(minLength: 8)
                    duration.fixedSize()
                }
                VStack(alignment: .leading, spacing: 4) {
                    StatusLabel(status: build.status, compact: true)
                    duration
                }
            }
        }
        .padding(.vertical, 4)
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        .accessibilityElement(children: .combine)
    }

    private var duration: some View {
        BuildDurationView(build: build, showsLabel: true)
            .font(.caption.monospacedDigit())
            .foregroundStyle(Color.secondaryText)
    }
}

struct BuildDurationView: View {
    let build: BuildSummary
    var showsAwaitingStart = true
    var showsLabel = false

    var body: some View {
        switch build.duration {
        case .notStarted:
            Text(showsAwaitingStart ? "Awaiting start" : "—").accessibilityLabel(showsAwaitingStart ? "Awaiting start" : "Duration unavailable")
        case .elapsed(let start):
            if showsLabel {
                Text("Elapsed \(start, style: .timer)")
            } else {
                Text(start, style: .timer)
            }
        case .completed(let duration):
            Text(showsLabel ? "Duration \(duration.formattedDuration)" : duration.formattedDuration)
                .accessibilityLabel("Duration \(duration.formattedDuration)")
        case .unavailable:
            Text(showsLabel ? "Duration unavailable" : "—").accessibilityLabel("Duration unavailable")
        }
    }
}
