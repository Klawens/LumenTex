import LumenTexCore
import AppKit

public final class EquationPopoverController: NSViewController {
    private let imageView = NSImageView()
    private let caption = NSTextField(labelWithString: "")
    private var imageBottom: NSLayoutConstraint!
    private let statusLabel = NSTextField(labelWithString: L("Rendering equation..."))
    private let spinner = NSProgressIndicator()

    public override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 220, height: 64))

        imageView.imageScaling = .scaleProportionallyDown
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
        preferredContentSize = NSSize(width: 210, height: 48)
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
        preferredContentSize = NSSize(
            width: min(max(image.size.width + 24, location == nil ? 100 : 240), 584),
            height: min(max(image.size.height + 20, 44), 280) + (location == nil ? 0 : 18)
        )
    }

    public func showSource(_ target: ReferencePreview) {
        showError(target.location + "\n" + target.excerpt)
        statusLabel.maximumNumberOfLines = 7
        statusLabel.textColor = .labelColor
        preferredContentSize = NSSize(width: 380, height: 126)
    }

    public func showError(_ message: String) {
        _ = view
        spinner.stopAnimation(nil)
        spinner.isHidden = true
        imageView.isHidden = true
        statusLabel.isHidden = false
        statusLabel.stringValue = message
        statusLabel.textColor = .systemRed
        preferredContentSize = NSSize(width: 280, height: 56)
    }
}
