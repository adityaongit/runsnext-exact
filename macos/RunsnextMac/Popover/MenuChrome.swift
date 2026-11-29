import AppKit
import RunsnextClient
import RunsnextCore
import RunsnextDesign
import SwiftUI

/// Surfaces, radii and named styles for the menu bar panel, ported from build-notifier. Status,
/// accent and environment colors come from `Palette`, which the iPhone app shares.
enum AppChrome {
    private static func dynamicColor(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let bestAppearance = appearance.bestMatch(from: [.darkAqua, .aqua])
            return bestAppearance == .darkAqua ? dark : light
        })
    }

    static let window = dynamicColor(
        light: NSColor(calibratedWhite: 0.965, alpha: 1),
        dark: NSColor(calibratedWhite: 0.118, alpha: 1)
    )

    static let surface = dynamicColor(
        light: NSColor(calibratedWhite: 0.995, alpha: 1),
        dark: NSColor(calibratedWhite: 0.155, alpha: 1)
    )

    static let surfaceMuted = dynamicColor(
        light: NSColor(calibratedWhite: 0.972, alpha: 1),
        dark: NSColor(calibratedWhite: 0.182, alpha: 1)
    )

    static let border = dynamicColor(
        light: NSColor(calibratedWhite: 0.86, alpha: 1),
        dark: NSColor(calibratedWhite: 0.28, alpha: 1)
    )

    static let separator = dynamicColor(
        light: NSColor(calibratedWhite: 0.0, alpha: 0.07),
        dark: NSColor(calibratedWhite: 1.0, alpha: 0.09)
    )

    /// Hairline for the outer edge of translucent surfaces. Kept lighter than
    /// `border` so glass reads as a single crisp edge, not a stacked frame.
    static let glassStroke = dynamicColor(
        light: NSColor(calibratedWhite: 1.0, alpha: 0.5),
        dark: NSColor(calibratedWhite: 1.0, alpha: 0.12)
    )

    /// Calm translucent fill for grouped cards layered over a glass surface.
    /// Legible without going fully opaque.
    static let glassPanel = dynamicColor(
        light: NSColor(calibratedWhite: 1.0, alpha: 0.5),
        dark: NSColor(calibratedWhite: 1.0, alpha: 0.045)
    )

    static var text: Color { Palette.text }

    /// A defined weight between `text` and `textMuted` for supporting text (commit
    /// authors). A solid token rather than `text.opacity(...)` so it keeps its
    /// vibrancy over the translucent popover instead of thinning out.
    static var textSecondary: Color { Palette.textSecondary }

    static var textMuted: Color { Palette.textMuted }

    static var accent: Color { Palette.accent }

    static var accentSoft: Color { Palette.accentSoft }

    static let hover = dynamicColor(
        light: NSColor(calibratedWhite: 0.0, alpha: 0.03),
        dark: NSColor(calibratedWhite: 1.0, alpha: 0.05)
    )

    static let rowHover = dynamicColor(
        light: NSColor(calibratedWhite: 0.0, alpha: 0.05),
        dark: NSColor(calibratedWhite: 1.0, alpha: 0.07)
    )

    static let focus = dynamicColor(
        light: NSColor(calibratedRed: 0.0, green: 0.48, blue: 1.0, alpha: 0.30),
        dark: NSColor(calibratedRed: 0.30, green: 0.62, blue: 1.0, alpha: 0.50)
    )

    static var warning: Color { Palette.warning }

    static var danger: Color { Palette.danger }

    static var success: Color { Palette.success }

    static var successSoft: Color { Palette.successSoft }

    /// Reserved for the devnet-deploy signal. Violet so it never reads as the blue PR
    /// pill or the green build status.
    static var deploy: Color { Palette.devnet }

    /// Soft fill paired with `deploy`, reserved for a deployed-row highlight background.
    static let deploySoft = dynamicColor(
        light: NSColor(calibratedRed: 0.42, green: 0.30, blue: 1.0, alpha: 0.12),
        dark: NSColor(calibratedRed: 0.61, green: 0.53, blue: 1.0, alpha: 0.18)
    )

    /// The sigma-deploy signal. Teal so it reads as its own environment, distinct from the
    /// violet devnet badge, the blue PR pill, and the green build status.
    static var sigmaDeploy: Color { Palette.sigma }

    /// Fills behind white button text. Darker than `accent` and `danger` so the label keeps
    /// at least 4.5:1 contrast in both appearances.
    static var accentFill: Color { Palette.accentFill }
    static var dangerFill: Color { Palette.dangerFill }

    static let radiusSmall: CGFloat = 6
    static let radiusMedium: CGFloat = 8
    static let radiusLarge: CGFloat = 10
    static let radiusCard: CGFloat = 12
    static let radiusWindow: CGFloat = 13
    static let radiusModal: CGFloat = 16
}

