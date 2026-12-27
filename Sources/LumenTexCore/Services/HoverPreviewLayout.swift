import Foundation

/// All rectangles are expressed in the flipped coordinate system of the source editor.
public enum HoverPreviewLayout {
    public static func frame(anchor: CGRect, visible: CGRect, preferred: CGSize) -> CGRect? {
        let viewport = visible.insetBy(dx: 4, dy: 4)
        let source = anchor.intersection(visible)
        guard !source.isEmpty, viewport.width > 0, viewport.height > 0 else { return nil }
        let gap: CGFloat = 6
        let below = viewport.maxY - source.maxY - gap
        let above = source.minY - viewport.minY - gap
        let useBelow = below >= preferred.height || below >= above
        let space = useBelow ? below : above
        let width = min(preferred.width, viewport.width)
        let height = min(preferred.height, max(44, space), viewport.height)
        let x = max(viewport.minX, min(viewport.maxX - width, source.midX - width / 2))
        let y = useBelow ? source.maxY + gap : source.minY - gap - height
        return CGRect(x:x, y:max(viewport.minY,min(y,viewport.maxY-height)), width:width, height:height)
    }
}
