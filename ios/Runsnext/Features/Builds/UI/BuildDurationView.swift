import RunsnextClient
import SwiftUI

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
