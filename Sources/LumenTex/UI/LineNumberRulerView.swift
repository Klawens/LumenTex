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

    public private(set) var gutterWidth: CGFloat = 32

    private var numberHitRects: [(row: Int, rect: NSRect)] = []
    private var foldHitRects: [(line: Int, rect: NSRect)] = []
    private var diagnosticHitRects: [(line: Int, rect: NSRect)] = []

    public override var isFlipped: Bool { true }

    public init(textView: NSTextView, scrollView: NSScrollView) {
        self.textView = textView
        self.scrollView = scrollView
        super.init(frame: NSRect(x: 0, y: 0, width: 32, height: 600))
        wantsLayer = true
        clipsToBounds = true
        layer?.masksToBounds = true
        translatesAutoresizingMaskIntoConstraints = false

        lines = SourceLineIndex(textView.string)
        if let storage = textView.textStorage {
            NotificationCenter.default.addObserver(self, selector: #selector(storageEdited(_:)),
                name: NSTextStorage.didProcessEditingNotification, object: storage)
        }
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

    private var numberSize: CGFloat {
        min(12, max(9.5, (textView?.font?.pointSize ?? 14) - 3.5))
    }

    private(set) var lines = SourceLineIndex()
    private var lineStarts: [Int] { lines.starts }
    private var lastDigits = 0
    private var lastSize: CGFloat = 0

    @objc private func storageEdited(_ note: Notification) {
        guard let storage = note.object as? NSTextStorage, storage.editedMask.contains(.editedCharacters) else { return }
        lines.update(storage.mutableString, edited:storage.editedRange, delta:storage.changeInLength)
        needsDisplay = true
    }

    private func updateThicknessIfNeeded() {
        let digits = max(2, String(lineStarts.count).count)
        guard digits != lastDigits || lastSize != numberSize else { return }
        lastDigits = digits
        lastSize = numberSize
        let sample = String(repeating: "8", count: digits) as NSString
        let font = NSFont.monospacedDigitSystemFont(ofSize: numberSize, weight: .semibold)
        // Eight points for diagnostics, nine for folding. Neither overlaps the digits.
        let desired = ceil(sample.size(withAttributes: [.font: font]).width) + 17
        if desired != gutterWidth {
            gutterWidth = desired
            onWidthChanged?(desired)
        }
    }

    public override func mouseDown(with event: NSEvent) {
        displayIfNeeded()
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
        if let tv = textView, let hit = numberHitRects.first(where: { $0.rect.contains(pt) }),
           let range = lines.range(row: hit.row), NSMaxRange(range) <= (tv.string as NSString).length {
            window?.makeFirstResponder(tv)
            tv.setSelectedRange(range)
            return
        }
        super.mouseDown(with: event)
    }

    public override func draw(_ dirtyRect: NSRect) {
        guard let tv = textView,
              let layoutManager = tv.layoutManager,
              let textContainer = tv.textContainer else { return }

        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSBezierPath(rect: bounds).addClip()
        numberHitRects.removeAll(keepingCapacity: true)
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
        let textRect = visibleRect.offsetBy(dx: -textOrigin.x, dy: -textOrigin.y)
        let glyphRange = layoutManager.glyphRange(forBoundingRect: textRect, in: textContainer)
        let charRange = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)

        let nsString = tv.string as NSString
        let fontSize = numberSize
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

        let selectedLoc = tv.selectedRange().location
        let selectedRow = lines.row(at: selectedLoc)
        let numRightEdge = bounds.width - 9
        let first = lines.row(at: charRange.location)
        for row in first..<lineStarts.count {
            let index = lineStarts[row]
            guard index < nsString.length, index <= NSMaxRange(charRange) else { break }
            let lineNumber = row + 1
            let lineRange = nsString.lineRange(for: NSRange(location: index, length: 0))
            if !isLineHidden(lineNumber) {
                let glyphIndex = layoutManager.glyphIndexForCharacter(at: lineRange.location)
                if glyphIndex < layoutManager.numberOfGlyphs {
                    var lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil)
                    lineRect.origin.y += textOrigin.y - visibleRect.origin.y

                    guard lineRect.midY >= bounds.minY, lineRect.midY <= bounds.maxY else { continue }
                    numberHitRects.append((row, NSRect(x: 0, y: lineRect.minY, width: bounds.width, height: lineRect.height)))
                    let isCurrent = selectedRow == row

                    // 1. Diagnostic dot on far left
                    if let diags = diagnosticsByLine[lineNumber], !diags.isEmpty {
                        let hasError = diags.contains { $0.severity == .error }
                        let dotColor = hasError ? theme.error : theme.warning
                        let dotRect = NSRect(x: 1.5, y: lineRect.midY - 2.5, width: 5, height: 5)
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
                        diagnosticHitRects.append((lineNumber, NSRect(x: 0, y: lineRect.minY, width: 8, height: lineRect.height)))
                    }

                    // 2. Crisp right-aligned line number
                    let label = "\(lineNumber)" as NSString
                    let attrs = isCurrent ? activeAttrs : normalAttrs
                    let size = label.size(withAttributes: attrs)
                    let drawPoint = NSPoint(
                        x: numRightEdge - size.width,
                        y: lineRect.origin.y + (lineRect.height - size.height) / 2.0 + 1
                    )
                    if drawPoint.y >= bounds.minY {
                        label.draw(at: drawPoint, withAttributes: attrs)
                    }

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
                            x: bounds.width - 8,
                            y: lineRect.origin.y + (lineRect.height - cSize.height) / 2.0
                        )
                        chevron.draw(at: cPoint, withAttributes: chevAttrs)
                        foldHitRects.append((lineNumber, NSRect(x: bounds.width - 9, y: lineRect.minY, width: 9, height: lineRect.height)))
                    }
                }
            }

        }

        if lineStarts.last == nsString.length {
            let lineNumber = lineStarts.count
            let extraRect = layoutManager.extraLineFragmentRect
            if extraRect.height > 0 {
                let y = extraRect.origin.y + textOrigin.y - visibleRect.origin.y + 1
                numberHitRects.append((lineNumber - 1, NSRect(x: 0, y: y - 1, width: bounds.width, height: extraRect.height)))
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
