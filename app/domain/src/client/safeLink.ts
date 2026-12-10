// SafeLink.swift: which links the app opens, and the runsnext://build?id= deep link.
// Swift returns `URL`; these return the checked string.

const AUTHORITY = /^([A-Za-z][A-Za-z0-9+.-]*):\/\/([^/?#]*)([^?#]*)(?:\?([^#]*))?/;

/** The host of an authority: no user info, no port; undefined when the port is not a number. */
function host(authority: string): string | undefined {
    const afterUser = authority.slice(authority.lastIndexOf("@") + 1);
    const bracketEnd = afterUser.startsWith("[") ? afterUser.indexOf("]") + 1 : 0;
    const colon = afterUser.indexOf(":", bracketEnd);
    const name = colon < 0 ? afterUser : afterUser.slice(0, colon);
    if (colon >= 0 && !/^[0-9]*$/.test(afterUser.slice(colon + 1))) return undefined;
    return name;
}

function decode(component: string): string | undefined {
    try {
        return decodeURIComponent(component);
    } catch {
        return undefined;
    }
}

// URLComponents' query encoding: urlQueryAllowed less `&` and `=`.
const QUERY_ALLOWED = /[A-Za-z0-9\-._~!$'()*+,;:@/?]/;

export const SafeLink = {
    /** An https link with a host, or undefined. Links the server sends are checked before opening. */
    web(text: string | null | undefined): string | undefined {
        if (text == null) return undefined;
        const match = AUTHORITY.exec(text);
        if (!match || (match[1] as string).toLowerCase() !== "https") return undefined;
        const name = host(match[2] as string);
        return name && !/\s/.test(name) ? text : undefined;
    },

    /** The build id in `runsnext://build?id=…`; undefined for any other scheme or host. */
    buildID(url: string): string | undefined {
        const match = AUTHORITY.exec(url);
        if (!match || (match[1] as string).toLowerCase() !== "runsnext" || host(match[2] as string) !== "build") return undefined;
        for (const item of (match[4] ?? "").split("&")) {
            const equals = item.indexOf("=");
            if (decode(equals < 0 ? item : item.slice(0, equals)) !== "id") continue;
            return equals < 0 ? undefined : decode(item.slice(equals + 1));
        }
        return undefined;
    },

    build(id: string): string {
        let query = "";
        for (const ch of id) {
            if (QUERY_ALLOWED.test(ch)) query += ch;
            else if (ch.charCodeAt(0) < 0x80) query += "%" + ch.charCodeAt(0).toString(16).toUpperCase().padStart(2, "0");
            else query += encodeURIComponent(ch);
        }
        return `runsnext://build?id=${query}`;
    },
};
