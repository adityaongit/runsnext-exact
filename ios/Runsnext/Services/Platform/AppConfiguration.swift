import RunsnextClient
import Foundation

struct AppConfiguration {
    let baseURL: URL?
    let privacyURL: URL?
    let supportURL: URL?
    let pushEnvironment: String
    let isDemo: Bool
    var vercelOAuthEnabled: Bool = false
    var screenshotScreen: String? = nil
    var screenshotAppearance: String? = nil
    #if DEBUG
    var demoDataScenario: DemoDataScenario = .demo
    var showsDemoControls = false
    #endif

    static var current: AppConfiguration {
        let bundle = Bundle.main
        var configuration = AppConfiguration(
            baseURL: SafeLink.web(bundle.object(forInfoDictionaryKey: "RunsnextAPIBaseURL") as? String),
            privacyURL: SafeLink.web(bundle.object(forInfoDictionaryKey: "RunsnextPrivacyURL") as? String),
            supportURL: SafeLink.web(bundle.object(forInfoDictionaryKey: "RunsnextSupportURL") as? String),
            pushEnvironment: bundle.object(forInfoDictionaryKey: "RunsnextPushEnvironment") as? String == "production" ? "production" : "sandbox",
            isDemo: demoEnabled,
            vercelOAuthEnabled: bundle.object(forInfoDictionaryKey: "RunsnextVercelOAuthEnabled") as? Bool ?? false
        )
        #if DEBUG
        if configuration.isDemo {
            configuration.screenshotScreen = argument(after: "--screenshot-screen")
            configuration.screenshotAppearance = argument(after: "--screenshot-appearance")
            configuration.showsDemoControls = ProcessInfo.processInfo.arguments.contains("--demo-controls")
            if let scenario = argument(after: "--demo-data").flatMap(DemoDataScenario.init(argument:)) {
                configuration.demoDataScenario = scenario
            } else if configuration.showsDemoControls,
                      let saved = UserDefaults.standard.string(forKey: DemoDataScenario.preferenceKey),
                      let scenario = DemoDataScenario(rawValue: saved) {
                configuration.demoDataScenario = scenario
            }
        }
        #endif
        return configuration
    }

    private static var demoEnabled: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("--demo")
        #else
        false
        #endif
    }

    #if DEBUG
    private static func argument(after name: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: name), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }
    #endif
}
