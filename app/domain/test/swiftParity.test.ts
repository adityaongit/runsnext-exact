// Edge behaviors read from Swift's Foundation on macOS 26 (a scratch executable linking RunsnextClient),
// so the port matches where Swift's rules are not obvious from the source.
import { describe, expect, test } from "bun:test";
import { BuildDuration, ProductionBranchMatcher, RunCopy, SafeLink, parseISO8601, pathComponent } from "../src/index.ts";
import { localizedCaseInsensitiveCompare, localizedCaseInsensitiveContains } from "../src/text.ts";

const seconds = (s: string) => parseISO8601(s)?.getTime() ?? NaN;

describe("Swift parity", () => {
    test("ISO 8601 dates parse as APIJSON.decoder() does", () => {
        expect(seconds("2026-10-16T08:02:01.2509Z")).toBe(1792137721250);
        expect(seconds("2026-10-16T08:02:01.9999Z")).toBe(1792137721999);
        expect(seconds("2026-10-16T08:02:01+05:30")).toBe(1792117921000);
        expect(seconds("2026-10-16T08:02:01+0530")).toBe(1792117921000);
        expect(seconds("2026-10-16T08:02:01.5+01:00")).toBe(1792134121500);
        expect(seconds("2026-10-16T08:02:01.1-01:30")).toBe(1792143121100);
        expect(seconds("2026-02-30T00:00:00Z")).toBe(1772409600000); // rolls over to 2 March, as Apple's does
        expect(seconds("2026-10-16T24:00:00Z")).toBe(1792195200000);
        for (const bad of ["2026-10-16T08:02:01", "2026-13-01T00:00:00Z", "2026-10-16t08:02:01z", "2026-10-16T08:02:01.Z",
            "2026-10-16T08:02:60Z", "2026-10-16 08:02:01Z", "2026-10-32T00:00:00Z", "2026-10-16T25:00:00Z", "+2026-10-16T08:02:01Z"]) {
            expect(parseISO8601(bad)).toBeUndefined();
        }
    });

    test("the build deep link encodes as URLComponents does", () => {
        expect(SafeLink.build("circleci:gh/fntune/api:run?x=1&y=2")).toBe("runsnext://build?id=circleci:gh/fntune/api:run?x%3D1%26y%3D2");
        expect(SafeLink.build("a b+c/d#e%f=g")).toBe("runsnext://build?id=a%20b+c/d%23e%25f%3Dg");
        expect(SafeLink.build(`é~!$'()*,;@[]|^\`{}<>"\\`)).toBe("runsnext://build?id=%C3%A9~!$'()*,;@%5B%5D%7C%5E%60%7B%7D%3C%3E%22%5C");
        expect(SafeLink.buildID("runsnext://BUILD?id=x")).toBeUndefined();
        expect(SafeLink.buildID("RUNSNEXT://build?foo=1&id=a%20b+c&id=z")).toBe("a b+c");
        expect(SafeLink.buildID("runsnext://build?id")).toBeUndefined();
        expect(SafeLink.buildID("runsnext://build?id=")).toBe("");
        expect(SafeLink.buildID("runsnext://build?id=%E0%A4")).toBeUndefined();
        expect(SafeLink.buildID("runsnext://build/x?id=1")).toBe("1");
        expect(SafeLink.buildID("runsnext://u@build:80?id=1")).toBe("1");
    });

    test("web links need https and a host", () => {
        for (const ok of ["HTTPS://Example.com", "https://user@host.com/x", "https://a.com/x y", "https://a.com:99999", "https://[::1]/", "https://a.com/x#frag"]) {
            expect(SafeLink.web(ok)).toBe(ok);
        }
        for (const bad of ["https://", "https:///path", "https://a b.com", " https://a.com", "https://a.com:x", "https:a.com"]) {
            expect(SafeLink.web(bad)).toBeUndefined();
        }
    });

    test("titles sort in collation order, case ignored", () => {
        const pairs: [string, string, number][] = [
            ["app-web", "app2", -1], ["_x", "a", -1], ["Alpha", "alpha", 0], ["b", "B2", -1], ["Zeta", "alpha", 1],
            ["item10", "item9", -1], ["é", "f", -1], ["app", "app-web", -1], ["a b", "a-b", -1], ["x.y", "x_y", 1],
        ];
        for (const [a, b, order] of pairs) expect([a, b, localizedCaseInsensitiveCompare(a, b)]).toEqual([a, b, order]);
    });

    test("search containment", () => {
        expect(localizedCaseInsensitiveContains("abc", "")).toBe(false);
        expect(localizedCaseInsensitiveContains("Straße", "STRASSE")).toBe(true);
        expect(localizedCaseInsensitiveContains("café", "CAFE")).toBe(false);
    });

    test("numbers, durations and path components", () => {
        expect(RunCopy.showAllBranches(1234, "en-IN")).toBe("Show all 1,234 branches");
        expect(RunCopy.showAllBranches(1234567, "en-IN")).toBe("Show all 12,34,567 branches");
        expect(RunCopy.dayTitle(new Date(2026, 10, 26), new Date(2026, 11, 10), "en-IN")).toBe("Thursday, 26 Nov");
        expect([3725.9, 59.9, -5].map(BuildDuration.formatted)).toEqual(["1h 2m", "0m 59s", "0m 0s"]);
        expect(pathComponent("circleci:gh/a b/é")).toBe("circleci%3Agh%2Fa%20b%2F%C3%A9");
    });

    test("a second * in a pattern is literal", () => {
        expect(ProductionBranchMatcher.isProduction("ab", ["ab*b"])).toBe(false);
        expect(ProductionBranchMatcher.isProduction("abb", ["ab*b"])).toBe(true);
        expect(ProductionBranchMatcher.isProduction("a*b", ["a*b*"])).toBe(false);
        expect(ProductionBranchMatcher.isProduction("a*bc", ["a*b*"])).toBe(false);
    });
});
