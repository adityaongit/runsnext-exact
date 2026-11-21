import RunsnextClient
import AuthenticationServices
import SwiftUI

struct ConnectionView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let provider: Provider
    var replacingConnection: Connection? = nil
    @State private var token = ""
    @State private var connecting = false
    @State private var connectingInBrowser = false
    @State private var connected = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                if connected {
                    Section {
                        Label(replacingConnection == nil ? "\(provider.title) connected" : "API token updated", systemImage: "checkmark.circle")
                        NavigationLink(replacingConnection == nil ? "Choose projects" : "View projects") { ManageProjectsView() }
                    } footer: {
                        Text(replacingConnection == nil ? "Choose the projects you want to monitor." : "Your watched projects and build history are unchanged.")
                            .foregroundStyle(Color.secondaryText)
                    }
                } else {
                    Section {
                        Text(provider == .circleci
                             ? "Use a personal API token from your CircleCI user settings. Project API tokens are not supported."
                             : "Create a Vercel access token with access to the account or team you want to monitor.")
                            .foregroundStyle(Color.secondaryText)
                    }
                    Section {
                        Link(destination: tokenURL) {
                            Label("Create a \(provider.title) token", systemImage: "arrow.up.right.square")
                        }
                        SecureField("API token", text: $token)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .privacySensitive()
                            .disabled(connecting)
                        if let error {
                            Label {
                                Text(error).foregroundStyle(.primary)
                            } icon: {
                                Image(systemName: "exclamationmark.circle")
                                    .foregroundStyle(.red).accessibilityHidden(true)
                            }
                            .font(.callout).accessibilityAddTraits(.updatesFrequently)
                        }
                        Button {
                            Task { await connect() }
                        } label: {
                            HStack(spacing: 8) {
                                Text(connecting && !connectingInBrowser ? "Connecting…" : replacingConnection == nil ? "Connect \(provider.title)" : "Replace API token")
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                if connecting && !connectingInBrowser { ProgressView().controlSize(.small) }
                            }
                        }
                        .disabled(connecting || token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    } header: { Text("Personal API token").foregroundStyle(Color.secondaryText) } footer: {
                        Text("Your token is encrypted on the runsnext server. It stays out of notifications and widgets.")
                            .foregroundStyle(Color.secondaryText)
                    }
                    if replacingConnection == nil && provider == .vercel && store.configuration.vercelOAuthEnabled {
                        Section {
                            Button { Task { await connectInBrowser() } } label: {
                                HStack(spacing: 8) {
                                    Label(connectingInBrowser ? "Connecting in browser…" : "Connect in browser", systemImage: "safari")
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    if connectingInBrowser { ProgressView().controlSize(.small) }
                                }
                            }
                            .disabled(connecting)
                        }
                    }
                }
            }
            .navigationTitle(provider.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(connected ? "Done" : "Cancel") { token = ""; dismiss() }.disabled(connecting)
                }
            }
            .interactiveDismissDisabled(connecting)
        }
    }

    private var tokenURL: URL {
        URL(string: provider == .circleci ? "https://app.circleci.com/settings/user/tokens" : "https://vercel.com/account/tokens")!
    }

    private func connect() async {
        guard !connecting else { return }
        connecting = true
        error = nil
        defer { connecting = false }
        do {
            if let replacingConnection {
                try await store.replaceCredential(for: replacingConnection, token: token)
            } else {
                try await store.connect(provider: provider, token: token)
            }
            token = ""
            connected = true
        } catch { self.error = error.localizedDescription }
    }

    private func connectInBrowser() async {
        guard !connecting else { return }
        connecting = true
        connectingInBrowser = true
        error = nil
        defer { connecting = false; connectingInBrowser = false }
        do { try await store.connectVercel(); connected = true }
        catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin { return }
        catch { self.error = error.localizedDescription }
    }
}

