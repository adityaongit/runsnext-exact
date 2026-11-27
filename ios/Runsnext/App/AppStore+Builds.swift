import RunsnextClient
import SwiftUI
import WidgetKit

extension AppStore {
    func refresh() async { await loadSettings() }

    func loadActivity() async {
        guard isSignedIn, isSceneActive, !configuration.isDemo else { return }
        let epoch = accountEpoch
        do {
            let response = try await activityReload.load { [api] in
                try await api.get("/v1/activity")
            }
            guard isCurrentAccount(epoch), isSceneActive else { return }
            if activity != response.items {
                activity = response.items
                cache?.save(response.items, key: "activity")
            }
            nextActivityCursor = response.nextCursor
        } catch { if isCurrentAccount(epoch) { report(error) } }
    }

    func loadMoreActivity() async {
        guard isSignedIn, isSceneActive, let cursor = nextActivityCursor else { return }
        let epoch = accountEpoch
        do {
            let response = try await activityPageReload.load { [api] in
                try await api.get("/v1/activity?cursor=\(APIClient.component(cursor))")
            }
            guard isCurrentAccount(epoch), isSceneActive, nextActivityCursor == cursor else { return }
            let known = Set(activity.map(\.id))
            activity += response.items.filter { !known.contains($0.id) }
            nextActivityCursor = response.nextCursor
        } catch { if isCurrentAccount(epoch) { report(error) } }
    }

    /// The signed-in person's logins, so dashboard rows can leave out their own name.
    var viewerLogins: Set<String> { connections.viewerLogins }

    func buildSummary(_ id: String) -> BuildSummary? {
        repositories.lazy.flatMap(\.builds).first { $0.id == id }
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

    func setAutoApprove(buildID: String, armed: Bool) async throws {
        try requireLiveAccount()
        if armed {
            _ = try await api.armAutoApprove(buildID)
            armedBuildIDs.insert(buildID)
            notice = "Auto-approve armed for this workflow."
        } else {
            try await api.disarmAutoApprove(buildID)
            armedBuildIDs.remove(buildID)
            notice = "Auto-approve canceled."
        }
        await reloadDashboard()
    }

    func publishSnapshot() {
        guard !configuration.isDemo, let updatedAt else { return }
        let snapshot = WidgetSnapshot(repositories: .init(items: repositories, updatedAt: updatedAt),
                                      credentialFingerprint: nil)
        if SharedSnapshots.save(snapshot) { WidgetCenter.shared.reloadAllTimelines() }
    }

    func reloadDashboard() async {
        workspaceReload.invalidate()
        await refresh()
        if selectedTab == 1 { await loadActivity() }
    }
}
