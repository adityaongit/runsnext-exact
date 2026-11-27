import Foundation
import Sentry

/// Crash and error reports for the iPhone and Mac apps, sent to Sentry.
///
/// Release builds only. Reports carry no account identity: no user, IP address, request
/// bodies, URLs, screenshots or view hierarchy. Hang detection, tracing and network
/// instrumentation stay off, so an idle app does no background work for reporting.
enum CrashReporting {
    static func start(bundle: Bundle = .main) {
        #if DEBUG
        guard ProcessInfo.processInfo.environment["RUNSNEXT_SENTRY_DEBUG"] == "1" else { return }
        #endif
        guard let dsn = bundle.object(forInfoDictionaryKey: "SentryDSN") as? String,
              dsn.hasPrefix("https://") else { return }
        SentrySDK.start { options in
            options.dsn = dsn
            #if DEBUG
            options.environment = "development"
            options.debug = true
            #else
            options.environment = "production"
            #endif
            options.sendDefaultPii = false
            options.tracesSampleRate = 0
            options.enableAppHangTracking = false
            options.enableAutoPerformanceTracing = false
            options.enableNetworkTracking = false
            options.enableNetworkBreadcrumbs = false
            options.enableCaptureFailedRequests = false
            #if os(iOS)
            options.attachScreenshot = false
            options.attachViewHierarchy = false
            #endif
            options.beforeSend = { event in
                event.user = nil
                event.request = nil
                return event
            }
        }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--sentry-test") {
            SentrySDK.capture(message: "runsnext Sentry test event")
        }
        #endif
    }
}
