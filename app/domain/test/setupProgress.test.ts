// ios/RunsnextTests/SetupProgressTests.swift
import { describe, expect, test } from "bun:test";
import { SetupProgressStore, accountIDForLocalPreferences, type SessionTokens } from "../src/index.ts";

const withStore = (body: (store: SetupProgressStore, defaults: Map<string, string>) => void) => {
    const defaults = new Map<string, string>();
    body(new SetupProgressStore(defaults), defaults);
};

describe("SetupProgressTests", () => {
    test("completed setup stays complete after all projects are unwatched or disconnected", () => withStore((store) => {
        expect(store.resolve("account-a", true, true)).toBe("complete");
        expect(store.resolve("account-a", true, false)).toBe("complete");
        expect(store.resolve("account-a", false, false)).toBe("complete");
    }));

    test("interrupted setup remains in progress until the notification step is finished", () => withStore((store) => {
        expect(store.resolve("account-a", false, false)).toBe("inProgress");
        expect(store.resolve("account-a", true, true)).toBe("inProgress");
        store.complete("account-a");
        expect(store.resolve("account-a", true, true)).toBe("complete");
    }));

    test("setup completion does not carry across accounts", () => withStore((store) => {
        store.complete("account-a");
        expect(store.resolve("account-b", false, false)).toBe("inProgress");
        expect(store.resolve("account-a", false, false)).toBe("complete");
    }));

    test("legacy interrupted setup migrates only once", () => withStore((store, defaults) => {
        defaults.set("runsnext.setupInProgress", "true");
        expect(store.resolve("account-a", true, true)).toBe("inProgress");
        expect(defaults.has("runsnext.setupInProgress")).toBe(false);
        expect(store.resolve("account-b", true, true)).toBe("complete");
    }));

    test("account preference namespace uses the stable subject and rejects malformed claims", () => {
        const id = crypto.randomUUID().toLowerCase();
        const token = (subject: unknown): SessionTokens => {
            const payload = Buffer.from(JSON.stringify({ sub: subject, sid: crypto.randomUUID() })).toString("base64")
                .replace(/\+/g, "-").replace(/\//g, "_").replace(/=/g, "");
            return { accessToken: `header.${payload}.signature`, refreshToken: crypto.randomUUID() };
        };
        expect(accountIDForLocalPreferences(token(id))).toBe(id);
        expect(accountIDForLocalPreferences(token(id.toUpperCase()))).toBe(id);
        const first = token(id);
        const rotated = token(id);
        expect(first.accessToken).not.toBe(rotated.accessToken);
        expect(accountIDForLocalPreferences(first)).toBe(accountIDForLocalPreferences(rotated)!);
        expect(accountIDForLocalPreferences(token(12))).toBeUndefined();
        expect(accountIDForLocalPreferences(token(""))).toBeUndefined();
        expect(accountIDForLocalPreferences({ accessToken: "malformed", refreshToken: "" })).toBeUndefined();
    });
});
