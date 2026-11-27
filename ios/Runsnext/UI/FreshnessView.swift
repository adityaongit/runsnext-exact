import RunsnextClient
import SwiftUI

struct FreshnessView: View {
    let date: Date?
    let offline: Bool
    var body: some View {
        Label {
            message
        } icon: {
            Image(systemName: offline ? "wifi.slash" : "clock")
                .accessibilityHidden(true)
        }
        .font(.caption)
        .foregroundStyle(Color.secondaryText)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private var message: Text {
        guard let date, date.timeIntervalSince1970 > 0 else {
            return Text(offline ? "Offline · No saved update" : "Waiting for first sync")
        }
        return offline
            ? Text("Offline · Updated \(date, format: .dateTime.month(.abbreviated).day().hour().minute())")
            : Text("Updated \(date, format: .dateTime.month(.abbreviated).day().hour().minute())")
    }
}
