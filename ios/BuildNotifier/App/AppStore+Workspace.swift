import SwiftUI

extension AppStore {
    func loadSettings() async {
        guard !configuration.isDemo, isSignedIn else { return }
        settingsError = nil
        let epoch = accountEpoch
        do {
            let update = try await workspaceReload.load { [api] in
                let connections: ItemList<Connection> = try await api.get("/v1/connections")
                let preferences: NotificationPreferences = try await api.get("/v1/preferences")
                var projects: [ProjectSummary] = []
                var watchLimit = WatchlistPolicy.defaultLimit
                for connection in connections.items {
                    let response: ProjectListResponse = try await api.get("/v1/projects?connectionId=\(APIClient.component(connection.id))")
                    projects += response.items
                    watchLimit = response.watchLimit ?? WatchlistPolicy.defaultLimit
                }
                let accountID = await api.currentSession()?.accountID
                return WorkspaceUpdate(connections: connections.items, projects: projects, preferences: preferences,
                                       watchLimit: watchLimit, accountID: accountID)
            }
            guard isCurrentAccount(epoch) else { return }
            connections = update.connections
            projects = update.projects
            preferences = update.preferences
            watchLimit = update.watchLimit
            cache?.save(CachedWorkspace(projects: projects, connections: connections, watchLimit: watchLimit), key: "workspace")
            didLoadSettings = true
            if !didResolveSetup {
                setupAccountID = update.accountID
                isSettingUp = setupProgress.resolve(accountID: setupAccountID, hasConnections: !connections.isEmpty,
                                                     hasWatchedProjects: projects.contains(where: \.isWatched)) == .inProgress
                didResolveSetup = true
            }
        } catch {
            if isCurrentAccount(epoch), !(error is CancellationError) {
                settingsError = error.localizedDescription
                if (error as? APIError)?.requiresSignIn == true { report(error) }
            }
        }
    }

    func connect(provider: Provider, token: String) async throws {
        try requireLiveAccount()
        let _: Connection = try await api.mutate("/v1/connections", body: ["provider": provider.rawValue, "token": token.trimmingCharacters(in: .whitespacesAndNewlines)])
        await reloadSettings()
    }

    func replaceCredential(for connection: Connection, token: String) async throws {
        try requireLiveAccount()
        let _: Connection = try await api.mutate("/v1/connections/\(APIClient.component(connection.id))", method: "PUT",
                                                 body: ["token": token.trimmingCharacters(in: .whitespacesAndNewlines)])
        await reloadSettings()
    }

    func connectVercel() async throws {
        try requireLiveAccount()
        let response: OAuthResponse = try await api.mutate("/v1/connections/vercel/oauth")
        try await oauth.connect(url: response.url)
        await reloadSettings()
    }

    func disconnect(_ connection: Connection) async {
        do {
            try requireLiveAccount()
            let _: EmptyResponse = try await api.mutate("/v1/connections/\(APIClient.component(connection.id))", method: "DELETE")
            cache?.clear()
            SharedSnapshots.clear()
            await reloadSettings()
            await reloadDashboard()
        } catch { report(error) }
    }

    func setWatched(_ project: ProjectSummary, watched: Bool) async {
        let epoch = accountEpoch
        do {
            try requireLiveAccount()
            let _: EmptyResponse = try await api.mutate("/v1/projects/\(APIClient.component(project.id))/watch", method: "PUT", body: ["isWatched": watched])
            guard isCurrentAccount(epoch) else { return }
            workspaceReload.invalidate()
            if let index = projects.firstIndex(where: { $0.id == project.id }) { projects[index].isWatched = watched }
            cache?.save(CachedWorkspace(projects: projects, connections: connections, watchLimit: watchLimit), key: "workspace")
            await reloadDashboard()
        } catch { if isCurrentAccount(epoch) { report(error) } }
    }

    func savePreferences(_ value: NotificationPreferences) async {
        let epoch = accountEpoch
        do {
            try requireLiveAccount()
            let _: EmptyResponse = try await api.mutate("/v1/preferences", method: "PUT", body: ["success": value.success, "failure": value.failure, "approval": value.approval, "started": value.started])
            guard isCurrentAccount(epoch) else { return }
            workspaceReload.invalidate()
            preferences = value
        } catch { if isCurrentAccount(epoch) { report(error) } }
    }

    func reloadSettings() async {
        workspaceReload.invalidate()
        await loadSettings()
    }
}

struct WorkspaceUpdate {
    let connections: [Connection]
    let projects: [ProjectSummary]
    let preferences: NotificationPreferences
    let watchLimit: Int
    let accountID: String?
}

struct CachedWorkspace: Codable {
    let projects: [ProjectSummary]
    let connections: [Connection]
    let watchLimit: Int
}
