// ios/RunsnextTests/WebhookMonitoringTests.swift. WebhookRequestTests drive APIClient over HTTP and
// stay with the app's data layer; only their 409 classification is checked here.
import { describe, expect, test } from "bun:test";
import {
    APIError,
    HookConfiguration,
    MonitoringMode,
    MonitoringState,
    ProjectHook,
    ProjectMonitoring,
    RunCopy,
    WebhookSwitchResult,
    decodeHookConfiguration,
    decodeItemList,
    decodeProjectMonitoring,
    decodeWebhookSwitchResult,
} from "../src/index.ts";

const monitoring = (json: string) => decodeProjectMonitoring(JSON.parse(json));

describe("WebhookMonitoringTests", () => {
    test("monitoring from a server before shared sources keeps the manual flow", () => {
        const status = monitoring(`{ "mode": "legacy", "hooks": [
          { "id": "hook-1", "kind": "provider", "configured": true, "verified": false, "lastDeliveryAt": null } ] }`);
        const hook = ProjectMonitoring.providerHook(status)!;
        expect(status.pending).toBeUndefined();
        expect(hook.automatic).toBeUndefined();
        expect(hook.shared).toBeUndefined();
        expect(hook.setupError).toBeUndefined();
        expect(ProjectMonitoring.supportsAutomaticSetup(status)).toBe(false);
        expect(ProjectMonitoring.isPending(status)).toBe(false);
        expect(ProjectMonitoring.canRequestWebhooks(status)).toBe(false); // an older server switches only after a verified delivery
        expect(MonitoringState.resolve(status)).toEqual({ kind: "polling", mode: "legacy" });
        expect(ProjectMonitoring.showsManualSetup(status, MonitoringState.resolve(status))).toBe(true);
        expect(ProjectHook.setupMethod(hook)).toBeUndefined();
        expect(ProjectHook.isShared(hook)).toBe(false);
        expect(ProjectHook.canReplaceSecret(hook)).toBe(true);

        const verified = monitoring(`{ "mode": "legacy", "hooks": [
          { "id": "hook-1", "kind": "provider", "configured": true, "verified": true, "lastDeliveryAt": "2026-11-20T10:00:00Z" } ] }`);
        expect(ProjectMonitoring.canRequestWebhooks(verified)).toBe(true);
    });

    test("pending shared source waits for its first delivery and hides the manual flow", () => {
        const status = monitoring(`{ "mode": "legacy", "pending": true, "hooks": [
          { "id": "source-1", "kind": "provider", "configured": true, "verified": false, "lastDeliveryAt": null,
            "automatic": true, "pending": true, "shared": true, "setupError": null } ] }`);
        const hook = ProjectMonitoring.providerHook(status)!;
        const state = MonitoringState.resolve(status);
        expect(ProjectMonitoring.supportsAutomaticSetup(status)).toBe(true);
        expect(ProjectMonitoring.isPending(status)).toBe(true);
        expect(state).toEqual({ kind: "pending" });
        expect(MonitoringState.detail(state)).toBe("Waiting for the first delivery. Polling continues until then.");
        expect(ProjectMonitoring.canRequestWebhooks(status)).toBe(false);
        expect(ProjectMonitoring.showsManualSetup(status, state)).toBe(false);
        expect(ProjectHook.setupMethod(hook)).toBe("Set up automatically");
        expect(ProjectHook.isShared(hook)).toBe(true);
        expect(ProjectHook.canReplaceSecret(hook)).toBe(false);
    });

    test("switched project reads webhooks", () => {
        const status = monitoring(`{ "mode": "webhook", "pending": false, "hooks": [
          { "id": "source-1", "kind": "provider", "configured": true, "verified": true, "lastDeliveryAt": "2026-11-28T06:00:00.123Z",
            "automatic": false, "pending": false, "shared": false, "setupError": null } ] }`);
        const state = MonitoringState.resolve(status);
        expect(state).toEqual({ kind: "webhooks" });
        expect(MonitoringState.detail(state)).toBeUndefined();
        expect(MonitoringMode.title(status.mode)).toBe("Webhooks");
        expect(ProjectMonitoring.canRequestWebhooks(status)).toBe(false);
        expect(ProjectHook.setupMethod(ProjectMonitoring.providerHook(status)!)).toBe("Set up by hand");
        expect(ProjectMonitoring.showsManualSetup(status, state)).toBe(true); // a webhook set up by hand keeps its delivery URL on screen
        expect(ProjectHook.canReplaceSecret(ProjectMonitoring.providerHook(status)!)).toBe(false); // a verified key is not replaced
    });

    test("refused registration asks for the manual setup in the server's words", () => {
        const status = monitoring(`{ "mode": "legacy", "pending": false, "hooks": [
          { "id": "source-1", "kind": "provider", "configured": false, "verified": false, "lastDeliveryAt": null,
            "automatic": false, "pending": false, "shared": false,
            "setupError": "CircleCI did not allow runsnext to add a webhook (HTTP 403)." } ] }`);
        const stored = MonitoringState.resolve(status);
        expect(stored).toEqual({ kind: "setupRequired", message: "CircleCI did not allow runsnext to add a webhook (HTTP 403)." });
        expect(ProjectMonitoring.showsManualSetup(status, stored)).toBe(true);
        expect(ProjectMonitoring.canRequestWebhooks(status)).toBe(true); // the person can try again once the token can add webhooks
        expect(ProjectHook.setupMethod(ProjectMonitoring.providerHook(status)!)).toBeUndefined(); // nothing is set up yet
        expect(MonitoringState.detail(MonitoringState.resolve(status, "Set it up by hand instead."))).toBe("Set it up by hand instead.");
    });

    test("hook configuration says when the signing key is withheld", () => {
        const decode = (json: string) => decodeHookConfiguration(JSON.parse(json));
        expect(HookConfiguration.secretWithheld(decode(`{"id":"source-1","kind":"provider","secret":null,"lastDeliveryAt":null,"shared":true}`))).toBe(true);
        const old = decode(`{"id":"hook-1","kind":"provider","secret":null,"lastDeliveryAt":null}`);
        expect(old.shared).toBeUndefined();
        expect(HookConfiguration.secretWithheld(old)).toBe(false);
        expect(HookConfiguration.secretWithheld(decode(`{"id":"hook-1","kind":"provider","secret":"generated","lastDeliveryAt":null}`))).toBe(false);
    });

    test("switch results use the monitoring screen's words", () => {
        const list = decodeItemList(decodeWebhookSwitchResult)(JSON.parse(`{ "items": [
          { "projectId": "p1", "outcome": "switched" },
          { "projectId": "p2", "outcome": "pending" },
          { "projectId": "p3", "outcome": "setup_required", "message": "Vercel did not allow runsnext to add a webhook to this project." },
          { "projectId": "p4", "outcome": "error", "message": "CircleCI is temporarily unavailable. Try again." },
          { "projectId": "p5", "outcome": "something_new" } ] }`));
        expect(list.items.map((r) => r.outcome)).toEqual(["switched", "pending", "setup_required", "error", "error"]);
        expect(list.items.map(WebhookSwitchResult.detail)).toEqual([
            "Webhooks",
            "Waiting for the first delivery. Polling continues until then.",
            "Vercel did not allow runsnext to add a webhook to this project.",
            "CircleCI is temporarily unavailable. Try again.",
            "Not switched",
        ]);
    });

    test("both apps use the same monitoring words", () => {
        expect(RunCopy.useWebhooks).toBe("Use webhooks");
        expect(RunCopy.useManualRefresh).toBe("Use manual refresh");
        expect(RunCopy.waitingForFirstDelivery).toBe("Waiting for the first delivery. Polling continues until then.");
        expect(RunCopy.setUpAutomatically).toBe("Set up automatically");
        expect(RunCopy.setUpByHand).toBe("Set up by hand");
        expect(RunCopy.sharedWithOthers).toBe("Shared with other runsnext users");
        expect(RunCopy.switchAllProjects).toBe("Switch all projects to webhooks");
        expect(RunCopy.switchAllConfirmMessage.startsWith("The server will add a webhook to each project in CircleCI or Vercel using the saved token.")).toBe(true);
    });

    test("only the provider's webhook refusal counts as setup required (WebhookRequestTests)", () => {
        expect(new APIError("webhook_setup_required", "Set it up by hand.", 409).isWebhookSetupRequired).toBe(true);
        expect(new APIError("provider_reconnect", "Reconnect CircleCI.", 409).isWebhookSetupRequired).toBe(false);
    });
});
