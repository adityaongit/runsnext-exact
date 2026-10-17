import AuthenticationServices
import Observation
import SwiftUI
import WidgetKit
import UserNotifications

@MainActor
@Observable
final class AppStore {
    let configuration: AppConfiguration
    let api: APIClient
    let liveActivities: LiveActivityManager
    var isSignedIn = false
    var isStarting = true
    var isRefreshing = false
    var repositories: [RepositorySummary] = []
    var activity: [ActivityEvent] = []
    var connections: [Connection] = []
    var projects: [ProjectSummary] = []
    var preferences = NotificationPreferences()
    var updatedAt: Date?
    var isOffline = false
    var errorMessage: String?
    var notice: String?
    var selectedTab = 0
    var dashboardPath: [AppRoute] = []
    var activityPath: [AppRoute] = []
    var settingsPath: [AppRoute] = []
    var isSettingUp = false
    var isLoadingSettings = false
    var didLoadSettings = false
    var settingsError: String?
    var notificationPermission: NotificationPermission = .unknown
    var notificationRegistration: NotificationRegistrationState = .idle
    private var didResolveSetup = false
    private var setupAccountID: String?
    private let setupProgress = SetupProgressStore()
    private var isRegisteringDevice = false
    var pendingBuildID: String?
    var nextActivityCursor: String?
    private let cache = CacheStore()
    private let oauth = OAuthSession()
    private var didStart = false
    private var accountEpoch = UUID()

    init(configuration: AppConfiguration = .current, api: APIClient? = nil) {
        self.configuration = configuration
        let client = api ?? APIClient(baseURL: configuration.baseURL)
        self.api = client
        liveActivities = LiveActivityManager(api: client, environment: configuration.pushEnvironment)
    }

    func start() async {
        guard !didStart else { return }
        didStart = true
        defer { isStarting = false }
        #if DEBUG
        if configuration.isDemo {
            isSignedIn = true
            repositories = DemoData.repositories
            activity = DemoData.activity
            projects = DemoData.projects
            connections = DemoData.connections
            updatedAt = .now
            didLoadSettings = true
            notificationPermission = .authorized
            notificationRegistration = .registered
            let arguments = ProcessInfo.processInfo.arguments
            if let index = arguments.firstIndex(of: "--screenshot-screen"),
               arguments.indices.contains(index + 1) {
                // Keep the preview awake only for an explicitly requested screenshot session.
                UIApplication.shared.isIdleTimerDisabled = true
                switch arguments[index + 1] {
                case "activity": selectedTab = 1
                case "settings": selectedTab = 2
                case "onboarding": isSettingUp = true
                case "project-detail": dashboardPath = [.project("circleci:api")]
                case "build-detail": dashboardPath = [.build("circleci:demo-approval")]
                default: break
                }
            }
            return
        }
        #endif
        do {
            isSignedIn = try await api.restore()
            if isSignedIn {
                if let saved = cache.read(CachedDashboard.self, key: "dashboard") {
                    repositories = saved.repositories.items
                    updatedAt = saved.repositories.updatedAt
                    activity = saved.activity
                    isOffline = true
                }
                if let workspace = cache.read(CachedWorkspace.self, key: "workspace") {
                    projects = workspace.projects
                    connections = workspace.connections
                }
                await refresh()
                await loadSettings()
                await refreshNotificationStatus()
                await registerDeviceIfAvailable()
                await registerWidget()
                liveActivities.resume()
                openPendingBuild()
            } else {
                cache.clear()
                SharedSnapshots.clear()
            }
        } catch { report(error) }
    }

    func signIn(_ result: Result<ASAuthorization, Error>, nonce: AppleSignInNonce?) async {
        do {
            let authorization = try result.get()
            guard let nonce,
                  let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let identityData = credential.identityToken,
                  let identity = String(data: identityData, encoding: .utf8),
                  let codeData = credential.authorizationCode,
                  let code = String(data: codeData, encoding: .utf8) else {
                throw APIError(code: "apple_sign_in", message: "Apple did not return a valid sign-in response. Please try again.", status: 0)
            }
            try await api.signIn(identityToken: identity, nonce: nonce.raw, authorizationCode: code)
            cache.clear()
            SharedSnapshots.clear()
            isStarting = true
            defer { isStarting = false }
            isSignedIn = true
            await refresh()
            await loadSettings()
            await refreshNotificationStatus()
            await registerDeviceIfAvailable()
            await registerWidget()
            liveActivities.resume()
            openPendingBuild()
        } catch let error as ASAuthorizationError where error.code == .canceled {
            return
        } catch { report(error) }
    }

