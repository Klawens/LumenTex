import Foundation

/// Leave room for the masthead, both headings, separators and manuscript tools.
/// A single long list can still use its own scroller when the other is collapsed.
public struct SidebarLayout: Equatable {
    public let usesHeaders: Bool
    public let filesVisible: Bool
    public let outlineVisible: Bool
    public let splitHeight: CGFloat

    public init(width: CGFloat, height: CGFloat, files: Int, headings: Int,
                rowHeight: CGFloat, preferFiles: Bool) {
        usesHeaders = width >= 156 && height >= 480
        let available = height - 330
        let pitch = rowHeight + 1
        let filesHeight = CGFloat(max(2, files)) * pitch + 12
        let outlineHeight = CGFloat(max(2, headings)) * pitch + 12
        let fits = usesHeaders && filesHeight + outlineHeight <= available
        filesVisible = fits || preferFiles
        outlineVisible = fits || !preferFiles
        splitHeight = fits ? min(available - outlineHeight, max(filesHeight, floor(available * 0.54))) : 0
    }
}
