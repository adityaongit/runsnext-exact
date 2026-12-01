import RunsnextClient
import SwiftUI
import AuthenticationServices

struct WelcomeView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    @State private var nonce: AppleSignInNonce?
    @State private var signingIn = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                if let update = store.updates.bannerUpdate {
                    AppUpdateBanner(update: update) { store.updates.dismissBanner() }
                }
                VStack(spacing: 16) {
                    Image(systemName: "hammer.circle.fill")
                        .font(.system(size: 72)).foregroundStyle(.blue)
                        .accessibilityHidden(true)
                    Text("Welcome to runsnext")
                        .font(.largeTitle.bold()).multilineTextAlignment(.center)
                    Text("Follow your CircleCI builds and Vercel deployments.")
                        .font(.body).foregroundStyle(Color.secondaryText).multilineTextAlignment(.center)
                }.frame(maxWidth: .infinity).padding(.top, 40)
                VStack(alignment: .leading, spacing: 24) {
                    feature("Your projects", detail: "See the latest run on every branch.", symbol: "square.stack.3d.up")
                    feature("Build notifications", detail: "Choose alerts for results, starts, and approvals.", symbol: "bell.badge")
                    feature("Workflow actions", detail: "Approve, retry, or cancel CircleCI runs.", symbol: "checkmark.circle")
                }.padding(.vertical, 16)
            }
            .frame(maxWidth: 560)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .task { await store.updates.check() }
        .background(Color(uiColor: .systemBackground))
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 12) {
                if store.configuration.baseURL == nil {
                    Text("This installation needs a service connection. Contact support for a configured build.")
                        .font(.callout).foregroundStyle(Color.secondaryText)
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
                    Text("Connect a provider after signing in.").font(.footnote).foregroundStyle(Color.secondaryText)
                }
                HStack(spacing: 24) {
                    if let privacy = store.configuration.privacyURL { Link("Privacy", destination: privacy) }
                    if let support = store.configuration.supportURL { Link("Support", destination: support) }
                }.font(.footnote)
            }
            .frame(maxWidth: 560)
            .padding(.horizontal, 24).padding(.vertical, 16)
            .frame(maxWidth: .infinity)
            .background(Color(uiColor: .systemBackground))
        }
    }

    private func feature(_ title: String, detail: String, symbol: String) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: symbol).font(.title2).foregroundStyle(.blue)
                .frame(width: 32).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(Color.secondaryText)
            }
        }.accessibilityElement(children: .combine)
    }
}