/// Column widths shared by CircleCI and Vercel rows so the leading status glyph
/// and trailing timestamp line up across both providers - the alignment only
/// holds if both rows use the same values, so they live in one place.
enum RowLayout {
    static let statusColumnWidth: CGFloat = RunMetrics.statusColumn
    static let trailingColumnWidth: CGFloat = 62
}

/// Named animations so hover, state, and gesture-driven motion stay consistent
/// and interruptible across the app instead of re-declaring timings inline.
enum Motion {
    /// Instant-feeling feedback for hover in/out.
    static let hover: Animation = .easeOut(duration: 0.12)
    /// Discrete state flips (selection, visibility) that aren't gesture-driven.
    static let state: Animation = .easeInOut(duration: 0.16)
    /// Critically-damped spring for expand/collapse and overlays - settles without
    /// overshoot and can be grabbed/reversed mid-flight.
    static let spring: Animation = .spring(response: 0.28, dampingFraction: 0.92)
}

/// Shared text styles for the menu-bar surface. Large styles carry a small
/// negative tracking (letters read too far apart as size grows); body/caption
/// stay at the system default.
enum Typography {
    static let title = Font.system(size: 15, weight: .semibold)
    static let emptyTitle = Font.system(size: 18, weight: .semibold)
    static let sectionHeader = RunType.sectionHeader
    static let sectionSubtitle = RunType.sectionSubtitle
    static let rowTitle = RunType.rowTitle
    static let rowMeta = RunType.rowMeta
    static let rowAuthor = RunType.rowAuthor

    /// Tracking for a given style. Negative for >=15pt display text, 0 elsewhere.
    static func tracking(forSize size: CGFloat) -> CGFloat {
        size >= 15 ? -0.3 : 0
    }
}

extension View {
    /// Applies a Typography style together with the tracking that matches its size.
    func typographyTracking(forSize size: CGFloat) -> some View {
        tracking(Typography.tracking(forSize: size))
    }
}

// MARK: - Cursor

extension View {
    func pointingHandCursor() -> some View {
        cursor(.pointingHand)
    }

    /// Shows `cursor` while hovered. Uses the AppKit cursor stack (`push`/`pop`) rather than
    /// `set()` so the cursor survives redraws.
    func cursor(_ cursor: NSCursor) -> some View {
        modifier(HoverCursor(cursor: cursor))
    }
}

private struct HoverCursor: ViewModifier {
    let cursor: NSCursor
    @State private var pushed = false

    func body(content: Content) -> some View {
        content
            .onHover { hovering in
                if hovering {
                    guard !pushed else { return }
                    cursor.push()
                    pushed = true
                } else {
                    guard pushed else { return }
                    NSCursor.pop()
                    pushed = false
                }
            }
            .onDisappear {
                if pushed {
                    NSCursor.pop()
                    pushed = false
                }
            }
    }
}

// MARK: - Glass

