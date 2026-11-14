import SwiftUI

struct ConnectionDetailView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let connection: Connection
    @State private var reconnecting: Connection?
    @State private var confirmingDisconnect = false
    @State private var disconnecting = false

    private var current: Connection { store.connections.first { $0.id == connection.id } ?? connection }

    var body: some View {
        List {
            Section {
                Label(current.label, systemImage: current.provider.symbol)
                Label(current.needsReconnect ? "Reconnect to resume monitoring" : "Connected", systemImage: current.needsReconnect ? "exclamationmark.triangle" : "checkmark.circle")
                    .foregroundStyle(current.needsReconnect ? .orange : .green)
                LabeledContent("Provider", value: current.provider.title)
                LabeledContent("Watched projects", value: "\(store.projects.filter { $0.connectionId == current.id && $0.isWatched }.count)")
            }
            Section {
                NavigationLink("Manage projects") { ManageProjectsView() }
                Button("Replace API token") { reconnecting = current }
            }
            Section {
                Button("Disconnect \(current.provider.title)", role: .destructive) { confirmingDisconnect = true }
                    .disabled(disconnecting)
            } footer: { Text("Disconnecting stops monitoring this account and removes its saved token.") }
        }
        .navigationTitle(current.provider.title).navigationBarTitleDisplayMode(.inline)
        .sheet(item: $reconnecting) { ConnectionView(provider: $0.provider, replacingConnection: $0) }
        .confirmationDialog("Disconnect \(current.label)?", isPresented: $confirmingDisconnect, titleVisibility: .visible) {
            Button("Disconnect", role: .destructive) {
                disconnecting = true
                Task {
                    await store.disconnect(current)
                    disconnecting = false
                    if !store.connections.contains(where: { $0.id == connection.id }) { dismiss() }
                }
            }
        } message: { Text("Monitoring stops for this connection. You can reconnect it at any time.") }
    }
}

