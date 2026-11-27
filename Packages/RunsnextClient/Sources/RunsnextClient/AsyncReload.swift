import Foundation
import Observation

@MainActor
@Observable
public final class AsyncReload<Value> {
    private struct Pending {
        let id: UUID
        let task: Task<Value, Error>
    }

    @ObservationIgnored private var pending: Pending?
    @ObservationIgnored private var generation = UUID()
    public private(set) var isLoading = false

    public init() {}

    public func load(_ operation: @escaping @MainActor () async throws -> Value) async throws -> Value {
        let current: Pending
        if let pending {
            current = pending
        } else {
            current = Pending(id: UUID(), task: Task { try await operation() })
            pending = current
            isLoading = true
        }
        let expectedGeneration = generation
        defer {
            if pending?.id == current.id {
                pending = nil
                isLoading = false
            }
        }
        do {
            let value = try await current.task.value
            guard generation == expectedGeneration else { throw CancellationError() }
            return value
        } catch {
            guard generation == expectedGeneration else { throw CancellationError() }
            throw error
        }
    }

    public func invalidate() {
        generation = UUID()
        pending?.task.cancel()
        pending = nil
        isLoading = false
    }
}
