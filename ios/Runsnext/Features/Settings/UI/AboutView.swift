import RunsnextClient
import SwiftUI

struct AboutView: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        List {
            Section {
                Label("runsnext", systemImage: "app")
                LabeledContent("Version") {
                    Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0")
                        .foregroundStyle(Color.secondaryText)
                }
            }
            Section {
                if let url = store.configuration.privacyURL { Link("Privacy policy", destination: url) }
                if let url = store.configuration.supportURL { Link("Get support", destination: url) }
            }
            Section {
                Text("Builds refresh about once a minute. Widgets refresh independently and show their last sync time. Apple controls background refresh and notification delivery.")
                    .font(.subheadline).foregroundStyle(Color.secondaryText)
            }
        }
        .navigationTitle("About").navigationBarTitleDisplayMode(.inline)
    }
}
