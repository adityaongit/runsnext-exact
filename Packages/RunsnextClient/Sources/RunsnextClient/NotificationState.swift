import Foundation

public enum NotificationPermission: Equatable {
    case unknown, notDetermined, denied, authorized, provisional, ephemeral

    public var permitsNotifications: Bool {
        self == .authorized || self == .provisional || self == .ephemeral
    }

    public var title: String {
        switch self {
        case .unknown: "Checking permission"
        case .notDetermined: "Permission needed"
        case .denied: "Turned off in iOS"
        case .authorized: "Allowed by iOS"
        case .provisional: "Delivered quietly"
        case .ephemeral: "Temporarily allowed"
        }
    }
}

public enum NotificationRegistrationState: Equatable {
    case idle, registering, registered, failed(String)

    public var title: String {
        switch self {
        case .idle: "Not registered"
        case .registering: "Registering this iPhone"
        case .registered: "Registered with runsnext"
        case .failed: "Registration needs attention"
        }
    }
}

public enum NotificationDeliveryStatus: Equatable {
    case checkingPermission, permissionNeeded, turnedOff
    case registrationNeeded, registering, registrationFailed
    case ready, deliveredQuietly, temporarilyAllowed

    public static func resolve(permission: NotificationPermission, registration: NotificationRegistrationState) -> Self {
        switch permission {
        case .unknown: return .checkingPermission
        case .notDetermined: return .permissionNeeded
        case .denied: return .turnedOff
        case .authorized, .provisional, .ephemeral:
            switch registration {
            case .idle: return .registrationNeeded
            case .registering: return .registering
            case .failed: return .registrationFailed
            case .registered:
                switch permission {
                case .provisional: return .deliveredQuietly
                case .ephemeral: return .temporarilyAllowed
                default: return .ready
                }
            }
        }
    }

    public var isReady: Bool {
        switch self {
        case .ready, .deliveredQuietly, .temporarilyAllowed: true
        default: false
        }
    }

    public var title: String {
        switch self {
        case .checkingPermission: "Checking permission"
        case .permissionNeeded: "Permission needed"
        case .turnedOff: "Turned off in iOS"
        case .registrationNeeded: "Registration needed"
        case .registering: "Registering this iPhone"
        case .registrationFailed: "Registration needs attention"
        case .ready: "Ready for build alerts"
        case .deliveredQuietly: "Alerts delivered quietly"
        case .temporarilyAllowed: "Alerts temporarily allowed"
        }
    }
}

public enum NotificationSetupAction: Equatable {
    case checkPermission, requestPermission, openSettings, retryRegistration, waitingForRegistration

    public static func resolve(permission: NotificationPermission, registration: NotificationRegistrationState) -> Self {
        switch NotificationDeliveryStatus.resolve(permission: permission, registration: registration) {
        case .checkingPermission: .checkPermission
        case .permissionNeeded: .requestPermission
        case .turnedOff, .ready, .deliveredQuietly, .temporarilyAllowed: .openSettings
        case .registrationNeeded, .registrationFailed: .retryRegistration
        case .registering: .waitingForRegistration
        }
    }
}
