import SwiftUI
import WidgetKit

extension AppStore {
    func refresh() async {
        guard isSignedIn, !configuration.isDemo else { return }
        let epoch = accountEpoch
        do {
            let update = try await dashboardReload.load { [api] in
                let repositories: Result<RepositoriesResponse, Error>
                do { repositories = .success(try await api.get("/v1/repositories")) }
                catch { repositories = .failure(error) }
                let activity: Result<ActivityResponse, Error>
                do { activity = .success(try await api.get("/v1/activity")) }
                catch { activity = .failure(error) }
                return DashboardUpdate(repositories: repositories, activity: activity)
            }
            guard isCurrentAccount(epoch) else { return }
            switch update.repositories {
            case .success(let response):
                repositories = response.items
                updatedAt = response.updatedAt
                isOffline = false
                publishSnapshot()
            case .failure(let error):
                isOffline = true
                report(error)
            }
            guard isCurrentAccount(epoch) else { return }
            switch update.activity {
            case .success(let response):
                activity = response.items
                nextActivityCursor = response.nextCursor
            case .failure(let error): report(error)
            }
            guard isCurrentAccount(epoch) else { return }
            saveDashboard()
            await liveActivities.update(builds: repositories.flatMap(\.builds))
        } catch { if isCurrentAccount(epoch) { report(error) } }
    }

    func loadMoreActivity() async {
        guard isSignedIn, let cursor = nextActivityCursor else { return }
        let epoch = accountEpoch
        do {
            let response = try await activityReload.load { [api] in
                let response: ActivityResponse = try await api.get("/v1/activity?cursor=\(APIClient.component(cursor))")
                return response
            }
            guard isCurrentAccount(epoch), nextActivityCursor == cursor else { return }
            let known = Set(activity.map(\.id))
            activity += response.items.filter { !known.contains($0.id) }
            nextActivityCursor = response.nextCursor
        } catch { if isCurrentAccount(epoch) { report(error) } }
    }

    func detail(_ id: String) async throws -> (BuildDetail, Bool) {
        #if DEBUG
        if configuration.isDemo {
            guard let detail = DemoData.detail(id, scenario: demoDataScenario) else {
                throw APIError(code: "demo_build_unavailable", message: "This run isn’t in the selected demo dataset.", status: 404)
            }
            return (detail, false)
        }
        #endif
        let epoch = accountEpoch
        let key = CacheStore.detailKey(id)
        do {
            let detail: BuildDetail = try await api.get("/v1/builds/\(APIClient.component(id))")
            guard isCurrentAccount(epoch) else { throw CancellationError() }
            cache?.save(detail, key: key)
            return (detail, false)
        } catch {
            guard isCurrentAccount(epoch) else { throw CancellationError() }
            if (error as? APIError)?.requiresSignIn == true { report(error); throw error }
            // Permission loss and removed projects must not resurrect cached protected details.
            if let apiError = error as? APIError, apiError.status == 403 || apiError.status == 404 { throw error }
            if let cached = cache?.read(BuildDetail.self, key: key) { return (cached, true) }
            throw error
        }
    }

    func perform(_ request: WorkflowActionRequest) async throws -> ActionResponse {
        try requireLiveAccount()
        let response: ActionResponse = try await api.mutate("/v1/builds/\(APIClient.component(request.buildID))/actions", body: request.body, idempotencyKey: request.id)
        try response.requireSuccess()
        notice = "Request received. Build status will update after the provider confirms it."
        await reloadDashboard()
        return response
    }

    func deploy(_ request: PipelineRequest) async throws -> ActionResponse {
        try requireLiveAccount()
        let response: ActionResponse = try await api.mutate("/v1/projects/\(APIClient.component(request.projectID))/deploy", body: request.body, idempotencyKey: request.id)
        try response.requireSuccess()
        notice = "Deployment requested. Open the new build when it appears to follow it with a Live Activity."
        await reloadDashboard()
        return response
    }

    func publishSnapshot() {
        SharedSnapshots.save(WidgetSnapshot(repositories: .init(items: repositories, updatedAt: updatedAt ?? .now),
                                           credentialFingerprint: WidgetCredentialStore.read()?.fingerprint))
        WidgetCenter.shared.reloadAllTimelines()
    }

    func saveDashboard() {
        guard let updatedAt else { return }
        cache?.save(CachedDashboard(repositories: .init(items: repositories, updatedAt: updatedAt), activity: activity), key: "dashboard")
    }

    func reloadDashboard() async {
        dashboardReload.invalidate()
        activityReload.invalidate()
        await refresh()
    }
}


struct DashboardUpdate {
    let repositories: Result<RepositoriesResponse, Error>
    let activity: Result<ActivityResponse, Error>
}

