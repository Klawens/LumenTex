import AppKit
import LumenTexCore

/// Modern, pure-NSView side-by-side line number gutter (avoids macOS 27 NSRulerView/NSHardPocketView compositing bugs).
public final class LineNumberGutterView: NSView {
    private weak var textView: NSTextView?
    private weak var scrollView: NSScrollView?

    public var theme: EditorTheme = EditorTheme.theme(for: .paperLight) {
        didSet { needsDisplay = true }
    }

    public var foldRegionsByStartLine: [Int: FoldRegion] = [:] {
        didSet { needsDisplay = true }
    }

    public var foldedStartLines: Set<Int> = [] {
        didSet { needsDisplay = true }
    }

    public var diagnosticsByLine: [Int: [BuildDiagnostic]] = [:] {
        didSet { needsDisplay = true }
    }

    public var onToggleFold: ((Int) -> Void)?
    public var onClickDiagnostic: ((Int, [BuildDiagnostic], NSRect) -> Void)?
    public var onWidthChanged: ((CGFloat) -> Void)?

    public private(set) var gutterWidth: CGFloat = 44

    private var foldHitRects: [(line: Int, rect: NSRect)] = []
    private var diagnosticHitRects: [(line: Int, rect: NSRect)] = []

    public override var isFlipped: Bool { true }

    public init(textView: NSTextView, scrollView: NSScrollView) {
        self.textView = textView
        self.scrollView = scrollView
        super.init(frame: NSRect(x: 0, y: 0, width: 44, height: 600))
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false

        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(invalidate),
            name: NSText.didChangeNotification,
            object: textView
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(invalidate),
            name: NSTextView.didChangeSelectionNotification,
            object: textView
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(invalidate),
            name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(invalidate),
            name: NSView.frameDidChangeNotification,
            object: textView
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc public func invalidate() {
        updateThicknessIfNeeded()
        needsDisplay = true
    }

    private func updateThicknessIfNeeded() {
        guard let tv = textView else { return }
        let lineCount = max(1, tv.string.components(separatedBy: "\n").count)
        let digits = max(2, String(lineCount).count)
        let fontScale = max(0.85, min(1.3, (tv.font?.pointSize ?? 14.0) / 14.0))
        let desired = ceil(CGFloat(digits) * 7.2 * fontScale + 24.0)
        if abs(gutterWidth - desired) > 1 {
            gutterWidth = desired
            onWidthChanged?(desired)
        }
    }

    public override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        for entry in foldHitRects where entry.rect.contains(pt) {
            onToggleFold?(entry.line)
            return
        }
        for entry in diagnosticHitRects where entry.rect.contains(pt) {
            if let diags = diagnosticsByLine[entry.line], !diags.isEmpty {
                onClickDiagnostic?(entry.line, diags, entry.rect)
                return
            }
        }
        super.mouseDown(with: event)
    }

    public override func draw(_ dirtyRect: NSRect) {
        guard let tv = textView,
              let layoutManager = tv.layoutManager,
              let textContainer = tv.textContainer else { return }

        foldHitRects.removeAll()
        diagnosticHitRects.removeAll()

        theme.gutterBackground.setFill()
        bounds.fill()

        theme.gutterBorder.setStroke()
        let border = NSBezierPath()
        border.move(to: NSPoint(x: bounds.maxX - 0.5, y: bounds.minY))
        border.line(to: NSPoint(x: bounds.maxX - 0.5, y: bounds.maxY))
        border.lineWidth = 0.75
        border.stroke()

        let visibleRect = scrollView?.contentView.bounds ?? tv.visibleRect
        let textOrigin = tv.textContainerOrigin
        let glyphRange = layoutManager.glyphRange(forBoundingRect: visibleRect, in: textContainer)
        let charRange = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)