    func refresh() async {
        guard isSignedIn, !isRefreshing, !configuration.isDemo else { return }
        isRefreshing = true
        let epoch = accountEpoch
        defer { isRefreshing = false }
        do {
            let response: RepositoriesResponse = try await api.get("/v1/repositories")
            guard isSignedIn, epoch == accountEpoch else { return }
            repositories = response.items
            updatedAt = response.updatedAt
            isOffline = false
            await liveActivities.update(builds: repositories.flatMap(\.builds))
            guard isSignedIn, epoch == accountEpoch else { return }
            publishSnapshot()
            cache.save(CachedDashboard(repositories: response, activity: activity), key: "dashboard")
        } catch {
            guard isSignedIn, epoch == accountEpoch else { return }
            isOffline = true
            report(error)
        }
        do {
            let response: ActivityResponse = try await api.get("/v1/activity")
            guard isSignedIn, epoch == accountEpoch else { return }
            activity = response.items
            nextActivityCursor = response.nextCursor
            if let updatedAt {
                cache.save(CachedDashboard(repositories: .init(items: repositories, updatedAt: updatedAt), activity: activity), key: "dashboard")
            }
        } catch { if epoch == accountEpoch { report(error) } }
    }

    func loadMoreActivity() async {
        guard let cursor = nextActivityCursor else { return }
        let epoch = accountEpoch
        do {
            let response: ActivityResponse = try await api.get("/v1/activity?cursor=\(APIClient.component(cursor))")
            guard isSignedIn, epoch == accountEpoch else { return }
            let known = Set(activity.map(\.id))
            activity += response.items.filter { !known.contains($0.id) }
            nextActivityCursor = response.nextCursor
        } catch { if epoch == accountEpoch { report(error) } }
    }

    func loadSettings() async {
        guard !configuration.isDemo, isSignedIn, !isLoadingSettings else { return }
        isLoadingSettings = true
        settingsError = nil
        defer { isLoadingSettings = false }
        let epoch = accountEpoch
        do {
            let response: ItemList<Connection> = try await api.get("/v1/connections")
            guard isSignedIn, epoch == accountEpoch else { return }
            connections = response.items
            let savedPreferences: NotificationPreferences = try await api.get("/v1/preferences")
            guard isSignedIn, epoch == accountEpoch else { return }
            preferences = savedPreferences
            var discovered: [ProjectSummary] = []
            for connection in connections {
                let response: ItemList<ProjectSummary> = try await api.get("/v1/projects?connectionId=\(APIClient.component(connection.id))")
                discovered += response.items
            }
            guard isSignedIn, epoch == accountEpoch else { return }
            projects = discovered
            cache.save(CachedWorkspace(projects: projects, connections: connections), key: "workspace")
            didLoadSettings = true
            if !didResolveSetup {
                setupAccountID = await api.currentAccountID()
                guard isSignedIn, epoch == accountEpoch else { return }
                let progress = setupProgress.resolve(
                    accountID: setupAccountID,
                    hasConnections: !connections.isEmpty,
                    hasWatchedProjects: projects.contains(where: \.isWatched)
                )
                isSettingUp = progress == .inProgress
                didResolveSetup = true
            }
        } catch {
            if epoch == accountEpoch {
                settingsError = error.localizedDescription
                if (error as? APIError)?.requiresSignIn == true { report(error) }
            }
        }
    }

    func connect(provider: Provider, token: String) async throws {
        try requireLiveAccount()
        let _: Connection = try await api.mutate("/v1/connections", body: ["provider": provider.rawValue, "token": token.trimmingCharacters(in: .whitespacesAndNewlines)])
        await loadSettings()
    }

    func replaceCredential(for connection: Connection, token: String) async throws {
        try requireLiveAccount()
        let replacement: Connection = try await api.mutate(
            "/v1/connections/\(APIClient.component(connection.id))",
            method: "PUT",
            body: ["token": token.trimmingCharacters(in: .whitespacesAndNewlines)]
        )
        if let index = connections.firstIndex(where: { $0.id == replacement.id }) { connections[index] = replacement }
        await loadSettings()
    }

    func connectVercel() async throws {
        try requireLiveAccount()
        let response: OAuthResponse = try await api.mutate("/v1/connections/vercel/oauth")
        try await oauth.connect(url: response.url)
        await loadSettings()
    }

