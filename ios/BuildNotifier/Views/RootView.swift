import SwiftUI
import AuthenticationServices

struct RootView: View {
    @Environment(AppStore.self) private var store
    @AppStorage("runsnext.appearance") private var appearance = "system"

    private var selectedAppearance: String {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if store.configuration.isDemo, let index = args.firstIndex(of: "--screenshot-appearance"), args.indices.contains(index + 1) { return args[index + 1] }
        #endif
        return appearance
    }

    var body: some View {
        @Bindable var store = store
        Group {
            if store.isStarting {
                VStack(spacing: 20) { Text("runsnext").font(.title2.bold()); ProgressView("Loading your projects…").font(.subheadline) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(RunTheme.canvas)
            } else if !store.isSignedIn {
                WelcomeView()
            } else if store.isSettingUp {
                SetupView()
            } else {
                TabView(selection: $store.selectedTab) {
                    Tab("Projects", systemImage: "square.grid.2x2", value: 0) {
                        NavigationStack(path: $store.dashboardPath) {
                            DashboardView().navigationDestination(for: AppRoute.self, destination: destination)
                        }
                    }
                    Tab("Activity", systemImage: "waveform.path", value: 1) {
                        NavigationStack(path: $store.activityPath) {
                            ActivityView().navigationDestination(for: AppRoute.self, destination: destination)
                        }
                    }
                    Tab("Settings", systemImage: "slider.horizontal.3", value: 2) {
                        NavigationStack(path: $store.settingsPath) {
                            SettingsView().navigationDestination(for: AppRoute.self, destination: destination)
                        }
                    }
                }
            }
        }
        .tint(RunTheme.accent)
        .preferredColorScheme(selectedAppearance == "dark" ? .dark : selectedAppearance == "light" ? .light : nil)
        .alert("Unable to complete request", isPresented: Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })) {
            Button("OK") { store.errorMessage = nil }
        } message: { Text(store.errorMessage ?? "") }
        .alert("runsnext", isPresented: Binding(get: { store.notice != nil }, set: { if !$0 { store.notice = nil } })) {
            Button("OK") { store.notice = nil }
        } message: { Text(store.notice ?? "") }
    }

    @ViewBuilder private func destination(_ route: AppRoute) -> some View {
        switch route {
        case .project(let id): ProjectDetailView(projectID: id)
        case .build(let id): BuildDetailView(buildID: id)
        case .manageProjects: ManageProjectsView()
        }
    }
}

private struct WelcomeView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    @State private var nonce: AppleSignInNonce?
    @State private var signingIn = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                VStack(spacing: 16) {
                    Image(systemName: "hammer.circle.fill")
                        .font(.system(size: 72)).foregroundStyle(.blue)
                        .accessibilityHidden(true)
                    Text("Welcome to runsnext")
                        .font(.largeTitle.bold()).multilineTextAlignment(.center)
                    Text("Follow your CircleCI builds and Vercel deployments.")
                        .font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }.frame(maxWidth: .infinity).padding(.top, 40)
                VStack(alignment: .leading, spacing: 28) {
                    feature("Your projects", detail: "See the latest run on every branch.", symbol: "square.stack.3d.up")
                    feature("Build notifications", detail: "Choose alerts for results, starts, and approvals.", symbol: "bell.badge")
                    feature("Workflow actions", detail: "Approve, retry, or cancel CircleCI runs.", symbol: "checkmark.circle")
                }.padding(.vertical, 16)
            }.padding(28)
        }
        .background(Color(uiColor: .systemBackground))
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 12) {
                if store.configuration.baseURL == nil {
                    Text("This installation needs a service connection. Contact support for a configured build.")
                        .font(.callout).foregroundStyle(.secondary)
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
                    .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                    .frame(height: 50).clipShape(.rect(cornerRadius: 8))
                    .disabled(signingIn).accessibilityIdentifier("signInWithApple")
                    if signingIn { ProgressView("Signing in…").font(.caption) }
                    Text("Connect a provider after signing in.").font(.footnote).foregroundStyle(.secondary)
                }
                HStack(spacing: 24) {
                    if let privacy = store.configuration.privacyURL { Link("Privacy", destination: privacy) }
                    if let support = store.configuration.supportURL { Link("Support", destination: support) }
                }.font(.footnote)
            }
            .padding(.horizontal, 28).padding(.vertical, 16)
            .background(Color(uiColor: .systemBackground))
        }
    }

    private func feature(_ title: String, detail: String, symbol: String) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: symbol).font(.title2).foregroundStyle(.blue)
                .frame(width: 32).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        }.accessibilityElement(children: .combine)
    }
}
