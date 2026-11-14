import XCTest
#if canImport(BuildNotifier)
@testable import BuildNotifier
#else
@testable import BuildNotifierClient
#endif

final class AccountCacheTests: XCTestCase {
    private struct CachedValue: Codable, Equatable { let value: String }

    func testAccountsCannotReadOrClearEachOthersCachedValues() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let first = CacheStore(accountID: "first", rootDirectory: root)
        let second = CacheStore(accountID: "second", rootDirectory: root)
        first.save(CachedValue(value: "first account"), key: "dashboard")
        XCTAssertNil(second.read(CachedValue.self, key: "dashboard"))
        second.save(CachedValue(value: "second account"), key: "dashboard")
        first.clear()
        XCTAssertNil(first.read(CachedValue.self, key: "dashboard"))
        XCTAssertEqual(second.read(CachedValue.self, key: "dashboard"), CachedValue(value: "second account"))
    }

    func testLegacyMigrationRemovesUnownedFilesAndPreservesAccountDirectories() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let existingAccount = CacheStore(accountID: "other-account", rootDirectory: root)
        existingAccount.save(CachedValue(value: "keep this account"), key: "dashboard")
        let legacy = root.appendingPathComponent("dashboard")
        try APIJSON.encoder().encode(CachedValue(value: "unknown account")).write(to: legacy)
        CacheStore.migrateLegacyCache(rootDirectory: root)
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacy.path))
        XCTAssertEqual(existingAccount.read(CachedValue.self, key: "dashboard"), CachedValue(value: "keep this account"))
        XCTAssertNil(CacheStore(accountID: "signed-in", rootDirectory: root).read(CachedValue.self, key: "dashboard"))
    }
}

@MainActor
final class InstallationStateTests: XCTestCase {
    func testInstallationIdentityAndTokenPersistButPendingLinkIsConsumedOnce() throws {
        let suite = "runsnext-installation-test-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let original = InstallationState(defaults: defaults)
        let deviceID = original.deviceID
        original.pushToken = "device-token"
        original.pendingBuildID = "circleci:run-1"
        let relaunched = InstallationState(defaults: defaults)
        XCTAssertEqual(relaunched.deviceID, deviceID)
        XCTAssertEqual(relaunched.pushToken, "device-token")
        XCTAssertEqual(relaunched.consumePendingBuild(), "circleci:run-1")
        XCTAssertNil(original.consumePendingBuild())
    }
}

@MainActor
final class PlatformEventTests: XCTestCase {
    func testEventsBeforeAttachmentAreDeliveredWithTheirPersistedInstallationState() throws {
        let suite = "runsnext-events-test-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let installation = InstallationState(defaults: defaults)
        let events = AppPlatformEvents(installation: installation)
        events.receivedPushToken(Data([0x01, 0xaf]))
        events.openedBuild("circleci:queued-route")
        var received: [String] = []
        events.onEvent = { event in
            switch event {
            case .pushTokenChanged: received.append("token:\(installation.pushToken ?? "missing")")
            case .buildOpened(let id): received.append("build:\(id)")
            default: XCTFail("Unexpected event")
            }
        }
        events.openedBuild("circleci:live-route")
        XCTAssertEqual(received, ["token:01af", "build:circleci:queued-route", "build:circleci:live-route"])
        XCTAssertEqual(installation.consumePendingBuild(), "circleci:live-route")
        XCTAssertNil(installation.consumePendingBuild())
    }

    func testRegistrationFailureIsNotLostBeforeTheApplicationAttaches() {
        let events = AppPlatformEvents()
        events.registrationFailed(URLError(.notConnectedToInternet))
        var failure: URLError.Code?
        events.onEvent = { event in
            if case .pushRegistrationFailed(let error) = event { failure = (error as? URLError)?.code }
        }
        XCTAssertEqual(failure, .notConnectedToInternet)
    }
}