        let nsString = tv.string as NSString
        let fontSize = max(9.5, (tv.font?.pointSize ?? 14) - 2.5)
        let normalAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .regular),
            .foregroundColor: theme.gutterText
        ]
        let activeAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .semibold),
            .foregroundColor: theme.gutterActiveText
        ]

        var hiddenLineIntervals: [ClosedRange<Int>] = []
        for startLine in foldedStartLines {
            if let reg = foldRegionsByStartLine[startLine], reg.endLine > reg.startLine {
                hiddenLineIntervals.append((reg.startLine + 1)...reg.endLine)
            }
        }
        func isLineHidden(_ lineNum: Int) -> Bool {
            hiddenLineIntervals.contains { $0.contains(lineNum) }
        }

        var lineNumber = 1
        var scanIdx = 0
        while scanIdx < charRange.location {
            let lineRange = nsString.lineRange(for: NSRange(location: scanIdx, length: 0))
            scanIdx = NSMaxRange(lineRange)
            lineNumber += 1
        }

        let selectedLoc = tv.selectedRange().location
        let numRightEdge = bounds.width - 13

        var index = charRange.location
        while index <= NSMaxRange(charRange) && index < nsString.length {
            let lineRange = nsString.lineRange(for: NSRange(location: index, length: 0))

            if !isLineHidden(lineNumber) {
                let glyphIndex = layoutManager.glyphIndexForCharacter(at: lineRange.location)
                if glyphIndex < layoutManager.numberOfGlyphs {
                    var lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil)
                    lineRect.origin.y += textOrigin.y - visibleRect.origin.y

                    let isCurrent = selectedLoc >= lineRange.location && selectedLoc <= NSMaxRange(lineRange)

                    // 1. Diagnostic dot on far left
                    if let diags = diagnosticsByLine[lineNumber], !diags.isEmpty {
                        let hasError = diags.contains { $0.severity == .error }
                        let dotColor = hasError ? theme.error : theme.warning
                        let dotRect = NSRect(x: 3.5, y: lineRect.midY - 3, width: 6, height: 6)
                        dotColor.setFill()
                        if hasError {
                            NSBezierPath(ovalIn: dotRect).fill()
                        } else {
                            let tri = NSBezierPath()
                            tri.move(to: NSPoint(x: dotRect.midX, y: dotRect.minY))
                            tri.line(to: NSPoint(x: dotRect.maxX, y: dotRect.maxY))
                            tri.line(to: NSPoint(x: dotRect.minX, y: dotRect.maxY))
                            tri.close()
                            tri.fill()
                        }
                        diagnosticHitRects.append((lineNumber, NSRect(x: 0, y: lineRect.minY, width: 12, height: lineRect.height)))
                    }

                    // 2. Crisp right-aligned line number
                    let label = "\(lineNumber)" as NSString
                    let attrs = isCurrent ? activeAttrs : normalAttrs
                    let size = label.size(withAttributes: attrs)
                    let drawPoint = NSPoint(
                        x: numRightEdge - size.width,
                        y: lineRect.origin.y + (lineRect.height - size.height) / 2.0
                    )
                    label.draw(at: drawPoint, withAttributes: attrs)

                    // 3. Compact fold chevron on right edge
                    if foldRegionsByStartLine[lineNumber] != nil {
                        let isFolded = foldedStartLines.contains(lineNumber)
                        let chevron = (isFolded ? "▸" : "▾") as NSString
                        let chevAttrs: [NSAttributedString.Key: Any] = [
                            .font: NSFont.systemFont(ofSize: 9.0, weight: .semibold),
                            .foregroundColor: isFolded ? theme.section : theme.gutterText.withAlphaComponent(0.65)
                        ]
                        let cSize = chevron.size(withAttributes: chevAttrs)
                        let cPoint = NSPoint(
                            x: bounds.width - 10,
                            y: lineRect.origin.y + (lineRect.height - cSize.height) / 2.0
                        )
                        chevron.draw(at: cPoint, withAttributes: chevAttrs)
                        foldHitRects.append((lineNumber, NSRect(x: bounds.width - 12, y: lineRect.minY, width: 12, height: lineRect.height)))
                    }
                }
            }

            index = NSMaxRange(lineRange)
            lineNumber += 1
        }

        if nsString.length == 0 || nsString.character(at: nsString.length - 1) == 10 {
            let extraRect = layoutManager.extraLineFragmentRect
            if extraRect.height > 0 {
                let y = extraRect.origin.y + textOrigin.y - visibleRect.origin.y
                let isCurrent = selectedLoc == nsString.length
                let label = "\(lineNumber)" as NSString
                let attrs = isCurrent ? activeAttrs : normalAttrs
                let size = label.size(withAttributes: attrs)
                label.draw(
                    at: NSPoint(x: numRightEdge - size.width, y: y + (extraRect.height - size.height) / 2.0),
                    withAttributes: attrs
                )
            }
        }
    }
}
