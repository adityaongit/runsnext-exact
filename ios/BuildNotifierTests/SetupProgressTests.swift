import XCTest
#if canImport(BuildNotifier)
@testable import BuildNotifier
#else
@testable import BuildNotifierClient
#endif

final class SetupProgressTests: XCTestCase {
    private func withStore(_ body: (SetupProgressStore) throws -> Void) rethrows {
        let name = "runsnext.setup-tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        try body(SetupProgressStore(defaults: defaults))
    }

    func testCompletedSetupStaysCompleteAfterAllProjectsAreUnwatchedOrDisconnected() {
        withStore { store in
            XCTAssertEqual(store.resolve(accountID: "account-a", hasConnections: true, hasWatchedProjects: true), .complete)
            XCTAssertEqual(store.resolve(accountID: "account-a", hasConnections: true, hasWatchedProjects: false), .complete)
            XCTAssertEqual(store.resolve(accountID: "account-a", hasConnections: false, hasWatchedProjects: false), .complete)
        }
    }

    func testInterruptedSetupRemainsInProgressUntilNotificationStepIsFinished() {
        withStore { store in
            XCTAssertEqual(store.resolve(accountID: "account-a", hasConnections: false, hasWatchedProjects: false), .inProgress)
            XCTAssertEqual(store.resolve(accountID: "account-a", hasConnections: true, hasWatchedProjects: true), .inProgress)
            store.complete(accountID: "account-a")
            XCTAssertEqual(store.resolve(accountID: "account-a", hasConnections: true, hasWatchedProjects: true), .complete)
        }
    }

    func testSetupCompletionDoesNotCarryAcrossAccounts() {
        withStore { store in
            store.complete(accountID: "account-a")
            XCTAssertEqual(store.resolve(accountID: "account-b", hasConnections: false, hasWatchedProjects: false), .inProgress)
            XCTAssertEqual(store.resolve(accountID: "account-a", hasConnections: false, hasWatchedProjects: false), .complete)
        }
    }

    func testLegacyInterruptedSetupMigratesOnlyOnce() {
        withStore { store in
            store.defaults.set(true, forKey: "runsnext.setupInProgress")
            XCTAssertEqual(store.resolve(accountID: "account-a", hasConnections: true, hasWatchedProjects: true), .inProgress)
            XCTAssertFalse(store.defaults.bool(forKey: "runsnext.setupInProgress"))
            XCTAssertEqual(store.resolve(accountID: "account-b", hasConnections: true, hasWatchedProjects: true), .complete)
        }
    }

    func testAccountPreferenceNamespaceUsesStableSubjectAndRejectsMalformedClaims() throws {
        let id = UUID().uuidString.lowercased()
        func token(_ subject: Any) throws -> SessionTokens {
            let data = try JSONSerialization.data(withJSONObject: ["sub": subject, "sid": UUID().uuidString])
            let payload = data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
            return .init(accessToken: "header.\(payload).signature", refreshToken: UUID().uuidString)
        }
        XCTAssertEqual(try token(id).accountIDForLocalPreferences, id)
        let first = try token(id)
        let rotated = try token(id)
        XCTAssertNotEqual(first.accessToken, rotated.accessToken)
        XCTAssertEqual(first.accountIDForLocalPreferences, rotated.accountIDForLocalPreferences)
        XCTAssertNil(try token(12).accountIDForLocalPreferences)
        XCTAssertNil(try token("").accountIDForLocalPreferences)
        XCTAssertNil(SessionTokens(accessToken: "malformed", refreshToken: "").accountIDForLocalPreferences)
    }
}
