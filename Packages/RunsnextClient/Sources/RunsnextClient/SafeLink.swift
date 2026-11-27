import Foundation

public enum SafeLink {
    public static func web(_ string: String?) -> URL? {
        guard let string, let url = URL(string: string), url.scheme?.lowercased() == "https", url.host != nil else { return nil }
        return url
    }
    public static func buildID(_ url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), (scheme == "runsnext" || scheme == "buildnotifier"), url.host == "build" else { return nil }
        return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "id" }?.value
    }
    public static func build(_ id: String) -> URL {
        var components = URLComponents()
        components.scheme = "runsnext"
        components.host = "build"
        components.queryItems = [.init(name: "id", value: id)]
        return components.url!
    }
}
