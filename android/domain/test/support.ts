// Test helpers: the shared contract fixtures and Swift's `Date(timeIntervalSince1970:)`.
import { readFileSync } from "node:fs";

export const fixture = (name: string): unknown =>
    JSON.parse(readFileSync(new URL(`../../../contracts/examples/${name}.json`, import.meta.url), "utf8"));

export const at = (seconds: number) => new Date(seconds * 1000);
