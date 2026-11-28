import AppKit
import SwiftUI

/// How tall the menu is, the most it may be on the screen it opens on, and whether it is open.
/// The window knows these and the content reads them. The height survives a relaunch.
@Observable
@MainActor
final class MenuMetrics {
    static let leastHeight: CGFloat = 280
    private static let defaultHeight: CGFloat = 560
    private static let key = "menuPanelHeight"

    private(set) var ceiling: CGFloat = MenuMetrics.defaultHeight
    private(set) var height: CGFloat
    var isOpen = false

    /// Set by the window and called on every drag step, so the panel and its content change
    /// size in the same turn.
    @ObservationIgnored var resizeWindow: ((CGFloat) -> Void)?
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.double(forKey: Self.key)
        height = saved > 0 ? saved : Self.defaultHeight
    }

    /// Fits the chosen height to the room under the menu bar on the screen being opened on.
    func fit(within room: CGFloat) {
        ceiling = max(Self.leastHeight, room)
        height = min(height, ceiling)
    }

    func resize(to height: CGFloat) {
        self.height = min(max(Self.leastHeight, height), ceiling)
        resizeWindow?(self.height)
    }

    func save() {
        defaults.set(height, forKey: Self.key)
    }
}

extension EnvironmentValues {
    @Entry var isMenuOpen = true
}

/// The panel the menu bar icon opens. A borderless, non-activating window hung from the icon,
/// so it can be resized and takes key input without pulling another app's focus. The content
/// is built on open and dropped on close, so a closed menu renders and animates nothing.
@MainActor
final class MenuPanelController: NSObject {
    private let item: NSStatusItem
    private let panel = MenuPanel()
    private let metrics = MenuMetrics()
    private let content: (MenuMetrics) -> AnyView
    private let openChanged: (Bool) -> Void
    private var outsideClicks: Any?
    private var panelTop: CGFloat = 0

    private let gap: CGFloat = 6
    private let screenInset: CGFloat = 8

    var isOpen: Bool { panel.isVisible }

    init(item: NSStatusItem, content: @escaping (MenuMetrics) -> AnyView, openChanged: @escaping (Bool) -> Void) {
        self.item = item
        self.content = content
        self.openChanged = openChanged
        super.init()
        metrics.resizeWindow = { [weak self] height in
            guard let self, panel.isVisible else { return }
            panel.setGeometry(top: panelTop, height: height)
        }
    }

    func toggle() {
        if panel.isVisible { close() } else { open() }
    }

    func open() {
        guard !panel.isVisible, let button = item.button, let bar = button.window else { return }
        let visible = (bar.screen ?? NSScreen.main)?.visibleFrame
        let anchor = bar.convertToScreen(button.convert(button.bounds, to: nil))

        panelTop = anchor.minY - gap
        metrics.fit(within: panelTop - (visible?.minY ?? 0) - screenInset)
        metrics.isOpen = true
        panel.contentViewController = NSHostingController(rootView: content(metrics).environment(metrics))
        panel.fitContent()
        panel.setFrameOrigin(placement(under: anchor, within: visible))
        panel.makeKeyAndOrderFront(nil)
        button.isHighlighted = true
        watchOutsideClicks()
        openChanged(true)
    }

    func close() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        panel.contentViewController = nil
        metrics.isOpen = false
        item.button?.isHighlighted = false
        stopWatchingOutsideClicks()
        openChanged(false)
    }

    /// The panel window, for callers that place other windows beside it.
    var window: NSWindow? { panel.isVisible ? panel : nil }

    /// Hangs the panel from the icon's leading edge, the way macOS drops its own menus, and
    /// keeps it on screen.
    private func placement(under anchor: NSRect, within visible: NSRect?) -> NSPoint {
        let size = panel.frame.size
        var origin = NSPoint(x: anchor.minX, y: panelTop - size.height)
        guard let visible else { return origin }
        origin.x = min(max(visible.minX + screenInset, origin.x), visible.maxX - size.width - screenInset)
        origin.y = max(visible.minY + screenInset, origin.y)
        return origin
    }

    /// A global monitor only sees clicks routed to other apps, so this closes the panel on an
    /// outside click and leaves clicks on our own icon to `toggle`.
    private func watchOutsideClicks() {
        guard outsideClicks == nil else { return }
        outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
    }

    private func stopWatchingOutsideClicks() {
        guard let outsideClicks else { return }
        NSEvent.removeMonitor(outsideClicks)
        self.outsideClicks = nil
    }
}

/// Borderless, non-activating window for the menu content. The content paints its own glass,
/// so the window stays transparent.
private final class MenuPanel: NSPanel {
    init() {
        super.init(
            contentRect: NSRect(origin: .zero, size: NSSize(width: 100, height: 100)),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .popUpMenu
        isMovable = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .utilityWindow
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        setAccessibilityLabel("runsnext")
    }

    override var canBecomeKey: Bool { true }

    /// AppKit would otherwise pull the frame back onto the screen mid-drag, and the next drag
    /// step would measure a frame we did not ask for.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    func fitContent() {
        guard let view = contentViewController?.view else { return }
        let size = view.fittingSize
        guard size.width > 0, size.height > 0 else { return }
        setContentSize(size)
    }

    /// One call, so the panel never renders a frame where it has resized but not yet moved.
    func setGeometry(top: CGFloat, height: CGFloat) {
        setFrame(NSRect(x: frame.minX, y: top - height, width: frame.width, height: height), display: true)
    }
}

/// Drag the bottom edge to set how tall the menu is. The panel hangs from the menu bar, so
/// dragging down grows it and its top edge stays under the icon.
struct MenuResizeHandle: View {
    @Environment(MenuMetrics.self) private var metrics
    @State private var startHeight: CGFloat?
    @State private var isHovered = false

    var body: some View {
        Capsule()
            .fill(isActive ? AppChrome.textMuted : AppChrome.border)
            .frame(width: 34, height: 4)
            .frame(maxWidth: .infinity)
            .padding(.top, 2)
            .padding(.bottom, 5)
            .contentShape(Rectangle())
            .onHover { isHovered = $0 }
            .cursor(.resizeUpDown)
            .gesture(
                // Measured against the window, whose top edge is pinned. In the handle's own
                // space the handle moves with the drag and the resize stutters.
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { drag in
                        let start = startHeight ?? metrics.height
                        startHeight = start
                        metrics.resize(to: start + drag.translation.height)
                    }
                    .onEnded { _ in
                        startHeight = nil
                        metrics.save()
                    }
            )
            .animation(Motion.hover, value: isActive)
            .help("Drag to resize")
            .accessibilityHidden(true)
    }

    private var isActive: Bool { isHovered || startHeight != nil }
}
