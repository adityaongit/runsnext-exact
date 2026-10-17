import SwiftUI

/// Shared content surfaces stay opaque; system glass belongs to navigation and controls.
enum RunTheme {
    static let accent = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.70, green: 0.59, blue: 1, alpha: 1)
        : UIColor(red: 0.39, green: 0.24, blue: 0.82, alpha: 1) })
    static let canvas = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.065, green: 0.065, blue: 0.085, alpha: 1)
        : UIColor(red: 0.96, green: 0.95, blue: 0.98, alpha: 1) })
    static let surface = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.105, green: 0.105, blue: 0.135, alpha: 1) : .white })
    static let raised = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.15, green: 0.15, blue: 0.19, alpha: 1)
        : UIColor(red: 0.93, green: 0.92, blue: 0.96, alpha: 1) })
}

extension View {
    func runCard(inset: CGFloat = 18) -> some View {
        padding(inset)
            .background(RunTheme.surface, in: .rect(cornerRadius: 24))
            .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(.primary.opacity(0.055)))
    }
}

struct RunWordmark: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "forward.fill").font(.system(size: 15, weight: .black)).foregroundStyle(RunTheme.accent)
            Text("runsnext").font(.system(.title3, design: .rounded, weight: .bold)).tracking(-0.6)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("runsnext")
    }
}

struct RunSectionHeading: View {
    let title: String
    var subtitle: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.title3.weight(.bold)).accessibilityAddTraits(.isHeader)
            if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(.secondary) }
        }
    }
}
