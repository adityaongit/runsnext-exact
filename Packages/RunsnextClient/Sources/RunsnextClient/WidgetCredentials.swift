import Foundation
import CryptoKit

public struct WidgetCredentials: Codable {
    public let token: String
    public let apiOrigin: URL
    public var fingerprint: String { SHA256.hash(data: Data(token.utf8)).map { String(format: "%02x", $0) }.joined() }

    public init(token: String, apiOrigin: URL) {
        self.token = token
        self.apiOrigin = apiOrigin
    }
}
