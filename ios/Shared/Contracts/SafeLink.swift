import Foundation

enum SafeLink {
    static func web(_ string: String?) -> URL? {
        guard let string, let url = URL(string: string), url.scheme?.lowercased() == "https", url.host != nil else { return nil }
        return url
    }
    static func buildID(_ url: URL) -> String? {
        guard url.scheme == "buildnotifier", url.host == "build" else { return nil }
        return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "id" }?.value
    }
    static func build(_ id: String) -> URL {
        var components = URLComponents()
        components.scheme = "buildnotifier"
        components.host = "build"
        components.queryItems = [.init(name: "id", value: id)]
        return components.url!
    }
}
