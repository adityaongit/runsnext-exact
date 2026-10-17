import SwiftUI
import AuthenticationServices

struct RootView: View {
    @Environment(AppStore.self) private var store
    @AppStorage("runsnext.appearance") private var appearance = "system"

    private var selectedAppearance: String {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let index = args.firstIndex(of: "--screenshot-appearance"), args.indices.contains(index + 1) { return args[index + 1] }
        #endif
        return appearance
    }

    var body: some View {
        @Bindable var store = store
        Group {
            if store.isStarting {
                VStack(spacing: 24) { RunWordmark(); ProgressView("Syncing your workspace…").font(.subheadline) }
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
    @ScaledMetric(relativeTo: .largeTitle) private var headingSize = 43.0
    @State private var nonce: AppleSignInNonce?
    @State private var signingIn = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                RunWordmark().padding(.top, 24)
                VStack(alignment: .leading, spacing: 14) {
                    Text("Every branch.\nOne step ahead.")
                        .font(.system(size: headingSize, weight: .bold, design: .rounded)).tracking(-1.5)
                        .minimumScaleFactor(0.8).fixedSize(horizontal: false, vertical: true)
                    Text("Your projects, live. From the first commit to the next release.")
                        .font(.title3).foregroundStyle(.secondary)
                }
                VStack(spacing: 0) {
                    HStack { Label("YOUR NEXT RELEASE", systemImage: "arrow.triangle.branch").font(.caption.weight(.bold)).tracking(1); Spacer() }
                        .foregroundStyle(RunTheme.accent).padding(.bottom, 20)
                    previewRow("main", status: "Ready to ship", symbol: "checkmark.circle.fill", color: .green)
                    Divider().padding(.vertical, 16)
                    previewRow("release / next", status: "Building", symbol: "circle.dotted", color: RunTheme.accent)
                    Divider().padding(.vertical, 16)
                    previewRow("feature / better", status: "Needs your approval", symbol: "hand.raised.fill", color: .orange)
                }.runCard(inset: 22).accessibilityLabel("Preview: follow branch progress and approvals in one place")
                VStack(alignment: .leading, spacing: 18) {
                    Label("CircleCI + Vercel, together", systemImage: "square.stack.3d.up")
                    Label("The right alert, at the right moment", systemImage: "bell.badge")
                    Label("Follow a run from your Lock Screen", systemImage: "waveform.path")
                }.font(.subheadline.weight(.medium))
                if store.configuration.baseURL == nil {
                    Text("This installation isn't connected to the runsnext service. Contact support to get a configured build.")
                        .font(.callout).foregroundStyle(.secondary).runCard()
                } else {
                    VStack(spacing: 12) {
                        SignInWithAppleButton(.continue) { request in
                            do {
                                let freshNonce = try AppleSignInNonce()
                                nonce = freshNonce; request.nonce = freshNonce.hashed
                                request.requestedScopes = []; signingIn = true
                            } catch { store.report(error) }
                        } onCompletion: { result in
                            Task { await store.signIn(result, nonce: nonce); signingIn = false; nonce = nil }
                        }
                        .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                        .frame(height: 54).clipShape(.rect(cornerRadius: 16))
                        .disabled(signingIn).accessibilityIdentifier("signInWithApple")
                        if signingIn { ProgressView("Signing in…").font(.caption) }
                        Text("Connect your provider after signing in.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 20) {
                    if let privacy = store.configuration.privacyURL { Link("Privacy", destination: privacy) }
                    if let support = store.configuration.supportURL { Link("Support", destination: support) }
                }.font(.footnote)
            }.padding(24)
        }
        .background(RunTheme.canvas)
    }

    private func previewRow(_ branch: String, status: String, symbol: String, color: Color) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 5) {
                Text(branch).font(.headline.monospaced())
                Text(status).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: symbol).font(.title3).foregroundStyle(color)
        }
    }
}
