import RunsnextClient
import ActivityKit
import Foundation

@MainActor
final class LiveActivityManager {
    private struct Observation {
        let token: Task<Void, Never>
        let state: Task<Void, Never>
        func cancel() { token.cancel(); state.cancel() }
    }

    private struct Registration {
        let token: Data
        let task: Task<Bool, Never>
    }

    private let api: APIClient
    private let environment: String
    private var observations: [String: Observation] = [:]
    private var registrations: [String: Registration] = [:]
    private var generation = UUID()
    private var closing: Set<String> = []
    private var retiredActivityIDs: Set<String> = []

    init(api: APIClient, environment: String) {
        self.api = api
        self.environment = environment
    }

    func start(_ build: BuildSummary) throws {
        guard build.isActive else { return }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            throw APIError(code: "live_activity_disabled", message: "Enable Live Activities for runsnext in iPhone Settings.", status: 0)
        }
        guard !accountActivities.contains(where: { $0.attributes.buildId == build.id }) else { return }
        let activity = try Activity.request(attributes: BuildActivityAttributes(buildId: build.id),
                                            content: content(build), pushType: .token)
        observe(activity)
    }

    func resume() {
        for activity in accountActivities {
            if observations[activity.id] == nil {
                observe(activity)
            } else if let token = activity.pushToken {
                Task { await register(activity, token: token) }
            }
        }
    }

    func update(builds: [BuildSummary]) async {
        let expectedGeneration = generation
        for activity in accountActivities {
            guard expectedGeneration == generation, !Task.isCancelled else { return }
            guard let build = builds.first(where: { $0.id == activity.attributes.buildId }) else { continue }
            if build.normalizedStatus.isTerminal {
                await activity.end(content(build), dismissalPolicy: .after(Date().addingTimeInterval(300)))
                guard expectedGeneration == generation else { return }
                await unregister(activity.id)
            } else { await activity.update(content(build)) }
        }
    }

    func stopAll() async {
        let expectedGeneration = generation
        for activity in accountActivities {
            await activity.end(nil, dismissalPolicy: .immediate)
            guard expectedGeneration == generation else { return }
            await unregister(activity.id)
        }
        cancelObservers()
    }

    func terminateAccountResources() {
        let activities = Activity<BuildActivityAttributes>.activities
        retiredActivityIDs.formUnion(activities.map(\.id))
        cancelObservers()
        Task {
            for activity in activities { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }

    private var accountActivities: [Activity<BuildActivityAttributes>] {
        Activity<BuildActivityAttributes>.activities.filter {
            !retiredActivityIDs.contains($0.id) && ($0.activityState == .active || $0.activityState == .stale)
        }
    }

    private func cancelObservers() {
        generation = UUID()
        closing.removeAll()
        for observation in observations.values { observation.cancel() }
        observations.removeAll()
        for registration in registrations.values { registration.task.cancel() }
        registrations.removeAll()
    }

    private func observe(_ activity: Activity<BuildActivityAttributes>) {
        guard !retiredActivityIDs.contains(activity.id), observations[activity.id] == nil else { return }
        let expectedGeneration = generation
        let tokenTask = Task { [weak self] in
            if let token = activity.pushToken { await self?.register(activity, token: token) }
            for await token in activity.pushTokenUpdates {
                guard !Task.isCancelled else { return }
                await self?.register(activity, token: token)
            }
        }
        let stateTask = Task { [weak self] in
            for await state in activity.activityStateUpdates {
                guard !Task.isCancelled, let self, expectedGeneration == self.generation else { return }
                if state == .ended || state == .dismissed {
                    await self.unregister(activity.id)
                    return
                }
            }
        }
        observations[activity.id] = Observation(token: tokenTask, state: stateTask)
    }

    private func register(_ activity: Activity<BuildActivityAttributes>, token: Data) async {
        guard !Task.isCancelled, !retiredActivityIDs.contains(activity.id) else { return }
        if let existing = registrations[activity.id], existing.token == token {
            _ = await existing.task.value
            return
        }
        registrations.removeValue(forKey: activity.id)?.task.cancel()
        let expectedGeneration = generation
        let task = Task<Bool, Never> { [api, environment] in
            let hex = token.map { String(format: "%02x", $0) }.joined()
            // ActivityKit token rotation may arrive while connectivity is unavailable.
            for attempt in 0..<3 {
                guard !Task.isCancelled else { return false }
                do {
                    let _: EmptyResponse = try await api.mutate("/v1/live-activities/\(APIClient.component(activity.id))", method: "PUT", body: ["buildId": activity.attributes.buildId, "token": hex, "environment": environment])
                    return !Task.isCancelled
                } catch {
                    if error is CancellationError { return false }
                    if let error = error as? APIError, (400..<500).contains(error.status) { return false }
                    guard attempt < 2 else { return false }
                    do { try await Task.sleep(for: .seconds(2 * (attempt + 1))) }
                    catch { return false }
                }
            }
            return false
        }
        registrations[activity.id] = Registration(token: token, task: task)
        let succeeded = await task.value
        if expectedGeneration == generation, registrations[activity.id]?.token == token, !succeeded {
            registrations.removeValue(forKey: activity.id)
        }
    }

    private func unregister(_ id: String) async {
        let expectedGeneration = generation
        guard closing.insert(id).inserted else { return }
        defer { if expectedGeneration == generation { closing.remove(id) } }
        registrations.removeValue(forKey: id)?.task.cancel()
        let _: EmptyResponse? = try? await api.mutate("/v1/live-activities/\(APIClient.component(id))", method: "DELETE")
        guard expectedGeneration == generation else { return }
        observations.removeValue(forKey: id)?.cancel()
    }

    private func content(_ build: BuildSummary) -> ActivityContent<BuildActivityAttributes.ContentState> {
        ActivityContent(state: .init(status: build.status, branch: build.branch, projectName: build.projectName,
                                    updatedAt: build.updatedAt.timeIntervalSince1970),
                        staleDate: Date().addingTimeInterval(180))
    }
}
