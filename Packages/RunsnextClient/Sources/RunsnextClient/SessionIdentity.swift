import Foundation

// The access-token subject is used only to namespace local preferences. It is not
// proof of identity and must never authorize requests or expose protected data.
extension SessionTokens {
    public var accountIDForLocalPreferences: String? {
        let segments = accessToken.split(separator: ".", omittingEmptySubsequences: false)
        guard segments.count == 3 else { return nil }
        var payload = String(segments[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        payload += String(repeating: "=", count: (4 - payload.count % 4) % 4)
        guard let data = Data(base64Encoded: payload),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let subject = object["sub"] as? String,
              let id = UUID(uuidString: subject) else { return nil }
        return id.uuidString.lowercased()
    }
}

