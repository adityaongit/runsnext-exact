import Foundation

enum NotificationPermission: Equatable {
    case unknown, notDetermined, denied, authorized, provisional, ephemeral

    var permitsNotifications: Bool {
        self == .authorized || self == .provisional || self == .ephemeral
    }

    var title: String {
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

enum NotificationRegistrationState: Equatable {
    case idle, registering, registered, failed(String)

    var title: String {
        switch self {
        case .idle: "Not registered"
        case .registering: "Registering this iPhone"
        case .registered: "Registered with runsnext"
        case .failed: "Registration needs attention"
        }
    }
}

enum NotificationSetupAction: Equatable {
    case checkPermission, requestPermission, openSettings, retryRegistration, waitingForRegistration

    static func resolve(permission: NotificationPermission, registration: NotificationRegistrationState) -> Self {
        switch permission {
        case .unknown: return .checkPermission
        case .notDetermined: return .requestPermission
        case .denied: return .openSettings
        case .authorized, .provisional, .ephemeral:
            switch registration {
            case .idle, .failed: return .retryRegistration
            case .registering: return .waitingForRegistration
            case .registered: return .openSettings
            }
        }
    }
}
