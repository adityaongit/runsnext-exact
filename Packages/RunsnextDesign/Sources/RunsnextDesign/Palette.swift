import RunsnextCore
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Colors with one meaning each, the same values on Mac and iPhone.
public enum Palette {
    public static let text = dynamic(light: (0.12, 0.12, 0.12, 1), dark: (0.94, 0.94, 0.94, 1))
    /// Supporting text such as commit authors and subjects.
    public static let textSecondary = dynamic(light: (0.34, 0.34, 0.34, 1), dark: (0.78, 0.78, 0.78, 1))
    /// Times, counts and other text that should recede.
    public static let textMuted = dynamic(light: (0.44, 0.44, 0.44, 1), dark: (0.66, 0.66, 0.66, 1))

    /// The app icon's cyan: links, the running job, armed rows. Deep enough on light surfaces for
    /// 4.5:1 text, bright on dark ones.
    public static let accent = dynamic(light: (0.0, 0.45, 0.56, 1), dark: (0.30, 0.85, 0.95, 1))
    public static let accentSoft = dynamic(light: (0.0, 0.45, 0.56, 0.10), dark: (0.30, 0.85, 0.95, 0.14))
    /// The track under jobs that have not started.
    public static let rail = dynamic(light: (0.0, 0.0, 0.0, 0.14), dark: (1.0, 1.0, 1.0, 0.18))
    public static let success = dynamic(light: (0.18, 0.63, 0.26, 1), dark: (0.25, 0.72, 0.31, 1))
    public static let successSoft = dynamic(light: (0.18, 0.63, 0.26, 0.14), dark: (0.25, 0.72, 0.31, 0.17))
    public static let warning = dynamic(light: (0.78, 0.45, 0.05, 1), dark: (0.93, 0.67, 0.28, 1))
    public static let danger = dynamic(light: (0.86, 0.24, 0.20, 1), dark: (0.98, 0.42, 0.40, 1))

    /// The devnet signal. Violet so it never reads as the cyan accent or the green status.
    public static let devnet = dynamic(light: (0.42, 0.30, 1.0, 1), dark: (0.61, 0.53, 1.0, 1))
    /// The sigma signal. Magenta, the icon's other neon, so it reads apart from the cyan accent
    /// and the violet devnet badge.
    public static let sigma = dynamic(light: (0.76, 0.13, 0.52, 1), dark: (1.0, 0.47, 0.78, 1))

    /// Fills behind white button text, dark enough for 4.5:1 in both appearances.
    public static let accentFill = dynamic(light: (0.0, 0.42, 0.52, 1), dark: (0.0, 0.50, 0.62, 1))
    public static let dangerFill = Color(red: 0.80, green: 0.20, blue: 0.18)

    public typealias RGBA = (Double, Double, Double, Double)

    public static func dynamic(light: RGBA, dark: RGBA) -> Color {
        #if os(macOS)
        Color(nsColor: NSColor(name: nil) { appearance in
            let rgba = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: rgba.0, green: rgba.1, blue: rgba.2, alpha: rgba.3)
        })
        #else
        Color(uiColor: UIColor { traits in
            let rgba = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: rgba.0, green: rgba.1, blue: rgba.2, alpha: rgba.3)
        })
        #endif
    }
}

public extension DeployEnvironment {
    var tint: Color {
        switch self {
        case .devnet: return Palette.devnet
        case .sigma: return Palette.sigma
        }
    }
}
