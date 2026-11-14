import XCTest
#if canImport(BuildNotifier)
@testable import BuildNotifier
#else
@testable import BuildNotifierClient
#endif

@MainActor
final class AsyncReloadTests: XCTestCase {
    func testConcurrentReadersAwaitTheSameLoad() async throws {
        let reload = AsyncReload<Int>()
        let started = AsyncGate()
        let release = AsyncGate()
        var requests = 0
        let first = Task {
            try await reload.load {
                requests += 1
                await started.open()
                await release.wait()
                return 42
            }
        }
        await started.wait()
        let releasing = Task { @MainActor in await release.open() }
        let secondValue = try await reload.load {
            requests += 1
            return 99
        }
        await releasing.value
        let firstValue = try await first.value
        XCTAssertEqual(firstValue, 42)
        XCTAssertEqual(secondValue, 42)
        XCTAssertEqual(requests, 1)
    }

    func testInvalidationStartsFreshLoadAndRejectsAnOlderResult() async throws {
        let reload = AsyncReload<String>()
        let started = AsyncGate()
        let release = AsyncGate()
        let old = Task {
            try await reload.load {
                await started.open()
                await release.wait()
                return "before mutation"
            }
        }
        await started.wait()
        reload.invalidate()
        let current = try await reload.load { "after mutation" }
        await release.open()
        XCTAssertEqual(current, "after mutation")
        do {
            _ = try await old.value
            XCTFail("An invalidated request must not publish stale account or resource data")
        } catch { XCTAssertTrue(error is CancellationError) }
    }

    func testInvalidatedFailureCannotReplaceTheSuccessfulReloadState() async throws {
        let reload = AsyncReload<String>()
        let started = AsyncGate()
        let release = AsyncGate()
        let old = Task {
            try await reload.load {
                await started.open()
                await release.wait()
                throw URLError(.timedOut)
            }
        }
        await started.wait()
        reload.invalidate()
        let current = try await reload.load { "fresh workspace" }
        await release.open()
        XCTAssertEqual(current, "fresh workspace")
        do {
            _ = try await old.value
            XCTFail("Expected obsolete work to be canceled")
        } catch { XCTAssertTrue(error is CancellationError, "An obsolete network error must not replace the new workspace state") }
    }

    func testFailureCanBeRetriedByTheNextCaller() async throws {
        let reload = AsyncReload<Int>()
        do {
            _ = try await reload.load { throw URLError(.notConnectedToInternet) }
            XCTFail("Expected the network failure")
        } catch { XCTAssertEqual((error as? URLError)?.code, .notConnectedToInternet) }
        let value = try await reload.load { 7 }
        XCTAssertEqual(value, 7)
    }
}

private actor AsyncGate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        let pending = waiters
        waiters.removeAll()
        for waiter in pending { waiter.resume() }
    }
}
