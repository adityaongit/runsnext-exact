// SessionIdentity.swift. The access token's subject only namespaces local preferences. It is not
// proof of identity and must never authorize requests or expose protected data.
import type { SessionTokens } from "./api.ts";

const ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/** Strict base64 to a byte string, like `Data(base64Encoded:)`; undefined when malformed. */
function base64Bytes(text: string): string | undefined {
    if (text.length % 4 !== 0 || !/^[A-Za-z0-9+/]*={0,2}$/.test(text)) return undefined;
    let bytes = "";
    for (let i = 0; i < text.length; i += 4) {
        const n = [0, 1, 2, 3].map((j) => ALPHABET.indexOf(text.charAt(i + j)));
        const bits = ((n[0] as number) << 18) | ((n[1] as number) << 12) | (Math.max(0, n[2] as number) << 6) | Math.max(0, n[3] as number);
        bytes += String.fromCharCode((bits >> 16) & 255);
        if ((n[2] as number) >= 0) bytes += String.fromCharCode((bits >> 8) & 255);
        if ((n[3] as number) >= 0) bytes += String.fromCharCode(bits & 255);
    }
    return bytes;
}

/** The lowercased UUID in the access token's `sub` claim, or undefined. */
export function accountIDForLocalPreferences(tokens: SessionTokens): string | undefined {
    const segments = tokens.accessToken.split(".");
    if (segments.length !== 3) return undefined;
    let payload = (segments[1] as string).replace(/-/g, "+").replace(/_/g, "/");
    payload += "=".repeat((4 - (payload.length % 4)) % 4);
    const bytes = base64Bytes(payload);
    if (bytes === undefined) return undefined;
    try {
        // Bytes read as Latin-1 keep JSON's structure; `sub` is ASCII when it is a UUID.
        const claims: unknown = JSON.parse(bytes);
        const subject = typeof claims === "object" && claims !== null && !Array.isArray(claims) ? (claims as Record<string, unknown>).sub : undefined;
        return typeof subject === "string" && UUID.test(subject) ? subject.toLowerCase() : undefined;
    } catch {
        return undefined;
    }
}
