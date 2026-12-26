import LumenTexCore
import AppKit

public final class EquationPopoverController: NSViewController {
    private let imageView = NSImageView()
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

        view.addSubview(imageView)
        view.addSubview(loadingRow)

        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: view.topAnchor, constant: 10),
            imageView.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -10),
            imageView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            imageView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),

            loadingRow.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            loadingRow.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            loadingRow.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 12),
            loadingRow.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -12)
        ])
    }

    public func showLoading() {
        _ = view
        imageView.isHidden = true
        statusLabel.isHidden = false
        statusLabel.stringValue = L("Rendering equation...")
        statusLabel.textColor = .secondaryLabelColor
        spinner.isHidden = false
        spinner.startAnimation(nil)
        preferredContentSize = NSSize(width: 210, height: 48)
    }

    public func showImage(_ image: NSImage) {
        _ = view
        spinner.stopAnimation(nil)
        spinner.isHidden = true
        statusLabel.isHidden = true
        imageView.image = image
        imageView.isHidden = false
        preferredContentSize = NSSize(
            width: min(max(image.size.width + 24, 100), 584),
            height: min(max(image.size.height + 20, 44), 280)
        )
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
