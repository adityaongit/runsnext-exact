import SwiftUI

struct FreshnessView: View {
    let date: Date?
    let offline: Bool
    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            Label {
                message(asOf: context.date)
            } icon: {
                Image(systemName: offline ? "wifi.slash" : "clock")
                    .accessibilityHidden(true)
            }
            .font(.caption)
            .foregroundStyle(Color.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
        }
    }

    private func message(asOf now: Date) -> Text {
        guard let date, date.timeIntervalSince1970 > 0 else {
            return Text(offline ? "Offline · No saved update" : "Waiting for first sync")
        }
        if now.timeIntervalSince(date) < 60 {
            return Text(offline ? "Offline · Updated just now" : "Updated just now")
        }
        return offline
            ? Text("Offline · Updated \(date, format: .relative(presentation: .numeric))")
            : Text("Updated \(date, format: .relative(presentation: .numeric))")
    }
}
