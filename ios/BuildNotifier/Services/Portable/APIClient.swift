import Foundation

struct AccountSession: Equatable {
    let id: UUID
    let accountID: String?
}

actor APIClient {
    private let baseURL: URL?
    private let session: URLSession
    private let vault: any SessionStorage
    private var tokens: SessionTokens?
    private var refreshTask: Task<SessionTokens, Error>?
    private var sessionEpoch = UUID()
    private var sessionInvalidated: (@MainActor @Sendable (UUID) -> Void)?

    init(baseURL: URL?, session: URLSession = .shared, vault: any SessionStorage = SessionVault()) {
        self.baseURL = baseURL
        self.session = session
        self.vault = vault
    }

    func restore() throws -> Bool {
        tokens = try vault.read()
        return tokens != nil
    }

    func signIn(identityToken: String, nonce: String, authorizationCode: String) async throws {
        let credentials: SessionTokens = try await send("/v1/auth/apple", method: "POST", body: ["identityToken": identityToken, "nonce": nonce, "authorizationCode": authorizationCode], authenticated: false)
        sessionEpoch = UUID()
        refreshTask?.cancel()
        refreshTask = nil
        try vault.save(credentials)
        tokens = credentials
    }

    func logout() async throws {
        if let tokens {
            let _: EmptyResponse = try await send("/v1/auth/logout", method: "POST", body: ["refreshToken": tokens.refreshToken])
        }
        try clearSession()
    }

    func clearSession() throws {
        sessionEpoch = UUID()
        refreshTask?.cancel()
        refreshTask = nil
        tokens = nil
        try vault.clear()
    }

    func currentSession() -> AccountSession? {
        tokens.map { AccountSession(id: sessionEpoch, accountID: $0.accountIDForLocalPreferences) }
    }

    func setSessionInvalidationHandler(_ handler: @escaping @MainActor @Sendable (UUID) -> Void) {
        sessionInvalidated = handler
    }

    func get<T: Decodable>(_ path: String) async throws -> T {
        try await send(path)
    }

    func mutate<T: Decodable>(_ path: String, method: String = "POST", body: [String: Any] = [:], idempotencyKey: String? = nil) async throws -> T {
        try await send(path, method: method, body: body, idempotencyKey: idempotencyKey)
    }

    private func send<T: Decodable>(_ path: String, method: String = "GET", body: [String: Any]? = nil,
                                     authenticated: Bool = true, idempotencyKey: String? = nil, retry: Bool = true) async throws -> T {
        try Task.checkCancellation()
        guard let baseURL, var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw APIError(code: "configuration", message: "Set BN_API_BASE_URL in the iOS build configuration to connect this app to your server.", status: 0)
        }
        guard let pathComponents = URLComponents(string: path) else { throw URLError(.badURL) }
        components.percentEncodedPath = baseURL.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).isEmpty ? pathComponents.percentEncodedPath : baseURL.path + pathComponents.percentEncodedPath
        components.percentEncodedQuery = pathComponents.percentEncodedQuery
        guard let url = components.url else { throw URLError(.badURL) }
        let epoch = sessionEpoch
        let requestToken = tokens?.accessToken
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if authenticated {
            guard let tokens else { throw APIError(code: "unauthenticated", message: "Sign in again to continue.", status: 401) }
            request.setValue("Bearer \(tokens.accessToken)", forHTTPHeaderField: "Authorization")
        }
        if let idempotencyKey { request.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key") }
        let (data, response) = try await session.data(for: request)
        try Task.checkCancellation()
        if authenticated, epoch != sessionEpoch { throw CancellationError() }
        guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if response.statusCode == 401, authenticated, retry, tokens != nil {
            if tokens?.accessToken == requestToken { _ = try await refresh() }
            guard epoch == sessionEpoch else { throw CancellationError() }
            return try await send(path, method: method, body: body, authenticated: authenticated, idempotencyKey: idempotencyKey, retry: false)
        }
        if response.statusCode == 401, authenticated { await rejectSession(expectedEpoch: epoch) }
        guard (200..<300).contains(response.statusCode) else {
            let envelope = try? APIJSON.decoder().decode(ErrorEnvelope.self, from: data)
            throw APIError(code: envelope?.error.code ?? "http_\(response.statusCode)",
                           message: envelope?.error.message ?? "The server could not complete the request. Try again.", status: response.statusCode)
        }
        return try APIJSON.decoder().decode(T.self, from: data.isEmpty ? Data("{}".utf8) : data)
    }

    private func refresh() async throws -> SessionTokens {
        if let refreshTask { return try await refreshTask.value }
        guard let current = tokens else { throw APIError(code: "unauthenticated", message: "Sign in again to continue.", status: 401) }
        let epoch = sessionEpoch
        let task = Task<SessionTokens, Error> {
            let result: SessionTokens = try await self.send("/v1/auth/refresh", method: "POST", body: ["refreshToken": current.refreshToken], authenticated: false, retry: false)
            guard self.sessionEpoch == epoch else { throw CancellationError() }
            try self.vault.save(result)
            self.tokens = result
            return result
        }
        refreshTask = task
        do {
            let result = try await task.value
            guard sessionEpoch == epoch else { throw CancellationError() }
            tokens = result
            refreshTask = nil
            return result
        } catch {
            guard sessionEpoch == epoch else { throw CancellationError() }
            refreshTask = nil
            if (error as? APIError)?.requiresSignIn == true { await rejectSession(expectedEpoch: epoch) }
            throw error
        }
    }

    private func rejectSession(expectedEpoch: UUID) async {
        guard sessionEpoch == expectedEpoch, tokens != nil else { return }
        try? clearSession()
        await sessionInvalidated?(expectedEpoch)
    }

    static func component(_ id: String) -> String {
        id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? id
    }
}
