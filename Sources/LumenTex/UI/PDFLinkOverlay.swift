import AppKit
import PDFKit
import LumenTexCore

/// A visual layer above the PDF, separate from selections, annotations and exported content.
final class PDFLinkOverlay: NSView {
    let back = NSButton()
    private weak var pdf: PDFView?
    private weak var page: PDFPage?
    private var lines: [CGRect] = []
    private var highlights: [CGRect] = []
    private var anchor = CGPoint.zero

    init(pdf: PDFView) {
        self.pdf = pdf
        super.init(frame: .zero)
        isHidden = true
        back.isBordered = false
        back.title = ""
        back.image = NSImage(systemSymbolName: "arrow.uturn.backward", accessibilityDescription: nil)
        back.contentTintColor = .white
        back.wantsLayer = true
        back.layer?.backgroundColor = NSColor.systemBlue.cgColor
        back.layer?.cornerRadius = 12
        back.identifier = NSUserInterfaceItemIdentifier("PDFInlineReturn")
        addSubview(back)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, !back.isHidden, back.frame.contains(convert(point, from: superview)) else { return nil }
        return back
    }

    func clear() {
        NotificationCenter.default.removeObserver(self)
        page = nil
        lines = []
        highlights = []
        isHidden = true
    }

    func show(_ destination: PDFDestination) {
        clear()
        guard let pdf, let page = destination.page, page.document === pdf.document,
              let clip = pdf.documentView?.enclosingScrollView?.contentView else { return }
        self.page = page
        anchor = destination.point
        let selections = page.selection(for: page.bounds(for: pdf.displayBox))?.selectionsByLine() ?? []
        lines = PDFReferenceLayout.entry(at: anchor, in: selections.map {
            PDFReferenceLayout.Line($0.bounds(for: page), $0.string ?? "")
        })
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(reposition), name: NSView.boundsDidChangeNotification, object: clip)
        nc.addObserver(self, selector: #selector(reposition), name: NSView.frameDidChangeNotification, object: clip)
        nc.addObserver(self, selector: #selector(reposition), name: .PDFViewScaleChanged, object: pdf)
        reposition()
        // Leave a little context above the citation and room in the margin for Back.
        DispatchQueue.main.async { [weak self, weak page] in
            guard let self, let page, self.page === page, self.anchor == destination.point else { return }
            self.makeRoomForButton()
        }
    }

    private func makeRoomForButton() {
        guard let first = highlights.first, let pdf, let scroll = pdf.documentView?.enclosingScrollView else { return }
        let clip = scroll.contentView
        let area = convert(clip.bounds, from: clip)
        let dy = max(0, first.maxY - area.maxY + 50)
        let dx = max(0, area.minX + 42 - first.minX)
        guard dx > 0 || dy > 0 else { return }
        let offset = clip.convert(CGPoint(x: -dx, y: dy), from: self)
        let zero = clip.convert(CGPoint.zero, from: self)
        clip.scroll(to: CGPoint(x: clip.bounds.minX + offset.x - zero.x,
                                y: clip.bounds.minY + offset.y - zero.y))
        scroll.reflectScrolledClipView(clip)
        reposition()
    }

    override func layout() {
        super.layout()
        reposition()
    }

    @objc private func reposition() {
        guard let pdf, let page, let clip = pdf.documentView?.enclosingScrollView?.contentView else { return }
        let area = bounds.intersection(convert(clip.bounds, from: clip)).insetBy(dx: 3, dy: 3)
        highlights = lines.map { convert(pdf.convert($0, from: page), from: pdf) }
        let line = highlights.first ?? CGRect(origin: convert(pdf.convert(anchor, from: page), from: pdf),
                                              size: CGSize(width: 1, height: 1))
        let visible = line.intersection(area)
        isHidden = visible.isEmpty && !highlights.contains(where: { $0.intersects(area) })
        back.isHidden = visible.isEmpty
        needsDisplay = true
        guard !visible.isEmpty else { return }
        let left = highlights.map(\.minX).min() ?? line.minX
        let right = highlights.map(\.maxX).max() ?? line.maxX
        let pageMid = convert(pdf.convert(page.bounds(for: pdf.displayBox), from: page), from: pdf).midX
        let useRight = left > pageMid && right + 34 <= area.maxX
        var x = useRight ? right + 6 : left - 34
        var y = line.midY - 12
        if x < area.minX {
            x = min(area.maxX - 28, line.maxX + 6)
            if x < line.maxX { y = line.maxY + 4 }
        }
        let frame = NSRect(x: max(area.minX, min(x, area.maxX - 28)),
                           y: max(area.minY, min(y, area.maxY - 24)), width: 28, height: 24).integral
        if back.frame != frame { back.frame = frame }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(srgbRed: 1, green: 0.78, blue: 0.08, alpha: 0.36).setFill()
        for rect in highlights where rect.intersects(dirtyRect) {
            NSBezierPath(roundedRect: rect.insetBy(dx: -2, dy: -1), xRadius: 3, yRadius: 3).fill()
        }
    }
}