    func disconnect(_ connection: Connection) async {
        do {
            try requireLiveAccount()
            let _: EmptyResponse = try await api.mutate("/v1/connections/\(APIClient.component(connection.id))", method: "DELETE")
            cache.clear()
            SharedSnapshots.clear()
            await loadSettings()
            await refresh()
        } catch { report(error) }
    }

    func setWatched(_ project: ProjectSummary, watched: Bool) async {
        do {
            try requireLiveAccount()
            let _: EmptyResponse = try await api.mutate("/v1/projects/\(APIClient.component(project.id))/watch", method: "PUT", body: ["isWatched": watched])
            if let index = projects.firstIndex(where: { $0.id == project.id }) { projects[index].isWatched = watched }
            cache.save(CachedWorkspace(projects: projects, connections: connections), key: "workspace")
            await refresh()
        } catch { report(error) }
    }

    func savePreferences(_ value: NotificationPreferences) async {
        do {
            try requireLiveAccount()
            let _: EmptyResponse = try await api.mutate("/v1/preferences", method: "PUT", body: ["success": value.success, "failure": value.failure, "approval": value.approval, "started": value.started])
            preferences = value
        } catch { report(error) }
    }

    func detail(_ id: String) async throws -> (BuildDetail, Bool) {
        #if DEBUG
        if configuration.isDemo, let detail = DemoData.detail(id) { return (detail, false) }
        #endif
        let epoch = accountEpoch
        let key = CacheStore.detailKey(id)
        do {
            let detail: BuildDetail = try await api.get("/v1/builds/\(APIClient.component(id))")
            guard isSignedIn, epoch == accountEpoch else { throw CancellationError() }
            cache.save(detail, key: key)
            return (detail, false)
        } catch {
            guard isSignedIn, epoch == accountEpoch else { throw CancellationError() }
            if (error as? APIError)?.requiresSignIn == true { report(error); throw error }
            // Permission loss and removed projects must not resurrect cached protected details.
            if let apiError = error as? APIError, apiError.status == 403 || apiError.status == 404 { throw error }
            if let cached = cache.read(BuildDetail.self, key: key) { return (cached, true) }
            throw error
        }
    }

    func perform(_ action: String, buildID: String, approvalRequestID: String?, key: String) async throws -> ActionResponse {
        try requireLiveAccount()
        var body: [String: Any] = ["action": action]
        if let approvalRequestID { body["approvalRequestId"] = approvalRequestID }
        let response: ActionResponse = try await api.mutate("/v1/builds/\(APIClient.component(buildID))/actions", body: body, idempotencyKey: key)
        try checkActionResponse(response)
        notice = "Request received. Build status will update after the provider confirms it."
        await refresh()
        return response
    }

    func deploy(project: ProjectSummary, branch: String, environment: String, key: String) async throws -> ActionResponse {
        try requireLiveAccount()
        var body: [String: Any] = ["branch": branch.trimmingCharacters(in: .whitespacesAndNewlines)]
        if !environment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { body["environment"] = environment.trimmingCharacters(in: .whitespacesAndNewlines) }
        let response: ActionResponse = try await api.mutate("/v1/projects/\(APIClient.component(project.id))/deploy", body: body, idempotencyKey: key)
        try checkActionResponse(response)
        notice = "Deployment requested. Open the new build when it appears to follow it with a Live Activity."
        await refresh()
        return response
    }

    func completeSetup() {
        isSettingUp = false
        if !configuration.isDemo { setupProgress.complete(accountID: setupAccountID) }
    }

