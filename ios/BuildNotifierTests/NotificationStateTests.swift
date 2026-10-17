import XCTest
#if canImport(BuildNotifier)
@testable import BuildNotifier
#else
@testable import BuildNotifierClient
#endif

final class NotificationStateTests: XCTestCase {
    func testDeniedPermissionPointsToSettingsEvenWhenServerHasRegisteredDevice() {
        XCTAssertEqual(NotificationSetupAction.resolve(permission: .denied, registration: .registered), .openSettings)
        XCTAssertFalse(NotificationPermission.denied.permitsNotifications)
    }

    func testUnrequestedPermissionComesBeforeRegistrationRecovery() {
        XCTAssertEqual(NotificationSetupAction.resolve(permission: .notDetermined, registration: .failed("Offline")), .requestPermission)
        XCTAssertEqual(NotificationSetupAction.resolve(permission: .unknown, registration: .idle), .checkPermission)
    }

    func testAuthorizedRegistrationFailureOffersRetryAndPendingStateWaits() {
        XCTAssertEqual(NotificationSetupAction.resolve(permission: .authorized, registration: .failed("Offline")), .retryRegistration)
        XCTAssertEqual(NotificationSetupAction.resolve(permission: .authorized, registration: .registering), .waitingForRegistration)
        XCTAssertEqual(NotificationSetupAction.resolve(permission: .authorized, registration: .registered), .openSettings)
    }

    func testQuietAuthorizationRemainsDistinctFromFullPermission() {
        XCTAssertTrue(NotificationPermission.provisional.permitsNotifications)
        XCTAssertNotEqual(NotificationPermission.provisional.title, NotificationPermission.authorized.title)
        XCTAssertEqual(NotificationSetupAction.resolve(permission: .provisional, registration: .idle), .retryRegistration)
    }
}
