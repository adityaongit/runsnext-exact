import Foundation

struct AppConfiguration {
    let baseURL: URL?
    let privacyURL: URL?
    let supportURL: URL?
    let pushEnvironment: String
    let isDemo: Bool
    var vercelOAuthEnabled: Bool = false

    static var current: AppConfiguration {
        #if DEBUG
        let demo = ProcessInfo.processInfo.arguments.contains("--demo")
        #else
        let demo = false
        #endif
        let bundle = Bundle.main
        return AppConfiguration(
            baseURL: SafeLink.web(bundle.object(forInfoDictionaryKey: "BNAPIBaseURL") as? String),
            privacyURL: SafeLink.web(bundle.object(forInfoDictionaryKey: "BNPrivacyURL") as? String),
            supportURL: SafeLink.web(bundle.object(forInfoDictionaryKey: "BNSupportURL") as? String),
            pushEnvironment: bundle.object(forInfoDictionaryKey: "BNPushEnvironment") as? String == "production" ? "production" : "sandbox",
            isDemo: demo,
            vercelOAuthEnabled: bundle.object(forInfoDictionaryKey: "BNVercelOAuthEnabled") as? Bool ?? false
        )
    }
}
