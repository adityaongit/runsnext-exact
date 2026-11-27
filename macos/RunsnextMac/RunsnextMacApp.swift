import AppKit
import RunsnextClient
import SwiftUI
import UserNotifications

@main
struct RunsnextMacApp {
    @MainActor
    static func main() {
        let application = NSApplication.shared
        let delegate = MacApplication()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { application.run() }
    }
}

@MainActor
final class MacApplication: NSObject, NSApplicationDelegate, NSWindowDelegate, NSPopoverDelegate, UNUserNotificationCenterDelegate {
    private let store = MacStore()
    private let notifications = MacNotifications()
    private let popover = NSPopover()
    private var item: NSStatusItem?
    private var workspaceWindow: NSWindow?
    private var popoverOpen = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "bolt.horizontal.circle",
                                           accessibilityDescription: "runsnext")
        statusItem.button?.toolTip = "runsnext"
        statusItem.button?.image?.isTemplate = true
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePopover(_:))
        item = statusItem
        installMenus()

        popover.behavior = .transient
        popover.animates = false
        popover.delegate = self
        store.accountDidLoad = { [weak self] in
            guard let self else { return }
            Task { await self.notifications.inspect(store: self.store) }
        }
        store.presentationDidChange = { [weak self] presentation in
            self?.updateStatusItem(for: presentation)
        }
        store.restoreSession()
    }

    private func updateStatusItem(for presentation: WorkspacePresentation) {
        guard let button = item?.button else { return }
        if presentation.hasPendingApproval {
            let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
                .applying(NSImage.SymbolConfiguration(hierarchicalColor: .systemOrange))
            let image = NSImage(systemSymbolName: "pause.circle.fill", accessibilityDescription: "Approval pending")?
                .withSymbolConfiguration(config)
            image?.isTemplate = false
            button.image = image
            button.toolTip = "runsnext — Approval pending"
        } else if presentation.hasActiveBuilds {
            let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
            let image = NSImage(systemSymbolName: "arrow.triangle.2.circlepath", accessibilityDescription: "Builds running")?
                .withSymbolConfiguration(config)
            image?.isTemplate = true
            button.image = image
            button.toolTip = "runsnext — Builds running"
        } else {
            let image = NSImage(systemSymbolName: "bolt.horizontal.circle", accessibilityDescription: "runsnext")
            image?.isTemplate = true
            button.image = image
            button.toolTip = "runsnext"
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openWorkspace()
        return false
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if let buildID = urls.compactMap(SafeLink.buildID).first { openWorkspace(buildID: buildID) }
    }

    func applicationDidHide(_ notification: Notification) {
        syncVisibility()
    }

    func applicationDidUnhide(_ notification: Notification) {
        syncVisibility()
    }

    @objc private func togglePopover(_ sender: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(sender)
        } else {
            if popover.contentViewController == nil {
                popover.contentViewController = NSHostingController(rootView: MacPopoverView(
                    store: store,
                    openWorkspace: { [weak self] in self?.openWorkspace() },
                    openBuild: { [weak self] id in self?.openWorkspace(buildID: id) }
                ))
            }
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        }
    }

    func popoverDidShow(_ notification: Notification) {
        popoverOpen = true
        syncVisibility()
    }

    func popoverWillClose(_ notification: Notification) {
        popoverOpen = false
        syncVisibility()
    }

    func popoverDidClose(_ notification: Notification) {
        popover.contentViewController = nil
    }

    func windowDidChangeOcclusionState(_ notification: Notification) { syncVisibility() }
    func windowDidMiniaturize(_ notification: Notification) { syncVisibility() }
    func windowDidDeminiaturize(_ notification: Notification) { syncVisibility() }

    func windowWillClose(_ notification: Notification) {
        workspaceWindow = nil
        NSApp.setActivationPolicy(.accessory)
        syncVisibility()
    }

    private func openWorkspace(buildID: String? = nil) {
        if let buildID { store.openBuild(buildID) }
        NSApp.setActivationPolicy(.regular)
        if let workspaceWindow {
            if workspaceWindow.isMiniaturized { workspaceWindow.deminiaturize(nil) }
            workspaceWindow.makeKeyAndOrderFront(nil)
        } else {
            let view = MacWorkspaceView(store: store, notifications: notifications)
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "runsnext"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.minSize = NSSize(width: 660, height: 480)
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 860, height: 620))
            window.setFrameAutosaveName("runsnext-workspace")
            window.delegate = self
            workspaceWindow = window
            window.makeKeyAndOrderFront(nil)
        }
        popover.performClose(nil)
        NSApp.activate()
        syncVisibility()
    }

    @objc private func showWorkspace() { openWorkspace() }

    @objc private func showSettings() {
        store.section = .settings
        openWorkspace()
    }

    private func installMenus() {
        let mainMenu = NSMenu()
        let applicationItem = NSMenuItem()
        let applicationMenu = NSMenu(title: "runsnext")
        let open = applicationMenu.addItem(withTitle: "Open Workspace", action: #selector(showWorkspace), keyEquivalent: "o")
        open.target = self
        let settings = applicationMenu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        applicationMenu.addItem(.separator())
        applicationMenu.addItem(withTitle: "Hide runsnext", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        applicationMenu.addItem(withTitle: "Quit runsnext", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        applicationItem.submenu = applicationMenu
        mainMenu.addItem(applicationItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        mainMenu.addItem(editItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)
        NSApp.windowsMenu = windowMenu
        NSApp.mainMenu = mainMenu
    }

    private func syncVisibility() {
        let windowVisible = workspaceWindow.map {
            $0.isVisible && !$0.isMiniaturized && $0.occlusionState.contains(.visible)
        } ?? false
        store.updateVisibility(windowVisible: windowVisible, popoverVisible: popoverOpen)
    }

    func application(_ application: NSApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Task { await notifications.receivedToken(deviceToken, store: store) }
    }

    func application(_ application: NSApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        notifications.registrationFailed()
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                             willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        if let id = notification.request.content.userInfo["buildId"] as? String {
            await store.receivedPush(for: id)
        }
        return [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                             didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              let id = response.notification.request.content.userInfo["buildId"] as? String else { return }
        await openWorkspace(buildID: id)
    }
}
