// ios/RunsnextTests/ProductionBranchesTests.swift
import { describe, expect, test } from "bun:test";
import { NotificationPreferences, ProductionBranches, RunCopy, WorkspaceResponse, decodeNotificationPreferences } from "../src/index.ts";
import { at } from "./support.ts";

describe("ProductionBranchesTests", () => {
    test("preferences from an older server fall back to main and master and stay out of the cache", () => {
        const older = decodeNotificationPreferences(JSON.parse(`{"success":true,"failure":true,"approval":false,"started":false}`));
        expect(older.productionBranches).toBeUndefined();
        expect(NotificationPreferences.effectiveProductionBranches(older)).toEqual(["main", "master"]);
        expect("productionBranches" in JSON.parse(JSON.stringify(older))).toBe(false);

        const current = decodeNotificationPreferences(JSON.parse(`{"success":true,"failure":true,"approval":false,"started":false,"productionBranches":["trunk"]}`));
        expect(NotificationPreferences.effectiveProductionBranches(current)).toEqual(["trunk"]);
        expect(decodeNotificationPreferences(JSON.parse(JSON.stringify(current)))).toEqual(current);
    });

    test("typed text splits on commas and new lines and shows as a comma list", () => {
        expect(ProductionBranches.parse(" main, release/* ,\n*-prod,, ")).toEqual(["main", "release/*", "*-prod"]);
        expect(ProductionBranches.parse("   ")).toEqual([]);
        expect(ProductionBranches.text(["main", "release/*"])).toBe("main, release/*");
    });

    test("rules match the server and name the pattern", () => {
        const most = Array.from({ length: ProductionBranches.maxCount }, (_, i) => `release-${i}`);
        expect(ProductionBranches.problem(most)).toBeUndefined();
        expect(ProductionBranches.problem(["r".repeat(250), "*", "release/*", "*-prod"])).toBeUndefined();

        const cases: [string[], string][] = [
            [[], "Add at least one production branch, such as main."],
            [[...most, "one-more"], "Use 20 production branch patterns or fewer."],
            [["r".repeat(251)], "Keep each production branch pattern to 250 characters or fewer."],
            [["main", ""], "A production branch pattern is empty."],
            [["release/*/*"], `"release/*/*" has more than one *. Use a single * per pattern.`],
            [["hot fix"], `"hot fix" can't contain spaces or any of these characters: ~ ^ : ? [ \\`],
            [["main~1"], `"main~1" can't contain spaces or any of these characters: ~ ^ : ? [ \\`],
            [["feature/[x]"], `"feature/[x]" can't contain spaces or any of these characters: ~ ^ : ? [ \\`],
            [["Main", "main"], `"main" is listed twice.`],
        ];
        for (const [patterns, message] of cases) {
            const problem = ProductionBranches.problem(patterns);
            expect(problem && RunCopy.productionBranchProblem(problem)).toBe(message);
        }
    });

    test("workspace swaps preferences without losing the rest", () => {
        const workspace: WorkspaceResponse = {
            connections: [], projects: [], preferences: NotificationPreferences.defaults(), watchLimit: 7,
            repositories: { items: [], updatedAt: at(0) }, armedBuildIds: ["b"],
        };
        expect(WorkspaceResponse.supportsProductionBranches(workspace)).toBe(false);
        const replaced = WorkspaceResponse.replacingPreferences(workspace, { ...NotificationPreferences.defaults(), productionBranches: ["trunk"] });
        expect(WorkspaceResponse.productionBranches(replaced)).toEqual(["trunk"]);
        expect(WorkspaceResponse.supportsProductionBranches(replaced)).toBe(true);
        expect(replaced.watchLimit).toBe(7);
        expect(WorkspaceResponse.armedBuildIDSet(replaced)).toEqual(new Set(["b"]));
    });
});
