import ActivityKit
import Foundation

@MainActor
final class LiveActivityManager {
    private let api: APIClient
    private let environment: String
    private var tokenTasks: [String: Task<Void, Never>] = [:]

    init(api: APIClient, environment: String) {
        self.api = api
        self.environment = environment
    }

    func start(_ build: BuildSummary) throws {
        guard build.isActive else { return }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            throw APIError(code: "live_activity_disabled", message: "Enable Live Activities for Build Notifier in iPhone Settings.", status: 0)
        }
        guard !Activity<BuildActivityAttributes>.activities.contains(where: { $0.attributes.buildId == build.id }) else { return }
        let activity = try Activity.request(attributes: BuildActivityAttributes(buildId: build.id),
                                            content: ActivityContent(state: state(build), staleDate: Date().addingTimeInterval(180)), pushType: .token)
        observe(activity)
    }

    func resume() {
        for activity in Activity<BuildActivityAttributes>.activities {
            observe(activity)
            if let token = activity.pushToken { Task { await register(activity, token: token) } }
        }
    }

    func update(builds: [BuildSummary]) async {
        for activity in Activity<BuildActivityAttributes>.activities {
            guard let build = builds.first(where: { $0.id == activity.attributes.buildId }) else { continue }
            let content = ActivityContent(state: state(build), staleDate: Date().addingTimeInterval(180))
            if build.normalizedStatus.isTerminal {
                await activity.end(content, dismissalPolicy: .after(Date().addingTimeInterval(300)))
                await unregister(activity.id)
            } else { await activity.update(content) }
        }
    }

    func stopAll() async {
        for activity in Activity<BuildActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
            await unregister(activity.id)
        }
    }

    private func observe(_ activity: Activity<BuildActivityAttributes>) {
        guard tokenTasks[activity.id] == nil else { return }
        tokenTasks[activity.id] = Task { [weak self] in
            guard let self else { return }
            if let token = activity.pushToken { await self.register(activity, token: token) }
            for await token in activity.pushTokenUpdates {
                guard !Task.isCancelled else { return }
                await self.register(activity, token: token)
            }
        }
        Task { [weak self] in
            for await state in activity.activityStateUpdates {
                if state == .ended || state == .dismissed {
                    await self?.unregister(activity.id)
                    return
                }
            }
        }
    }

    private func register(_ activity: Activity<BuildActivityAttributes>, token: Data) async {
        let hex = token.map { String(format: "%02x", $0) }.joined()
        // Bounded retries keep token rotation reliable after transient connectivity loss.
        for attempt in 0..<3 {
            do {
                let _: EmptyResponse = try await api.mutate("/v1/live-activities/\(APIClient.component(activity.id))", method: "PUT", body: ["buildId": activity.attributes.buildId, "token": hex, "environment": environment])
                return
            } catch {
                guard !Task.isCancelled else { return }
                if attempt < 2 { try? await Task.sleep(for: .seconds(2 * (attempt + 1))) }
            }
        }
    }

    private func unregister(_ id: String) async {
        tokenTasks.removeValue(forKey: id)?.cancel()
        let _: EmptyResponse? = try? await api.mutate("/v1/live-activities/\(APIClient.component(id))", method: "DELETE")
    }

    private func state(_ build: BuildSummary) -> BuildActivityAttributes.ContentState {
        .init(status: build.status, branch: build.branch, projectName: build.projectName, updatedAt: build.updatedAt.timeIntervalSince1970)
    }
}
