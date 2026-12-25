import AppKit
import PDFKit
import LumenTexCore

public final class SyncTeXPDFView: PDFView {
    /// Called on ⌘+Click with (1-based page number, xTopLeft, yTopLeft) in PDF points.
    public var onInverseSync: ((Int, CGFloat, CGFloat) -> Void)?
    public var onBecameFocused: (() -> Void)?

    private var highlightAnnotation: PDFAnnotation?
    private var highlightClearWorkItem: DispatchWorkItem?

    public override var acceptsFirstResponder: Bool { true }

    public override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        onBecameFocused?()

        if event.modifierFlags.contains(.command) {
            let pointInView = convert(event.locationInWindow, from: nil)
            if let page = page(for: pointInView, nearest: true),
               let doc = document {
                let pageIndex = doc.index(for: page)
                let pointInPage = convert(pointInView, to: page)
                let bounds = page.bounds(for: .mediaBox)
                let xTopLeft = pointInPage.x - bounds.minX
                let yTopLeft = bounds.maxY - pointInPage.y
                onInverseSync?(pageIndex + 1, xTopLeft, yTopLeft)
                return
            }
        }
        super.mouseDown(with: event)
    }

    public func jumpAndFlash(to location: SyncTeXPDFLocation) {
        guard let doc = document,
              location.page >= 1,
              location.page <= doc.pageCount,
              let page = doc.page(at: location.page - 1) else {
            return
        }

        let bounds = page.bounds(for: .mediaBox)
        let pdfX = bounds.minX + location.x
        let pdfY = bounds.maxY - location.y

        // Scroll slightly above target so the line sits comfortably in view
        let destPoint = NSPoint(x: max(bounds.minX, pdfX - 24), y: min(bounds.maxY, pdfY + 80))
        let dest = PDFDestination(page: page, at: destPoint)
        go(to: dest)

        // Add a temporary translucent highlight rectangle at the matched location
        clearFlashAnnotation()
        let rect = NSRect(
            x: max(bounds.minX + 10, pdfX - 6),
            y: max(bounds.minY + 4, pdfY - 4),
            width: min(bounds.width - 20, max(location.width, 160)),
            height: max(location.height + 6, 18)
        )
        let annotation = PDFAnnotation(bounds: rect, forType: .highlight, withProperties: nil)
        annotation.color = NSColor.systemYellow.withAlphaComponent(0.55)
        page.addAnnotation(annotation)
        highlightAnnotation = annotation

        let work = DispatchWorkItem { [weak self, weak page, weak annotation] in
            if let ann = annotation {
                page?.removeAnnotation(ann)
                if self?.highlightAnnotation === ann {
                    self?.highlightAnnotation = nil
                }
            }
        }
        highlightClearWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: work)
    }

    public func clearFlashAnnotation() {
        highlightClearWorkItem?.cancel()
        highlightClearWorkItem = nil
        if let ann = highlightAnnotation {
            ann.page?.removeAnnotation(ann)
            highlightAnnotation = nil
        }
    }
}