    func refreshNotificationStatus() async {
        guard !configuration.isDemo else { return }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined: notificationPermission = .notDetermined
        case .denied: notificationPermission = .denied
        case .authorized: notificationPermission = .authorized
        case .provisional: notificationPermission = .provisional
        case .ephemeral: notificationPermission = .ephemeral
        @unknown default: notificationPermission = .unknown
        }
    }

    func requestNotifications() async {
        guard !configuration.isDemo else { return }
        do {
            let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])
            await refreshNotificationStatus()
            if granted { await retryNotificationRegistration() }
        } catch { notificationRegistration = .failed(error.localizedDescription) }
    }

    func retryNotificationRegistration() async {
        guard !configuration.isDemo else { return }
        notificationRegistration = .registering
        UIApplication.shared.registerForRemoteNotifications()
        if UserDefaults.standard.string(forKey: "apnsToken") != nil {
            await registerDeviceIfAvailable()
        }
    }

    func notificationRegistrationFailed(_ error: Error) {
        notificationRegistration = .failed(error.localizedDescription)
    }

    func registerDeviceIfAvailable() async {
        guard isSignedIn, !configuration.isDemo, !isRegisteringDevice else { return }
        guard let token = UserDefaults.standard.string(forKey: "apnsToken") else { return }
        let epoch = accountEpoch
        isRegisteringDevice = true
        if notificationRegistration != .registered { notificationRegistration = .registering }
        defer { isRegisteringDevice = false }
        do {
            let _: EmptyResponse = try await api.mutate("/v1/devices", method: "PUT", body: ["deviceId": Self.deviceID, "token": token, "environment": configuration.pushEnvironment])
            guard isSignedIn, epoch == accountEpoch else { return }
            notificationRegistration = .registered
        } catch {
            guard isSignedIn, epoch == accountEpoch else { return }
            notificationRegistration = .failed(error.localizedDescription)
            if (error as? APIError)?.requiresSignIn == true { report(error) }
        }
    }

    func signOut() async {
        do {
            if !configuration.isDemo {
                let _: EmptyResponse = try await api.mutate("/v1/devices/\(Self.deviceID)", method: "DELETE")
                await liveActivities.stopAll()
                try await api.logout()
            }
            clearLocalAccount()
        } catch { report(error) }
    }

    func deleteAccount() async {
        do {
            try requireLiveAccount()
            let _: EmptyResponse = try await api.mutate("/v1/account", method: "DELETE")
            await liveActivities.stopAll()
            try await api.clearSession()
            clearLocalAccount()
        } catch { report(error) }
    }

    func route(buildID: String) {
        pendingBuildID = buildID
        openPendingBuild()
    }

    func report(_ error: Error) {
        if error is CancellationError { return }
        errorMessage = error.localizedDescription
        if (error as? APIError)?.requiresSignIn == true {
            clearLocalAccount()
        }
    }

    func registerWidget() async {
        guard isSignedIn, !configuration.isDemo, let origin = configuration.baseURL else { return }
        struct TokenResponse: Decodable { let token: String }
        let epoch = accountEpoch
        do {
            let response: TokenResponse = try await api.mutate("/v1/widgets/token", body: ["deviceId": Self.deviceID])
            guard isSignedIn, epoch == accountEpoch else { return }
            try WidgetCredentialStore.save(.init(token: response.token, apiOrigin: origin))
            publishSnapshot()
            WidgetCenter.shared.reloadAllTimelines()
        } catch { if epoch == accountEpoch { report(error) } }
    }

    private func clearLocalAccount() {
        accountEpoch = UUID()
        isSignedIn = false
        repositories = []
        activity = []
        projects = []
        connections = []
        preferences = .init()
        dashboardPath = []
        activityPath = []
        settingsPath = []
        isSettingUp = false
        didResolveSetup = false
        setupAccountID = nil
        didLoadSettings = false
        settingsError = nil
        notificationRegistration = .idle
        updatedAt = nil
        cache.clear()
        WidgetCredentialStore.clear()
        SharedSnapshots.clear()
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func checkActionResponse(_ response: ActionResponse) throws {
        if response.status == "uncertain" {
            throw APIError(code: "action_uncertain", message: "The provider has not confirmed this request. Refresh build status before retrying. Retry uses the original request ID.", status: 202)
        }
        if response.status == "failed" {
            throw APIError(code: "action_failed", message: "The provider rejected this request. Check the project permissions, branch, and environment before trying a new request.", status: 422)
        }
    }

    private func requireLiveAccount() throws {
        if configuration.isDemo {
            throw APIError(code: "demo", message: "This is a preview. Sign in to a configured server to connect accounts or change builds.", status: 0)
        }
    }

    private func openPendingBuild() {
        guard isSignedIn, let id = pendingBuildID else { return }
        selectedTab = 0
        dashboardPath = [.build(id)]
        pendingBuildID = nil
    }

    private func publishSnapshot() {
        let builds = repositories.flatMap { repository in
            repository.builds.map { WidgetBuild(id: $0.id, repositoryID: repository.id, projectName: $0.projectName, branch: $0.branch, status: $0.status) }
        }
        SharedSnapshots.save(WidgetSnapshot(updatedAt: updatedAt ?? .now, builds: builds, credentialFingerprint: WidgetCredentialStore.read()?.fingerprint))
        WidgetCenter.shared.reloadAllTimelines()
    }

    private static var deviceID: String {
        if let existing = UserDefaults.standard.string(forKey: "deviceID") { return existing }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: "deviceID")
        return id
    }
}

private struct CachedWorkspace: Codable {
    let projects: [ProjectSummary]
    let connections: [Connection]
}
