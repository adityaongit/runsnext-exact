import SwiftUI

struct SetupView: View {
    @Environment(AppStore.self) private var store
    @AppStorage("runsnext.setupStep") private var savedStep = 0
    @State private var connectionProvider: Provider?
    @State private var hasResolvedStep = false

    private var watchedCount: Int { store.projects.filter(\.isWatched).count }
    private var step: Int { min(max(savedStep, 0), 2) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    progress
                    heading
                    if let error = store.settingsError { SettingsLoadError(message: error) }
                    switch step {
                    case 0: connections
                    case 1: projects
                    default: notifications
                    }
                    if step < 2 {
                        Button {
                            savedStep = step + 1
                        } label: {
                            HStack {
                                Text("Continue")
                                Spacer()
                                Image(systemName: "arrow.right")
                            }.font(.headline).padding(.vertical, 10).padding(.horizontal, 4)
                        }
                        .buttonStyle(.borderedProminent).tint(RunTheme.accent)
                        .disabled(step == 0 ? store.connections.isEmpty : watchedCount == 0)
                    }
                }
                .padding(24)
            }
            .background(RunTheme.canvas)
            .navigationTitle("Set up runsnext")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if step > 0 {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Back", systemImage: "chevron.left") { savedStep -= 1 }
                    }
                }
            }
            .sheet(item: $connectionProvider) { ConnectionView(provider: $0) }
            .task {
                guard !hasResolvedStep else { return }
                hasResolvedStep = true
                if store.connections.isEmpty { savedStep = 0 }
                else if watchedCount == 0 { savedStep = 1 }
                else { savedStep = 2 }
                await store.refreshNotificationStatus()
            }
        }
        .tint(RunTheme.accent)
    }

    private var progress: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("STEP \(step + 1) OF 3").font(.caption.weight(.bold)).tracking(1.5).foregroundStyle(RunTheme.accent)
                Spacer()
                Label("Signed in", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                ForEach(0..<3) { index in
                    Capsule().fill(index <= step ? RunTheme.accent : RunTheme.accent.opacity(0.15)).frame(height: 4)
                }
            }.accessibilityHidden(true)
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: step == 0 ? "point.3.connected.trianglepath.dotted" : step == 1 ? "square.stack.3d.up" : "bell.badge")
                .font(.system(size: 38, weight: .medium)).foregroundStyle(RunTheme.accent)
                .frame(width: 76, height: 76)
                .background(RunTheme.accent.opacity(0.12), in: .rect(cornerRadius: 24))
                .accessibilityHidden(true)
            Text(step == 0 ? "Where do you build?" : step == 1 ? "Keep your projects close." : "Know when it matters.")
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
            Text(step == 0 ? "Connect a provider to bring your real builds into runsnext." : step == 1 ? "Choose up to ten projects. You can change your watchlist whenever you like." : "Get a heads-up when builds fail, succeed, or need your approval.")
                .font(.body).foregroundStyle(.secondary)
        }
    }

    private var connections: some View {
        VStack(spacing: 12) {
            ForEach(Provider.allCases) { provider in
                Button { connectionProvider = provider } label: {
                    HStack(spacing: 14) {
                        Image(systemName: provider.symbol).font(.title2).frame(width: 32)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(provider.title).font(.headline)
                            Text(store.connections.contains { $0.provider == provider } ? "Connected" : "Connect with an API token")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: store.connections.contains { $0.provider == provider } ? "checkmark.circle.fill" : "plus.circle")
                    }
                    .foregroundStyle(.primary)
                    .padding(20)
                    .background(RunTheme.surface, in: .rect(cornerRadius: 22))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var projects: some View {
        VStack(alignment: .leading, spacing: 16) {
            NavigationLink { ManageProjectsView() } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(watchedCount == 0 ? "Choose your projects" : "\(watchedCount) projects selected").font(.headline)
                        Text(watchedCount == 0 ? "Find projects from your connected providers" : "Review or change your watchlist")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.subheadline.weight(.semibold))
                }
                .padding(20).foregroundStyle(.primary)
                .background(RunTheme.surface, in: .rect(cornerRadius: 22))
            }
            if watchedCount > 0 {
                ForEach(store.projects.filter(\.isWatched)) { project in
                    Label(project.name, systemImage: project.provider.symbol).font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var notifications: some View {
        VStack(alignment: .leading, spacing: 20) {
            NotificationStatusContent()
                .padding(20).frame(maxWidth: .infinity, alignment: .leading)
                .background(RunTheme.surface, in: .rect(cornerRadius: 22))
            Text("We check for changes about once a minute. You can fine-tune alerts in Settings.")
                .font(.footnote).foregroundStyle(.secondary)
            Button {
                savedStep = 0
                store.completeSetup()
            } label: {
                HStack {
                    Text(store.notificationPermission.permitsNotifications ? "Open my projects" : "Not now — open my projects")
                    Spacer()
                    Image(systemName: "arrow.right")
                }.font(.headline).padding(.vertical, 10).padding(.horizontal, 4)
            }
            .buttonStyle(.borderedProminent).tint(RunTheme.accent)
        }
    }
}
