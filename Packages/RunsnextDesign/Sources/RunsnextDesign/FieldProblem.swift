import SwiftUI

/// Why a typed value can't be saved, shown under its field in the same words and color on Mac and iPhone.
public struct FieldProblem: View {
    let message: String

    public init(_ message: String) {
        self.message = message
    }

    public var body: some View {
        Label(message, systemImage: "exclamationmark.triangle.fill")
            .font(.caption)
            .foregroundStyle(Palette.danger)
            .fixedSize(horizontal: false, vertical: true)
    }
}
