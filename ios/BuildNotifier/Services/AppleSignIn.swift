import AuthenticationServices
import CryptoKit
import Foundation
import Security

struct AppleSignInNonce {
    let raw: String
    var hashed: String { SHA256.hash(data: Data(raw.utf8)).map { String(format: "%02x", $0) }.joined() }

    init() throws {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            throw APIError(code: "nonce", message: "Could not start secure sign in. Please try again.", status: 0)
        }
        raw = bytes.map { String(format: "%02x", $0) }.joined()
    }
}

@MainActor
final class OAuthSession: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?
    private var anchor: ASPresentationAnchor?

    func connect(url: URL) async throws {
        guard url.scheme == "https" else { throw URLError(.badURL) }
        guard let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .flatMap(\.windows).first(where: \.isKeyWindow) else {
            throw APIError(code: "window", message: "Open the app before connecting your account.", status: 0)
        }
        anchor = window
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: "buildnotifier") { callbackURL, error in
                if let error { continuation.resume(throwing: error); return }
                guard let callbackURL, callbackURL.host == "oauth", callbackURL.path == "/complete" else {
                    continuation.resume(throwing: URLError(.badServerResponse)); return
                }
                let query = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
                if query.contains(where: { $0.name == "error" }) {
                    continuation.resume(throwing: APIError(code: "oauth", message: "Vercel could not be connected. Please try again.", status: 0))
                } else { continuation.resume() }
            }
            session.presentationContextProvider = self
            self.session = session
            if !session.start() { continuation.resume(throwing: URLError(.cannotConnectToHost)) }
        }
        session = nil
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        // connect(url:) captures the presenting window before starting authentication.
        anchor!
    }
}
