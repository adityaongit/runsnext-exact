import SwiftUI

/// Type roles for run rows. The Mac menu uses fixed sizes; the iPhone uses the matching text
/// styles so Dynamic Type still applies. Same roles, same weights, same order of emphasis.
public enum RunType {
    #if os(macOS)
    public static let repositoryTitle = Font.system(size: 14, weight: .semibold)
    public static let sectionHeader = Font.system(size: 12, weight: .semibold)
    public static let sectionSubtitle = Font.system(size: 11)
    public static let rowTitle = Font.system(size: 13, weight: .semibold)
    /// Branch names, monospaced so they read as the identifiers they are.
    public static let branch = Font.system(size: 13, weight: .medium, design: .monospaced)
    public static let branchTitle = Font.system(size: 14, weight: .semibold, design: .monospaced)
    public static let branchMeta = Font.system(size: 12, design: .monospaced)
    /// The status line at the top of the menu and of Projects.
    public static let tally = Font.system(size: 13, weight: .semibold)
    public static let rowAuthor = Font.system(size: 12, weight: .medium)
    public static let rowMeta = Font.system(size: 12)
    /// Plain row text that is not a run's title, such as a job's name.
    public static let rowBody = Font.system(size: 13)
    public static let tag = Font.system(size: 11, weight: .medium)
    public static let tagMono = Font.system(size: 11, weight: .medium, design: .monospaced)
    public static let tagStrong = Font.system(size: 11, weight: .semibold)
    public static let glyph = Font.system(size: 12, weight: .semibold)
    public static let smallGlyph = Font.system(size: 9, weight: .semibold)
    #else
    public static let repositoryTitle = Font.callout.weight(.semibold)
    public static let sectionHeader = Font.footnote.weight(.semibold)
    public static let sectionSubtitle = Font.caption
    public static let rowTitle = Font.subheadline.weight(.semibold)
    /// Branch names, monospaced so they read as the identifiers they are.
    public static let branch = Font.footnote.weight(.medium).monospaced()
    public static let branchTitle = Font.callout.weight(.semibold).monospaced()
    public static let branchMeta = Font.footnote.monospaced()
    /// The status line at the top of the menu and of Projects.
    public static let tally = Font.subheadline.weight(.semibold)
    public static let rowAuthor = Font.footnote.weight(.medium)
    public static let rowMeta = Font.footnote
    /// Plain row text that is not a run's title, such as a job's name.
    public static let rowBody = Font.subheadline
    public static let tag = Font.caption2.weight(.medium)
    public static let tagMono = Font.caption2.weight(.medium).monospaced()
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

    /// Space between the status column and a row's text, so every label starts on one line.
    public static let glyphGap: CGFloat = 8

    /// The job track: a fixed width, so the tracks in a list form one column.
    public static let trackWidth: CGFloat = 56
    public static let trackHeight: CGFloat = 4
    public static let trackGap: CGFloat = 2

    /// The time at a row's trailing edge. A minimum width keeps the track column straight when
    /// one row says "5m ago" and the next "running 12m".
    #if os(macOS)
    public static let timeColumn: CGFloat = 64
    #else
    public static let timeColumn: CGFloat = 64
    #endif

    #if os(macOS)
    /// How far a run row's text sits inside its hover box. The box sits on the list's box line and
    /// the text on its text line; section headers, approval strips and empty rows in the same list
    /// use this inset too, so headers start on the status column and trailing items end on one line.
    public static let rowInset: CGFloat = 8
    #endif

    #if os(iOS)
    /// Closer than the system's list row padding. Run rows carry no padding of their own.
    public static let listRowInsets = EdgeInsets(top: 7, leading: 16, bottom: 7, trailing: 14)
    #endif
}

#if os(iOS)
public extension View {
    /// The dashboard's row density, for any list row that shows runs or run details.
    func runRowInsets() -> some View {
        listRowInsets(RunMetrics.listRowInsets)
    }

    /// A one-line button, link or toggle row at the dashboard's density: exactly as tall as the
    /// 44-point tap target, and taller only when its text needs the room.
    func runActionRow() -> some View {
        frame(minHeight: 44)
            .listRowInsets(EdgeInsets(top: 0, leading: RunMetrics.listRowInsets.leading,
                                      bottom: 0, trailing: RunMetrics.listRowInsets.trailing))
    }

    /// A run list's section header or footer, starting on the rows' status column rather than the
    /// system's wider header margin. Only the leading inset changes; spacing stays the system's.
    func runSectionInsets() -> some View {
        listRowInsets(.leading, RunMetrics.listRowInsets.leading)
    }
}
#endif

/// A label whose icon sits in the run rows' status column, so its title starts on the same line as
/// a job's or a run's name in the same list.
public struct RunColumnLabelStyle: LabelStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: RunMetrics.glyphGap) {
            configuration.icon.frame(width: RunMetrics.statusColumn)
            configuration.title
        }
    }
}
