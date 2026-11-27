import RunsnextClient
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
                Label {
                    Text(current.needsReconnect ? "Reconnect to resume monitoring" : "Connected")
                        .foregroundStyle(.primary)
                } icon: {
                    Image(systemName: current.needsReconnect ? "exclamationmark.triangle" : "checkmark.circle")
                        .foregroundStyle(current.needsReconnect ? .orange : .green)
                        .accessibilityHidden(true)
                }
                LabeledContent("Provider") {
                    Text(current.provider.title).foregroundStyle(Color.secondaryText)
                }
                LabeledContent("Watched projects") {
                    Text(store.projects.filter { $0.connectionId == current.id && $0.isWatched }.count.formatted())
                        .foregroundStyle(Color.secondaryText)
                }
            }
            Section {
                NavigationLink("Manage projects") { ManageProjectsView() }
                Button("Refresh projects", systemImage: "arrow.clockwise") { Task { await store.refreshCatalog(current) } }
                    .disabled(current.needsReconnect)
                Button("Replace API token") { reconnecting = current }
            }
            .disabled(disconnecting)
            Section {
                Button(role: .destructive) { confirmingDisconnect = true } label: {
                    HStack(spacing: 8) {
                        Text(disconnecting ? "Disconnecting…" : "Disconnect \(current.provider.title)")
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if disconnecting { ProgressView().controlSize(.small) }
                    }
                }
                .disabled(disconnecting)
            } footer: {
                Text("Disconnecting stops monitoring this account and removes its saved token.")
                    .foregroundStyle(Color.secondaryText)
            }
        }
        .navigationTitle(current.provider.title).navigationBarTitleDisplayMode(.inline)
        .sheet(item: $reconnecting) { ConnectionView(provider: $0.provider, replacingConnection: $0) }
        .confirmationDialog("Disconnect \(current.label)?", isPresented: $confirmingDisconnect, titleVisibility: .visible) {
            Button("Disconnect", role: .destructive, action: disconnect)
        } message: { Text("Monitoring stops for this connection. You can reconnect it at any time.") }
    }

    private func disconnect() {
        guard !disconnecting else { return }
        disconnecting = true
        Task {
            defer { disconnecting = false }
            await store.disconnect(current)
            if !store.connections.contains(where: { $0.id == connection.id }) { dismiss() }
        }
    }
}

