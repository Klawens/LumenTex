import LumenTexCore
import AppKit

// A read-only preview belongs to the editor. A separate popover window can
// change the key window or send mouseExited while its image is resizing.
private final class PreviewSurface: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override var acceptsFirstResponder: Bool { false }
}

public final class EquationPopoverController: NSViewController {
    private weak var source: CodeTextView?
    private var anchor = NSRect.zero

    func present(at rect: NSRect, in editor: CodeTextView, dark: Bool) {
        guard let container = editor.enclosingScrollView?.superview else { return }
        source = editor
        anchor = rect
        view.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        view.layer?.backgroundColor = (dark ? NSColor(calibratedWhite: 0.17, alpha: 1) : NSColor.white).cgColor
        if view.superview !== container {
            container.addSubview(view, positioned: .above, relativeTo: nil)
        }
        positionPreview()
    }

    func dismiss() {
        guard isViewLoaded else { return }
        spinner.stopAnimation(nil)
        view.removeFromSuperview()
        source = nil
    }

    func isOverCard(_ point: NSPoint) -> Bool {
        guard let source, let parent = view.superview else { return false }
        let card = source.convert(view.frame, from: parent)
        return card.insetBy(dx: -3, dy: -4).contains(point)
    }

    func isOverAnchor(_ point: NSPoint) -> Bool {
        source != nil && anchor.insetBy(dx: -3, dy: -4).contains(point)
    }

    private func resizePreview(_ size: NSSize) {
        preferredContentSize = size
        positionPreview()
    }

    private func positionPreview() {
        guard let source, let parent = view.superview,
              let frame = HoverPreviewLayout.frame(anchor: anchor, visible: source.visibleRect,
                                                   preferred: preferredContentSize) else { return }
        view.frame = source.convert(frame, to: parent).integral
    }

    private let imageView = NSImageView()
    private let caption = NSTextField(labelWithString: "")
    private var imageBottom: NSLayoutConstraint!
    private let statusLabel = NSTextField(labelWithString: L("Rendering equation..."))
    private let spinner = NSProgressIndicator()

    public override func loadView() {
        let surface = PreviewSurface(frame: NSRect(x: 0, y: 0, width: 220, height: 64))
        surface.wantsLayer = true
        surface.layer?.cornerRadius = 10
        surface.layer?.masksToBounds = true
        surface.layer?.borderWidth = 1
        surface.layer?.borderColor = NSColor.gray.withAlphaComponent(0.35).cgColor
        view = surface

        imageView.imageScaling = .scaleProportionallyDown
        imageView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        imageView.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.isHidden = true

        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.translatesAutoresizingMaskIntoConstraints = false

        statusLabel.font = NSFont.systemFont(ofSize: 11.5)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byWordWrapping
        statusLabel.maximumNumberOfLines = 3
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        let loadingRow = NSStackView(views: [spinner, statusLabel])
        loadingRow.orientation = .horizontal
        loadingRow.alignment = .centerY
        loadingRow.spacing = 8
        loadingRow.translatesAutoresizingMaskIntoConstraints = false

        caption.translatesAutoresizingMaskIntoConstraints = false
        caption.font = .systemFont(ofSize: 11, weight: .medium)
        caption.textColor = .secondaryLabelColor
        caption.lineBreakMode = .byTruncatingMiddle
        caption.alignment = .center
        caption.isHidden = true
        view.addSubview(caption)
        imageBottom = imageView.bottomAnchor.constraint(equalTo:view.bottomAnchor,constant:-10)
        view.addSubview(imageView)
        view.addSubview(loadingRow)

        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: view.topAnchor, constant: 10),
            imageBottom,
            caption.leadingAnchor.constraint(equalTo:view.leadingAnchor,constant:10),
            caption.trailingAnchor.constraint(equalTo:view.trailingAnchor,constant:-10),
            caption.bottomAnchor.constraint(equalTo:view.bottomAnchor,constant:-6),
            imageView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            imageView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),

            loadingRow.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            loadingRow.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            loadingRow.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 12),
            loadingRow.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -12)
        ])
    }

    public func showLoading(_ message: String? = nil) {
        _ = view
        imageView.image = nil
        imageBottom.constant = -10
        caption.isHidden = true
        statusLabel.maximumNumberOfLines = 3
        imageView.isHidden = true
        statusLabel.isHidden = false
        statusLabel.stringValue = message ?? L("Rendering equation...")
        statusLabel.textColor = .secondaryLabelColor
        spinner.isHidden = false
        spinner.startAnimation(nil)
        resizePreview(NSSize(width: 210, height: 48))
    }

    public func showImage(_ image: NSImage, location: String? = nil) {
        _ = view
        caption.stringValue = location ?? ""
        caption.isHidden = location == nil
        imageBottom.constant = location == nil ? -10 : -28
        spinner.stopAnimation(nil)
        spinner.isHidden = true
        statusLabel.isHidden = true
        imageView.image = image
        imageView.isHidden = false
        resizePreview(NSSize(
            width: min(max(image.size.width + 24, location == nil ? 100 : 240), 584),
            height: min(max(image.size.height + 20, 44), 280) + (location == nil ? 0 : 18)
        ))
    }

    public func showSource(_ target: ReferencePreview) {
        showError(target.location + "\n" + target.excerpt)
        statusLabel.maximumNumberOfLines = 7
        statusLabel.textColor = .labelColor
        resizePreview(NSSize(width: 380, height: 126))
    }

    public func showError(_ message: String) {
        _ = view
        spinner.stopAnimation(nil)
        spinner.isHidden = true
        imageView.isHidden = true
        statusLabel.isHidden = false
        statusLabel.stringValue = message
        statusLabel.textColor = .systemRed
        resizePreview(NSSize(width: 280, height: 56))
    }
}
