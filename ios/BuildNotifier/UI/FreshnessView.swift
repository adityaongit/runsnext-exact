import SwiftUI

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
