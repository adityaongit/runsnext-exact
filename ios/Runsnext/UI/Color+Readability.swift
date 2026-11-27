import RunsnextClient
import SwiftUI

extension Color {
    // A concrete color avoids compounding hierarchical dimming inside list footers.
    static var secondaryText: Color { Color.primary.opacity(0.65) }
}
