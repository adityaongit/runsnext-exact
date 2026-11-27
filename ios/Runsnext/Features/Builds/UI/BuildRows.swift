import RunsnextClient
import SwiftUI

struct MergedBranchSummaryRow: View {
    let row: MergedBranchRow

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Label {
                    Text(row.branch).font(.body).foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "arrow.triangle.branch")
                        .foregroundStyle(Color.secondaryText)
                        .accessibilityHidden(true)
                }
                if let pr = row.pullRequestNumber {
                    Text("PR #\(pr)")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Color.secondaryText)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.14), in: Capsule())
                }
                if row.isAutoApproveArmed {
                    Text("Auto")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                }
            }
            if let subject = row.commitSubject, !subject.isEmpty {
                Text([row.author, subject].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(Color.secondaryText)
                    .lineLimit(1)
            }
            if !row.deployBadges.isEmpty || !row.vercelDeployments.isEmpty {
                HStack(spacing: 6) {
                    ForEach(row.deployBadges) { badge in
                        Text(badge.isDeploying ? "\(badge.environment.label)…" : badge.environment.label)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(badge.isDeploying ? Color.blue : Color.green)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background((badge.isDeploying ? Color.blue : Color.green).opacity(0.14), in: Capsule())
                    }
                    ForEach(row.vercelDeployments.prefix(2)) { deployment in
                        Label(deployment.environment == "production" ? "Vercel prod" : "Vercel preview",
                              systemImage: "triangle.fill")
                            .font(.caption2)
                            .foregroundStyle(Color.secondaryText)
                    }
                }
            }
            if let primary = row.primaryBuild {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        StatusLabel(status: primary.status, compact: true).fixedSize()
                        Spacer(minLength: 8)
                        BuildDurationView(build: primary, showsLabel: true)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Color.secondaryText)
                            .fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        StatusLabel(status: primary.status, compact: true)
                        BuildDurationView(build: primary, showsLabel: true)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Color.secondaryText)
                    }
                }
            }
        }
        .padding(.vertical, 4)
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        .accessibilityElement(children: .combine)
    }
}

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
