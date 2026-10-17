import SwiftUI
import UserNotifications

extension Notification.Name {
    static let buildNotificationOpened = Notification.Name("buildNotificationOpened")
    static let pushTokenChanged = Notification.Name("pushTokenChanged")
    static let pushRegistrationFailed = Notification.Name("pushRegistrationFailed")
    static let remoteBuildUpdated = Notification.Name("remoteBuildUpdated")
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        application.registerForRemoteNotifications()
        return true
    }
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        UserDefaults.standard.set(deviceToken.map { String(format: "%02x", $0) }.joined(), forKey: "apnsToken")
        NotificationCenter.default.post(name: .pushTokenChanged, object: nil)
    }
    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        NotificationCenter.default.post(name: .pushRegistrationFailed, object: error)
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let id = response.notification.request.content.userInfo["buildId"] as? String else { return }
        await MainActor.run {
            UserDefaults.standard.set(id, forKey: "pendingBuildID")
            NotificationCenter.default.post(name: .buildNotificationOpened, object: id)
        }
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        await MainActor.run { NotificationCenter.default.post(name: .remoteBuildUpdated, object: nil) }
        return [.banner, .sound]
    }
}

@main
struct BuildNotifierApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var store = AppStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .task {
                    if let id = UserDefaults.standard.string(forKey: "pendingBuildID") {
                        store.pendingBuildID = id
                        UserDefaults.standard.removeObject(forKey: "pendingBuildID")
                    }
                    await store.start()
                }
                .task(id: scenePhase) {
                    guard scenePhase == .active else { return }
                    while !Task.isCancelled {
                        do { try await Task.sleep(for: .seconds(60)) } catch { return }
                        await store.refresh()
                    }
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        Task { await store.refreshNotificationStatus(); await store.refresh(); await store.registerDeviceIfAvailable(); if WidgetCredentialStore.read() == nil { await store.registerWidget() }; store.liveActivities.resume() }
                    }
                }
                .onOpenURL { url in
                    if let id = SafeLink.buildID(url) { store.route(buildID: id) }
                }
                .onReceive(NotificationCenter.default.publisher(for: .buildNotificationOpened)) { notification in
                    if let id = notification.object as? String {
                        UserDefaults.standard.removeObject(forKey: "pendingBuildID")
                        store.route(buildID: id)
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: .pushTokenChanged)) { _ in
                    Task { await store.registerDeviceIfAvailable() }
                }
                .onReceive(NotificationCenter.default.publisher(for: .pushRegistrationFailed)) { notification in
                    if let error = notification.object as? Error { store.notificationRegistrationFailed(error) }
                }
                .onReceive(NotificationCenter.default.publisher(for: .remoteBuildUpdated)) { _ in
                    Task { await store.refresh() }
                }
        }
    }
}
