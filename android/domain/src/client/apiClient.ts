// The pure parts of APIClient.swift: how a failed response becomes an APIError, and path escaping.
// The transport itself (session refresh, retries) belongs to the app's data layer.
import { APIError, decodeErrorEnvelope } from "./api.ts";
import { RunCopy } from "./runCopy.ts";
import { parseInt10, trimWhitespaces } from "../text.ts";

/** A non-2xx response as the error the person sees: the server's words, else the shared fallback. */
export function apiErrorFromResponse(status: number, body: string, retryAfterHeader?: string | null): APIError {
    let envelope: { error: { code: string; message: string } } | undefined;
    try {
        envelope = decodeErrorEnvelope(JSON.parse(body));
    } catch {
        envelope = undefined;
    }
    const fallback = status === 429 ? RunCopy.rateLimited : "The server could not complete the request. Try again.";
    const retryAfter = retryAfterHeader == null ? undefined : parseInt10(trimWhitespaces(retryAfterHeader));
    return new APIError(envelope?.error.code ?? `http_${status}`, envelope?.error.message ?? fallback, status, retryAfter);
}

/** `APIClient.component`: an id escaped for a path segment; everything but ASCII letters and digits is encoded. */
export function pathComponent(id: string): string {
    let out = "";
    for (const ch of id) {
        if (/[A-Za-z0-9]/.test(ch)) out += ch;
        else if (ch.charCodeAt(0) < 0x80) out += "%" + ch.charCodeAt(0).toString(16).toUpperCase().padStart(2, "0");
        else out += encodeURIComponent(ch);
    }
    return out;
}
