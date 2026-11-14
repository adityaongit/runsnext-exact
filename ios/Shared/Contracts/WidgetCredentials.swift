import Foundation
import CryptoKit

struct WidgetCredentials: Codable {
    let token: String
    let apiOrigin: URL
    var fingerprint: String { SHA256.hash(data: Data(token.utf8)).map { String(format: "%02x", $0) }.joined() }
}

