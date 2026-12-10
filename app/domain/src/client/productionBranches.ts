// ProductionBranches.swift: the patterns whose `build-and-deploy` runs ship to production.
// Matching is ProductionBranchMatcher's. The server checks the same rules in
// backend/src/production-branches.ts and words its errors the way RunCopy does.
import { trimWhitespaces } from "../text.ts";

export type ProductionBranchProblem =
    | { kind: "empty" }
    | { kind: "tooMany" }
    | { kind: "tooLong" }
    | { kind: "blank" }
    | { kind: "invalidCharacter"; pattern: string }
    | { kind: "multipleWildcards"; pattern: string }
    | { kind: "duplicate"; pattern: string };

// Swift's forbidden set: whitespacesAndNewlines, controlCharacters (Cc and the BMP's Cf) and ~^:?[\
const FORBIDDEN = new RegExp(
    "[\\t-\\r \\u0085\\u00a0\\u1680\\u2000-\\u200a\\u2028\\u2029\\u202f\\u205f\\u3000" + // white space and new lines
    "\\u0000-\\u001f\\u007f-\\u009f" + // Cc
    "\\u00ad\\u0600-\\u0605\\u061c\\u06dd\\u070f\\u0890\\u0891\\u08e2\\u180e\\u200b-\\u200f\\u202a-\\u202e\\u2060-\\u2064\\u2066-\\u206f\\ufeff\\ufff9-\\ufffb" + // Cf
    "~^:?\\[\\\\]",
);

// Character.isNewline, plus the comma.
const SEPARATORS = new RegExp("[,\\n\\u000b\\f\\r\\u0085\\u2028\\u2029]");

export const ProductionBranches = {
    /** What a server without the setting, or an account that never changed it, uses. */
    defaults: ["main", "master"] as readonly string[],
    maxCount: 20,
    maxLength: 250,

    /** The patterns in what someone typed: commas or new lines separate them, surrounding spaces dropped. */
    parse: (text: string): string[] =>
        text.split(SEPARATORS).map(trimWhitespaces).filter((piece) => piece !== ""),

    /** The patterns as the settings field shows them. */
    text: (patterns: readonly string[]): string => patterns.join(", "),

    /** The first rule the patterns break, in the order the server checks them. */
    problem(patterns: readonly string[]): ProductionBranchProblem | undefined {
        if (patterns.length === 0) return { kind: "empty" };
        if (patterns.length > ProductionBranches.maxCount) return { kind: "tooMany" };
        const seen = new Set<string>();
        for (const pattern of patterns) {
            if (pattern === "") return { kind: "blank" };
            if (pattern.length > ProductionBranches.maxLength) return { kind: "tooLong" };
            if (FORBIDDEN.test(pattern)) return { kind: "invalidCharacter", pattern };
            if (pattern.split("*").length > 2) return { kind: "multipleWildcards", pattern };
            const key = pattern.toLowerCase();
            if (seen.has(key)) return { kind: "duplicate", pattern };
            seen.add(key);
        }
        return undefined;
    },
};
