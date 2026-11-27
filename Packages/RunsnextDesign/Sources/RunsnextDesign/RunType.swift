import SwiftUI

/// Type roles for run rows. The Mac menu uses fixed sizes; the iPhone uses the matching text
/// styles so Dynamic Type still applies. Same roles, same weights, same order of emphasis.
public enum RunType {
    #if os(macOS)
    public static let repositoryTitle = Font.system(size: 14, weight: .semibold)
    public static let sectionHeader = Font.system(size: 12, weight: .semibold)
    public static let sectionSubtitle = Font.system(size: 11)
    public static let rowTitle = Font.system(size: 13, weight: .semibold)
    public static let rowAuthor = Font.system(size: 12, weight: .medium)
    public static let rowMeta = Font.system(size: 12)
    public static let tag = Font.system(size: 11, weight: .medium)
    public static let tagStrong = Font.system(size: 11, weight: .semibold)
    public static let glyph = Font.system(size: 12, weight: .semibold)
    public static let smallGlyph = Font.system(size: 9, weight: .semibold)
    #else
    public static let repositoryTitle = Font.callout.weight(.semibold)
    public static let sectionHeader = Font.footnote.weight(.semibold)
    public static let sectionSubtitle = Font.caption
    public static let rowTitle = Font.subheadline.weight(.semibold)
    public static let rowAuthor = Font.footnote.weight(.medium)
    public static let rowMeta = Font.footnote
    public static let tag = Font.caption2.weight(.medium)
    public static let tagStrong = Font.caption2.weight(.semibold)
    public static let glyph = Font.footnote.weight(.semibold)
    public static let smallGlyph = Font.system(size: 9, weight: .semibold)
    #endif
}

public enum RunMetrics {
    /// Width of the leading status column, so glyphs line up row to row.
    #if os(macOS)
    public static let statusColumn: CGFloat = 14
    #else
    public static let statusColumn: CGFloat = 16
    #endif
}