/// Translucent material behind the panel. Rounds its own layer so the blur is masked to
/// the panel's shape.
struct GlassBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .menu
    var cornerRadius: CGFloat = AppChrome.radiusWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = cornerRadius
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.layer?.cornerRadius = cornerRadius
    }
}

// MARK: - Modal

enum ModalActionKind {
    case primary
    case destructive
    case secondary
}

/// Full-height action button used inside modal overlays. Filled accent/danger for
/// the confirming action, a calm glass panel for the secondary choice.
struct ModalActionButtonStyle: ButtonStyle {
    let kind: ModalActionKind
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: AppChrome.radiusMedium, style: .continuous)
        let pressed = configuration.isPressed

        return configuration.label
            .font(.system(size: 13, weight: .semibold))
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .foregroundStyle(foreground)
            .background(shape.fill(fill(pressed: pressed)))
            .overlay(shape.strokeBorder(stroke, lineWidth: 1))
            .clipShape(shape)
            .opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(pressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.12), value: pressed)
    }

    private var foreground: Color {
        switch kind {
        case .primary, .destructive:
            return .white
        case .secondary:
            return AppChrome.text
        }
    }

    private func fill(pressed: Bool) -> Color {
        switch kind {
        case .primary:
            return AppChrome.accentFill.opacity(pressed ? 0.82 : 1)
        case .destructive:
            return AppChrome.dangerFill.opacity(pressed ? 0.82 : 1)
        case .secondary:
            return pressed ? AppChrome.rowHover : AppChrome.glassPanel
        }
    }

    private var stroke: Color {
        switch kind {
        case .primary, .destructive:
            return .clear
        case .secondary:
            return AppChrome.glassStroke
        }
    }
}

extension View {
    /// Frosted card surface for centered modal overlays, matching the popover's
    /// glass language: translucent material, single hairline edge, soft drop shadow.
    func modalSurface(width: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return self
            .frame(width: width)
            .background(shape.fill(AppChrome.surface.opacity(0.55)))
            .background(shape.fill(.regularMaterial))
            .overlay(shape.strokeBorder(AppChrome.glassStroke, lineWidth: 1))
            .clipShape(shape)
            .shadow(color: .black.opacity(0.28), radius: 26, y: 12)
    }
}

/// Dimming scrim behind a modal overlay. Taps outside the card dismiss unless blocked.
struct ModalScrim: View {
    var isDismissable: Bool = true
    let onDismiss: () -> Void

    var body: some View {
        Rectangle()
            .fill(.black.opacity(0.34))
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture { if isDismissable { onDismiss() } }
    }
}

// MARK: - Empty state

/// The panel's answer when a provider has nothing to show: a glyph, one line that names the
/// state, one line that says what fills it, and the action that does so.
struct ProviderEmptyStateCard: View {
    let title: String
    let message: String
    var icon: String = "tray"
    var tint: Color = AppChrome.accent
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 34, height: 34)
                .background(Circle().fill(tint.opacity(0.12)))

            VStack(spacing: 3) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppChrome.text)

                Text(message)
                    .font(.system(size: 12))
                    .foregroundStyle(AppChrome.textMuted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(EmptyStateActionStyle(tint: tint))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 18)
        .padding(.vertical, 20)
        .background {
            RoundedRectangle(cornerRadius: AppChrome.radiusCard, style: .continuous)
                .fill(AppChrome.surfaceMuted)
                .overlay {
                    RoundedRectangle(cornerRadius: AppChrome.radiusCard, style: .continuous)
                        .stroke(AppChrome.separator, lineWidth: 1)
                }
        }
        .padding(.vertical, 6)
    }
}

private struct EmptyStateActionStyle: ButtonStyle {
    let tint: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background {
                RoundedRectangle(cornerRadius: AppChrome.radiusSmall, style: .continuous)
                    .fill(tint.opacity(configuration.isPressed ? 0.22 : 0.14))
            }
            .contentShape(Rectangle())
            .pointingHandCursor()
    }
}
