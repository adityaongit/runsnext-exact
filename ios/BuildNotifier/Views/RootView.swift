import SwiftUI
import AuthenticationServices

struct RootView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var store = store
        Group {
            if store.isStarting {
                ProgressView("Opening Build Notifier…")
            } else if !store.isSignedIn {
                WelcomeView()
            } else {
                TabView(selection: $store.selectedTab) {
                    Tab("Builds", systemImage: "square.stack.3d.up", value: 0) {
                        NavigationStack(path: $store.dashboardPath) {
                            DashboardView()
                                .navigationDestination(for: String.self) { BuildDetailView(buildID: $0) }
                        }
                    }
                    Tab("Activity", systemImage: "waveform.path", value: 1) {
                        NavigationStack {
                            ActivityView()
                                .navigationDestination(for: String.self) { BuildDetailView(buildID: $0) }
                        }
                    }
                    Tab("Settings", systemImage: "gearshape", value: 2) {
                        NavigationStack { SettingsView() }
                    }
                }
                .tint(.blue)
            }
        }
        .alert("Unable to complete request", isPresented: Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })) {
            Button("OK") { store.errorMessage = nil }
        } message: { Text(store.errorMessage ?? "") }
        .alert("Build Notifier", isPresented: Binding(get: { store.notice != nil }, set: { if !$0 { store.notice = nil } })) {
            Button("OK") { store.notice = nil }
        } message: { Text(store.notice ?? "") }
    }
}

private struct WelcomeView: View {
    @Environment(AppStore.self) private var store
    @State private var nonce: AppleSignInNonce?
    @State private var signingIn = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Spacer(minLength: 44)
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.system(size: 52, weight: .medium))
                    .foregroundStyle(.blue)
                    .padding(24)
                    .glassEffect(.regular, in: .rect(cornerRadius: 30))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 12) {
                    Text("Your builds.\nWithin reach.")
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    Text("Follow CircleCI builds and Vercel deployments. Catch failures, approve workflows, and stay close to every release.")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 20) {
                    Label("One place for every repository", systemImage: "square.grid.2x2")
                    Label("Alerts that bring you to the build", systemImage: "bell.badge")
                    Label("Progress on your Lock Screen", systemImage: "iphone")
                }
                .font(.callout)
                if store.configuration.baseURL == nil {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Connect your server").font(.headline)
                        Text("Set BN_API_BASE_URL in Config/Local.xcconfig to your deployed backend, then rebuild. Account sign in and monitoring will be available once connected.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    .padding().background(.blue.opacity(0.08), in: .rect(cornerRadius: 20))
                } else {
                    SignInWithAppleButton(.continue) { request in
                        do {
                            let freshNonce = try AppleSignInNonce()
                            nonce = freshNonce
                            request.nonce = freshNonce.hashed
                            request.requestedScopes = []
                            signingIn = true
                        } catch { store.report(error) }
                    } onCompletion: { result in
                        Task { await store.signIn(result, nonce: nonce); signingIn = false; nonce = nil }
                    }
                    .signInWithAppleButtonStyle(.black)
                    .frame(height: 54)
                    .clipShape(.rect(cornerRadius: 16))
                    .disabled(signingIn)
                    .accessibilityIdentifier("signInWithApple")
                }
                HStack(spacing: 20) {
                    if let privacy = store.configuration.privacyURL { Link("Privacy", destination: privacy) }
                    if let support = store.configuration.supportURL { Link("Support", destination: support) }
                }.font(.footnote)
            }
            .padding(28)
        }
        .background(Color(uiColor: .systemGroupedBackground))
    }
}
