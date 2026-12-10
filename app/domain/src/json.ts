// The decode layer: Swift's `Codable` rules for the shapes this app reads.
// - A required key that is missing or null throws; extra keys are ignored.
// - An optional key may be missing or null, but a value of the wrong type still throws.
// - Integers must be integral numbers (42.0 is 42; 42.5 throws). Booleans must be booleans.
// - Enums throw on an unknown value unless the Swift type says otherwise.
// - Dates are `APIJSON.decoder()`'s: ISO 8601 with or without fractional seconds.
// Optional values come back as `undefined`, so `JSON.stringify` drops them as Swift's encoder does.

export class DecodeError extends Error {
    constructor(readonly path: string, reason: string) {
        super(`${path}: ${reason}`);
        this.name = "DecodeError";
    }
}

const fail = (path: string, reason: string): never => {
    throw new DecodeError(path, reason);
};

const ISO_8601 = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.(\d+))?(Z|[+-]\d{2}(?::?\d{2})?)$/;

/** `ISO8601DateFormatter` with `.withInternetDateTime`, with and without `.withFractionalSeconds`.
 *  Fractions keep milliseconds (truncated, as Apple's does); a day past the month's end rolls over,
 *  and 24:00 is the next midnight, as Apple's does. */
export function parseISO8601(value: string): Date | undefined {
    const m = ISO_8601.exec(value);
    if (!m) return undefined;
    const [year, month, day, hour, minute, second] = m.slice(1, 7).map(Number) as [number, number, number, number, number, number];
    if (month < 1 || month > 12 || day < 1 || day > 31 || hour > 24 || minute > 59 || second > 59) return undefined;
    const millis = m[7] ? Number(m[7].slice(0, 3).padEnd(3, "0")) : 0;
    const zone = m[8] as string;
    let offsetMinutes = 0;
    if (zone !== "Z") {
        const digits = zone.slice(1).replace(":", "");
        offsetMinutes = (zone[0] === "-" ? -1 : 1) * (Number(digits.slice(0, 2)) * 60 + Number(digits.slice(2) || "0"));
    }
    const date = new Date(0);
    date.setUTCFullYear(year, month - 1, day); // Date.UTC would read years below 100 as 19xx.
    date.setUTCHours(hour, minute - offsetMinutes, second, millis);
    return date;
}

type Read<T> = (value: unknown, path: string) => T;

export const readString: Read<string> = (v, p) => (typeof v === "string" ? v : fail(p, "expected a string"));
export const readInt: Read<number> = (v, p) =>
    typeof v === "number" && Number.isInteger(v) ? v : fail(p, "expected an integer");
export const readBool: Read<boolean> = (v, p) => (typeof v === "boolean" ? v : fail(p, "expected a boolean"));
export const readDate: Read<Date> = (v, p) => parseISO8601(readString(v, p)) ?? fail(p, "invalid ISO 8601 date");
export const readOneOf = <T extends string>(values: readonly T[]): Read<T> => (v, p) => {
    const s = readString(v, p);
    return (values as readonly string[]).includes(s) ? (s as T) : fail(p, `unknown value "${s}"`);
};
export const readArray = <T>(item: Read<T>): Read<T[]> => (v, p) =>
    Array.isArray(v) ? v.map((element, i) => item(element, `${p}[${i}]`)) : fail(p, "expected an array");

/** Reads one JSON object's keys with the rules above. */
export class Fields {
    private constructor(private readonly object: Record<string, unknown>, readonly path: string) {}

    static of(value: unknown, path = "$"): Fields {
        if (typeof value !== "object" || value === null || Array.isArray(value)) fail(path, "expected an object");
        return new Fields(value as Record<string, unknown>, path);
    }

    req<T>(key: string, read: Read<T>): T {
        const value = this.raw(key);
        return value === undefined || value === null ? fail(`${this.path}.${key}`, "missing") : read(value, `${this.path}.${key}`);
    }

    opt<T>(key: string, read: Read<T>): T | undefined {
        const value = this.raw(key);
        return value === undefined || value === null ? undefined : read(value, `${this.path}.${key}`);
    }

    string = (key: string) => this.req(key, readString);
    optString = (key: string) => this.opt(key, readString);
    int = (key: string) => this.req(key, readInt);
    optInt = (key: string) => this.opt(key, readInt);
    bool = (key: string) => this.req(key, readBool);
    optBool = (key: string) => this.opt(key, readBool);
    date = (key: string) => this.req(key, readDate);
    optDate = (key: string) => this.opt(key, readDate);

    private raw(key: string): unknown {
        return Object.prototype.hasOwnProperty.call(this.object, key) ? this.object[key] : undefined;
    }
}

/** A decoder for one type: takes parsed JSON, returns the value or throws `DecodeError`. */
export type Decoder<T> = (json: unknown, path?: string) => T;
