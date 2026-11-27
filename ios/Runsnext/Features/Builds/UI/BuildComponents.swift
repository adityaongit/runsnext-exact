import RunsnextClient
import SwiftUI

struct StatusLabel: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let status: String
    var compact = false
    private var presentation: BuildStatusPresentation { .init(status: status, style: .app) }
    var body: some View {
        Label {
            Text(presentation.title).foregroundStyle(.primary)
        } icon: {
            Image(systemName: presentation.symbol)
                .foregroundStyle(presentation.color)
                .accessibilityHidden(true)
        }
        .labelStyle(.titleAndIcon)
        .font(compact ? .caption : .subheadline)
        .fontWeight(.medium)
        .fixedSize(horizontal: false, vertical: true)
        .contentTransition(.opacity)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: status)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Status: \(presentation.title)")
    }
}

struct BuildRow: View {
    let build: BuildSummary
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(build.branch)
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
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
            if build.author != nil || build.commit != nil {
                identity
                    .font(.caption)
                    .foregroundStyle(Color.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            timestamp
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(Color.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 8)
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        .accessibilityElement(children: .combine)
    }

    private var duration: some View {
        BuildDurationView(build: build, showsLabel: true)
            .font(.caption.monospacedDigit())
            .foregroundStyle(Color.secondaryText)
    }

    private var identity: Text {
        let author = build.author.map { Text($0) }
        let commit = build.commit.map { Text(String($0.prefix(7))).monospaced() }
        if let author, let commit { return Text("\(author) · \(commit)") }
        return author ?? commit ?? Text("")
    }

    private var timestamp: Text {
        if let start = build.startedAt {
            Text("Started \(start, format: .dateTime.month(.abbreviated).day().hour().minute())")
        } else {
            Text("Updated \(build.updatedAt, format: .dateTime.month(.abbreviated).day().hour().minute())")
        }
    }
}
