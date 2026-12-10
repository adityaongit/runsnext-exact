// ios/RunsnextTests/NotificationStateTests.swift
import { describe, expect, test } from "bun:test";
import { NotificationDeliveryStatus, NotificationPermission, NotificationSetupAction } from "../src/index.ts";

const offline = { kind: "failed", message: "Offline" } as const;
const idle = { kind: "idle" } as const;
const registering = { kind: "registering" } as const;
const registered = { kind: "registered" } as const;

describe("NotificationStateTests", () => {
    test("denied permission points to settings even when the server has a registered device", () => {
        expect(NotificationSetupAction.resolve("denied", registered)).toBe("openSettings");
        expect(NotificationPermission.permitsNotifications("denied")).toBe(false);
    });

    test("unrequested permission comes before registration recovery", () => {
        expect(NotificationSetupAction.resolve("notDetermined", offline)).toBe("requestPermission");
        expect(NotificationSetupAction.resolve("unknown", idle)).toBe("checkPermission");
    });

    test("authorized registration failure offers retry and the pending state waits", () => {
        expect(NotificationSetupAction.resolve("authorized", offline)).toBe("retryRegistration");
        expect(NotificationSetupAction.resolve("authorized", registering)).toBe("waitingForRegistration");
        expect(NotificationSetupAction.resolve("authorized", registered)).toBe("openSettings");
    });

    test("quiet authorization remains distinct from full permission", () => {
        expect(NotificationPermission.permitsNotifications("provisional")).toBe(true);
        expect(NotificationPermission.title("provisional")).not.toBe(NotificationPermission.title("authorized"));
        expect(NotificationSetupAction.resolve("provisional", idle)).toBe("retryRegistration");
    });

    test("allowed permission does not report ready when registration fails", () => {
        const status = NotificationDeliveryStatus.resolve("authorized", offline);
        expect(status).toBe("registrationFailed");
        expect(NotificationDeliveryStatus.isReady(status)).toBe(false);
        expect(NotificationDeliveryStatus.title(status)).not.toBe(NotificationPermission.title("authorized"));
        expect(NotificationDeliveryStatus.isReady(NotificationDeliveryStatus.resolve("authorized", idle))).toBe(false);
        expect(NotificationDeliveryStatus.isReady(NotificationDeliveryStatus.resolve("authorized", registering))).toBe(false);
        expect(NotificationDeliveryStatus.isReady(NotificationDeliveryStatus.resolve("authorized", registered))).toBe(true);
    });

    test("quiet alerts require registration and keep quiet delivery semantics", () => {
        const quiet = NotificationDeliveryStatus.resolve("provisional", registered);
        expect(quiet).toBe("deliveredQuietly");
        expect(NotificationDeliveryStatus.isReady(quiet)).toBe(true);
        expect(NotificationDeliveryStatus.title(quiet)).not.toBe(NotificationDeliveryStatus.title("ready"));
        const failed = NotificationDeliveryStatus.resolve("provisional", offline);
        expect(failed).toBe("registrationFailed");
        expect(NotificationDeliveryStatus.isReady(failed)).toBe(false);
    });

    test("a registered device does not override permission restrictions", () => {
        expect(NotificationDeliveryStatus.resolve("denied", registered)).toBe("turnedOff");
        expect(NotificationDeliveryStatus.isReady(NotificationDeliveryStatus.resolve("denied", registered))).toBe(false);
        expect(NotificationDeliveryStatus.resolve("notDetermined", registered)).toBe("permissionNeeded");
        expect(NotificationDeliveryStatus.resolve("ephemeral", registered)).toBe("temporarilyAllowed");
    });
});
