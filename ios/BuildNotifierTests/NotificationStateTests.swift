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

    func testAllowedPermissionDoesNotReportReadyWhenRegistrationFails() {
        let status = NotificationDeliveryStatus.resolve(permission: .authorized, registration: .failed("Offline"))
        XCTAssertEqual(status, .registrationFailed)
        XCTAssertFalse(status.isReady)
        XCTAssertNotEqual(status.title, NotificationPermission.authorized.title)
        XCTAssertFalse(NotificationDeliveryStatus.resolve(permission: .authorized, registration: .idle).isReady)
        XCTAssertFalse(NotificationDeliveryStatus.resolve(permission: .authorized, registration: .registering).isReady)
        XCTAssertTrue(NotificationDeliveryStatus.resolve(permission: .authorized, registration: .registered).isReady)
    }

    func testQuietAlertsRequireRegistrationAndKeepQuietDeliverySemantics() {
        let registered = NotificationDeliveryStatus.resolve(permission: .provisional, registration: .registered)
        XCTAssertEqual(registered, .deliveredQuietly)
        XCTAssertTrue(registered.isReady)
        XCTAssertNotEqual(registered.title, NotificationDeliveryStatus.ready.title)

        let failed = NotificationDeliveryStatus.resolve(permission: .provisional, registration: .failed("Offline"))
        XCTAssertEqual(failed, .registrationFailed)
        XCTAssertFalse(failed.isReady)
    }

    func testRegisteredDeviceDoesNotOverridePermissionRestrictions() {
        XCTAssertEqual(NotificationDeliveryStatus.resolve(permission: .denied, registration: .registered), .turnedOff)
        XCTAssertFalse(NotificationDeliveryStatus.resolve(permission: .denied, registration: .registered).isReady)
        XCTAssertEqual(NotificationDeliveryStatus.resolve(permission: .notDetermined, registration: .registered), .permissionNeeded)
        XCTAssertEqual(NotificationDeliveryStatus.resolve(permission: .ephemeral, registration: .registered), .temporarilyAllowed)
    }
}
