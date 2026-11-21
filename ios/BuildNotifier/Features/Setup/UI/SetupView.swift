import RunsnextClient
import SwiftUI

struct SetupView: View {
    @Environment(AppStore.self) private var store
    @AppStorage("runsnext.setupStep") private var savedStep = 0
    @State private var connectionProvider: Provider?
    @State private var hasResolvedStep = false
    @State private var changingProjectID: String?

    private var watchedCount: Int { store.projects.filter(\.isWatched).count }
    private var step: Int { min(max(savedStep, 0), 2) }
    private var canContinue: Bool {
        step == 0 ? !store.connections.isEmpty : step == 1 ? watchedCount > 0 && changingProjectID == nil : true
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label(stepTitle, systemImage: stepSymbol).font(.headline)
                    Text(stepDescription).foregroundStyle(Color.secondaryText)
                } header: { Text("Step \(step + 1) of 3").foregroundStyle(Color.secondaryText) }
                if let error = store.settingsError {
                    Section { SettingsLoadError(message: error) }
                }
                switch step {
                case 0: connections
                case 1: projects
                default: notifications
                }
            }
            .navigationTitle("Set up runsnext")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if step > 0 {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Back", systemImage: "chevron.left") { savedStep -= 1 }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(step < 2 ? "Next" : "Done") {
                        if step < 2 {
                            savedStep += 1
                        } else {
                            savedStep = 0
                            store.completeSetup()
                        }
                    }
                    .disabled(!canContinue)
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
    }

    private var stepTitle: String {
        switch step {
        case 0: "Connect a provider"
        case 1: "Choose projects"
        default: "Notifications"
        }
    }

    private var stepSymbol: String {
        switch step {
        case 0: "link"
        case 1: "folder"
        default: "bell"
        }
    }

    private var stepDescription: String {
        switch step {
        case 0: "Connect CircleCI or Vercel to see your builds."
        case 1: "Select up to \(store.watchLimit) projects to monitor. You can change them in Settings."
        default: "Receive alerts for build results and approval requests. You can enable notifications later in Settings."
        }
    }

    private var connections: some View {
        Section {
            ForEach(Provider.allCases) { provider in
                Button { connectionProvider = provider } label: {
                    HStack {
                        Label(provider.title, systemImage: provider.symbol)
                        Spacer()
                        if store.connections.contains(where: { $0.provider == provider }) {
                            Label("Connected", systemImage: "checkmark").font(.subheadline).foregroundStyle(Color.secondaryText)
                        }
                    }
                }
            }
        } header: { Text("Providers").foregroundStyle(Color.secondaryText) }
    }

    private var projects: some View {
        Group {
            Section {
                LabeledContent("Selected projects") {
                    Text("\(watchedCount) of \(store.watchLimit)").foregroundStyle(Color.secondaryText)
                }
            } footer: {
                if watchedCount >= store.watchLimit {
                    Text("Turn off a project before selecting another.").foregroundStyle(Color.secondaryText)
                }
            }
            if store.projects.isEmpty && store.isLoadingSettings {
                Section {
                    ProgressView("Finding your projects…")
                }
            } else if store.projects.isEmpty {
                Section {
                    ContentUnavailableView("No projects found", systemImage: "folder", description: Text("Check that your provider token can access the projects you want to monitor."))
                    Button("Refresh projects") { Task { await store.refreshCatalogs() } }
                        .disabled(store.isLoadingSettings)
                }
            } else {
                ForEach(Provider.allCases) { provider in
                    let projects = store.projects.filter { $0.provider == provider }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                    if !projects.isEmpty {
                        Section {
                            ForEach(projects) { project in
                                ProjectWatchToggle(project: project, changingProjectID: $changingProjectID)
                            }
                        } header: { Text(provider.title).foregroundStyle(Color.secondaryText) }
                    }
                }
            }
        }
    }

    private var notifications: some View {
        Section {
            NotificationStatusContent()
        } footer: {
            Text("Builds refresh about once a minute. Delivery can be affected by Focus modes and iOS notification settings.")
                .foregroundStyle(Color.secondaryText)
        }
    }
}
