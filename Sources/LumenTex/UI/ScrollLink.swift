import AppKit
import LumenTexCore

final class ScrollLink: NSButton {
    private weak var editor: EditorPaneViewController?
    private weak var preview: PreviewPaneViewController?
    private var applying = false
    private var reset: DispatchWorkItem?
    private let key = "linkedScrolling"
    private var linked: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    func install(editor: EditorPaneViewController, preview: PreviewPaneViewController, in container: NSView) {
        self.editor = editor
        self.preview = preview
        isBordered = false
        title = ""
        bezelStyle = .regularSquare
        wantsLayer = true
        layer?.cornerRadius = 7
        target = self
        action = #selector(toggle)
        container.addSubview(self)
        refresh()
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled(_:)),
            name: NSScrollView.didLiveScrollNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(boundsChanged(_:)),
            name: NSView.boundsDidChangeNotification, object: nil)
    }

    @objc private func toggle() {
        reset?.cancel()
        reset = nil
        linked.toggle()
        refresh()
    }

    func refresh(active: Bool = false) {
        image = NSImage(systemSymbolName: linked ? "link" : "link.badge.plus", accessibilityDescription: nil)
        toolTip = linked ? L("Unlink scrolling") : L("Link scrolling")
        setAccessibilityLabel(toolTip)
        contentTintColor = active ? .white : (linked ? .systemBlue : .secondaryLabelColor)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = (active ? NSColor.systemBlue : NSColor.controlBackgroundColor).cgColor
            layer?.borderColor = (linked ? NSColor.systemBlue : NSColor.separatorColor).cgColor
            layer?.borderWidth = 1
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refresh()
    }

    @objc private func boundsChanged(_ note: Notification) {
        guard linked, !applying, NSApp.currentEvent?.type == .scrollWheel,
              let clip = note.object as? NSClipView, let scroll = clip.superview as? NSScrollView else { return }
        follow(scroll)
    }

    @objc private func scrolled(_ note: Notification) {
        if let source = note.object as? NSScrollView { follow(source) }
    }

    func follow(_ source: NSScrollView) {
        guard linked, !applying, let editor, let preview,
              editor.activeTab?.url.pathExtension.lowercased() == "tex",
              preview.activeTab?.contentType == .compiledPDF, preview.pdfView.document != nil,
              let a = editor.textView.enclosingScrollView,
              let b = preview.pdfView.documentView?.enclosingScrollView,
              source === a || source === b else { return }
        let destination = source === a ? b : a
        let from = source.contentView, to = destination.contentView
        guard let doc = from.documentView, let other = to.documentView else { return }
        let range = doc.frame.height - from.bounds.height
        let distance = other.frame.height - to.bounds.height
        guard range > 1, distance > 1 else { return }
        let fraction = min(1, max(0, (from.bounds.minY - doc.frame.minY) / range))
        let y = other.frame.minY + (from.isFlipped == to.isFlipped ? fraction : 1 - fraction) * distance
        guard abs(y - to.bounds.minY) >= 0.5 else { return }
        applying = true
        defer { applying = false }
        to.scroll(to: NSPoint(x: to.bounds.minX, y: y))
        destination.reflectScrolledClipView(to)
        if reset == nil { refresh(active: true) }
        reset?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.reset = nil; self?.refresh() }
        reset = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
    }
}
