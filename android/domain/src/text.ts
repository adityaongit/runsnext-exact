// Swift's string and collection rules the ported policies depend on. Explicit character
// classes instead of `\p{...}` keep these portable to any Hermes build.

// CharacterSet.whitespaces: Unicode Zs plus tab.
const WHITESPACES = "\\t \\u00a0\\u1680\\u2000-\\u200a\\u202f\\u205f\\u3000";
// CharacterSet.newlines: U+000A to U+000D, U+0085, U+2028, U+2029.
const NEWLINES = "\\n\\u000b\\f\\r\\u0085\\u2028\\u2029";

const trimmer = (set: string) => new RegExp(`^[${set}]+|[${set}]+$`, "g");
const trimWS = trimmer(WHITESPACES);
const trimWSNL = trimmer(WHITESPACES + NEWLINES);

/** `trimmingCharacters(in: .whitespaces)`: spaces and tabs, not new lines. */
export const trimWhitespaces = (s: string): string => s.replace(trimWS, "");
/** `trimmingCharacters(in: .whitespacesAndNewlines)`. */
export const trimWhitespacesAndNewlines = (s: string): string => s.replace(trimWSNL, "");
/** One of `CharacterSet.newlines`. */
export const newline = new RegExp(`[${NEWLINES}]`);
/** `CharacterSet.whitespacesAndNewlines`, for membership tests. */
export const whitespaceOrNewline = new RegExp(`[${WHITESPACES}${NEWLINES}]`);

/** Foundation's `localizedCaseInsensitiveContains`. An empty needle never matches. Upper-casing
 *  both sides folds ß to SS the way Foundation does. */
export function localizedCaseInsensitiveContains(haystack: string, needle: string): boolean {
    return needle !== "" && haystack.toUpperCase().includes(needle.toUpperCase());
}

/** Foundation's `localizedCaseInsensitiveCompare`: collation order, case ignored, accents kept. */
export function localizedCaseInsensitiveCompare(a: string, b: string): number {
    return Math.sign(a.localeCompare(b, undefined, { sensitivity: "accent" }));
}

/** Turns Swift's `areInIncreasingOrder` predicate into a stable `Array.prototype.sort` comparator. */
export function by<T>(less: (a: T, b: T) => boolean): (a: T, b: T) => number {
    return (a, b) => (less(a, b) ? -1 : less(b, a) ? 1 : 0);
}

/** `Dictionary(grouping:by:)`, keeping each group's order and the order keys first appear. */
export function groupBy<T>(items: readonly T[], key: (item: T) => string): Map<string, T[]> {
    const groups = new Map<string, T[]>();
    for (const item of items) {
        const k = key(item);
        const group = groups.get(k);
        if (group) group.push(item);
        else groups.set(k, [item]);
    }
    return groups;
}

/** `max(by:)`: the first of the largest, as Swift's returns. */
export function maxBy<T>(items: readonly T[], value: (item: T) => number): T | undefined {
    let best: T | undefined;
    let bestValue = 0;
    for (const item of items) {
        const v = value(item);
        if (best === undefined || bestValue < v) {
            best = item;
            bestValue = v;
        }
    }
    return best;
}

/** A dictionary read that ignores `Object.prototype` keys such as `constructor`. */
export function own<T>(record: Readonly<Record<string, T>> | undefined, key: string): T | undefined {
    return record && Object.prototype.hasOwnProperty.call(record, key) ? record[key] : undefined;
}

/** Swift `Int(String)`: optional sign, ASCII digits, nothing else. */
export function parseInt10(text: string): number | undefined {
    return /^[+-]?[0-9]+$/.test(text) ? Number(text) : undefined;
}

/** `split(separator:)`, which drops empty pieces. */
export const splitDroppingEmpty = (s: string, separator: string | RegExp): string[] =>
    s.split(separator).filter((piece) => piece !== "");

/** Grapheme counts in Swift; code points here (the same for anything without combining marks). */
export const characterCount = (s: string): number => Array.from(s).length;
