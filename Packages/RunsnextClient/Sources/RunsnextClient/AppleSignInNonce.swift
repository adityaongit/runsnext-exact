import CryptoKit
import Foundation
import Security

public struct AppleSignInNonce {
    public let raw: String
    public var hashed: String { SHA256.hash(data: Data(raw.utf8)).map { String(format: "%02x", $0) }.joined() }

    public init() throws {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            throw APIError(code: "nonce", message: "Could not start secure sign in. Please try again.", status: 0)
        }
        raw = bytes.map { String(format: "%02x", $0) }.joined()
    }
}
