import Foundation

enum WidgetFetcher {
    // The extension receives only a revocable summary-reading token, never an account session.
    static func fetch() async -> WidgetSnapshot? {
        guard let credentials = WidgetCredentialStore.read(), credentials.apiOrigin.scheme == "https" else { return nil }
        var request = URLRequest(url: credentials.apiOrigin.appendingPathComponent("v1/widgets/summary"))
        request.setValue("Bearer \(credentials.token)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard WidgetCredentialStore.read()?.token == credentials.token else { return nil }
            guard let response = response as? HTTPURLResponse else { return nil }
            if response.statusCode == 401 || response.statusCode == 403 {
                WidgetCredentialStore.clear()
                SharedSnapshots.clear()
                return .empty
            }
            guard response.statusCode == 200 else { return nil }
            let payload = try APIJSON.decoder().decode(RepositoriesResponse.self, from: data)
            let snapshot = WidgetSnapshot(repositories: payload, credentialFingerprint: credentials.fingerprint)
            // A sign out may have happened while the request was in flight.
            guard WidgetCredentialStore.read()?.token == credentials.token else { return nil }
            SharedSnapshots.save(snapshot)
            return snapshot
        } catch { return nil }
    }
}

