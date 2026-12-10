// NotificationState.swift: what the notification settings row says and offers.
// The cases are iOS's (provisional and ephemeral authorization) and the titles say iOS and iPhone;
// Android maps its own permission onto them and may want its own words.

export type NotificationPermission = "unknown" | "notDetermined" | "denied" | "authorized" | "provisional" | "ephemeral";

export const NotificationPermission = {
    permitsNotifications: (p: NotificationPermission) => p === "authorized" || p === "provisional" || p === "ephemeral",
    title: (p: NotificationPermission) => ({
        unknown: "Checking permission",
        notDetermined: "Permission needed",
        denied: "Turned off in iOS",
        authorized: "Allowed by iOS",
        provisional: "Delivered quietly",
        ephemeral: "Temporarily allowed",
    })[p],
};

export type NotificationRegistrationState =
    | { kind: "idle" }
    | { kind: "registering" }
    | { kind: "registered" }
    | { kind: "failed"; message: string };

export const NotificationRegistrationState = {
    title: (s: NotificationRegistrationState) => ({
        idle: "Not registered",
        registering: "Registering this iPhone",
        registered: "Registered with runsnext",
        failed: "Registration needs attention",
    })[s.kind],
};

export type NotificationDeliveryStatus =
    | "checkingPermission" | "permissionNeeded" | "turnedOff"
    | "registrationNeeded" | "registering" | "registrationFailed"
    | "ready" | "deliveredQuietly" | "temporarilyAllowed";

export const NotificationDeliveryStatus = {
    resolve(permission: NotificationPermission, registration: NotificationRegistrationState): NotificationDeliveryStatus {
        switch (permission) {
            case "unknown": return "checkingPermission";
            case "notDetermined": return "permissionNeeded";
            case "denied": return "turnedOff";
        }
        switch (registration.kind) {
            case "idle": return "registrationNeeded";
            case "registering": return "registering";
            case "failed": return "registrationFailed";
            case "registered": return permission === "provisional" ? "deliveredQuietly" : permission === "ephemeral" ? "temporarilyAllowed" : "ready";
        }
    },

    isReady: (s: NotificationDeliveryStatus) => s === "ready" || s === "deliveredQuietly" || s === "temporarilyAllowed",

    title: (s: NotificationDeliveryStatus) => ({
        checkingPermission: "Checking permission",
        permissionNeeded: "Permission needed",
        turnedOff: "Turned off in iOS",
        registrationNeeded: "Registration needed",
        registering: "Registering this iPhone",
        registrationFailed: "Registration needs attention",
        ready: "Ready for build alerts",
        deliveredQuietly: "Alerts delivered quietly",
        temporarilyAllowed: "Alerts temporarily allowed",
    })[s],
};

export type NotificationSetupAction = "checkPermission" | "requestPermission" | "openSettings" | "retryRegistration" | "waitingForRegistration";

export const NotificationSetupAction = {
    resolve(permission: NotificationPermission, registration: NotificationRegistrationState): NotificationSetupAction {
        switch (NotificationDeliveryStatus.resolve(permission, registration)) {
            case "checkingPermission": return "checkPermission";
            case "permissionNeeded": return "requestPermission";
            case "turnedOff": case "ready": case "deliveredQuietly": case "temporarilyAllowed": return "openSettings";
            case "registrationNeeded": case "registrationFailed": return "retryRegistration";
            case "registering": return "waitingForRegistration";
        }
    },
};
