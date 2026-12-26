import LumenTexCore
import AppKit

public final class FindBarView: NSView, NSTextFieldDelegate {
    public var supportsReplace: Bool
    public var isReplaceVisible: Bool = false {
        didSet { updateReplaceVisibility() }
    }

    public var onQueryChanged: ((String, Bool, Bool) -> Void)?
    public var onFindNext: (() -> Void)?
    public var onFindPrevious: (() -> Void)?
    public var onReplaceCurrent: ((String) -> Void)?
    public var onReplaceAll: ((String) -> Void)?
    public var onClose: (() -> Void)?

    public let searchField = NSTextField()
    public let replaceField = NSTextField()
    private let countLabel = NSTextField(labelWithString: "")
    private let caseButton = NSButton()
    private let regexButton = NSButton()
    private let prevButton = NSButton()
    private let nextButton = NSButton()
    private let closeButton = NSButton()
    private let replaceRow = NSStackView()
    private let replaceOneButton = NSButton(title: L("Replace"), target: nil, action: nil)
    private let replaceAllButton = NSButton(title: L("All"), target: nil, action: nil)

    public var isCaseSensitive: Bool { caseButton.state == .on }
    public var isRegexEnabled: Bool { supportsReplace && regexButton.state == .on }
    public var query: String { searchField.stringValue }

    public init(supportsReplace: Bool, placeholder: String = "Find...") {
        self.supportsReplace = supportsReplace
        super.init(frame: .zero)
        wantsLayer = true
        setupUI(placeholder: placeholder)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    private func setupUI(placeholder: String) {
        translatesAutoresizingMaskIntoConstraints = false

        let bg = NSVisualEffectView()
        bg.material = .headerView
        bg.blendingMode = .withinWindow
        bg.state = .active
        bg.translatesAutoresizingMaskIntoConstraints = false
        addSubview(bg)
        NSLayoutConstraint.activate([
            bg.topAnchor.constraint(equalTo: topAnchor),
            bg.bottomAnchor.constraint(equalTo: bottomAnchor),
            bg.leadingAnchor.constraint(equalTo: leadingAnchor),
            bg.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])

        // Bottom hairline
        let sep = NSBox()
        sep.boxType = .separator
        sep.translatesAutoresizingMaskIntoConstraints = false
        addSubview(sep)
        NSLayoutConstraint.activate([
            sep.leadingAnchor.constraint(equalTo: leadingAnchor),
            sep.trailingAnchor.constraint(equalTo: trailingAnchor),
            sep.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        searchField.placeholderString = placeholder
        searchField.font = NSFont.systemFont(ofSize: 12.5)
        searchField.bezelStyle = .roundedBezel
        searchField.focusRingType = .default
        searchField.delegate = self
        searchField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        searchField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        countLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .regular)
        countLabel.textColor = .secondaryLabelColor
        countLabel.alignment = .right
        countLabel.setContentHuggingPriority(.required, for: .horizontal)
        countLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 52).isActive = true

        configureToggleButton(caseButton, title: "Aa", tooltip: L("Case Sensitive"))
        configureToggleButton(regexButton, title: ".*", tooltip: L("Regular Expression"))
        regexButton.isHidden = !supportsReplace

        configureIconButton(prevButton, symbol: "chevron.up", tooltip: L("Previous Match (⇧⌘G)"), action: #selector(handlePrev))
        configureIconButton(nextButton, symbol: "chevron.down", tooltip: L("Next Match (⌘G)"), action: #selector(handleNext))
        configureIconButton(closeButton, symbol: "xmark", tooltip: L("Close (Esc)"), action: #selector(handleClose))

        let topRow = NSStackView(views: [
            searchField,
            countLabel,
            caseButton,
            regexButton,
            prevButton,
            nextButton,
            closeButton
        ])
        topRow.orientation = .horizontal
        topRow.alignment = .centerY
        topRow.spacing = 6

        // Replace row (editor only)
        replaceField.placeholderString = L("Replace with...")
        replaceField.font = NSFont.systemFont(ofSize: 12.5)
        replaceField.bezelStyle = .roundedBezel
        replaceField.delegate = self

        replaceOneButton.bezelStyle = .rounded
        replaceOneButton.controlSize = .small
        replaceOneButton.target = self
        replaceOneButton.action = #selector(handleReplaceOne)

        replaceAllButton.bezelStyle = .rounded
        replaceAllButton.controlSize = .small
        replaceAllButton.target = self
        replaceAllButton.action = #selector(handleReplaceAll)

        replaceRow.setViews([replaceField, replaceOneButton, replaceAllButton], in: .leading)
        replaceRow.orientation = .horizontal
        replaceRow.alignment = .centerY
        replaceRow.spacing = 6
        replaceRow.isHidden = true

        let container = NSStackView(views: [topRow, replaceRow])
        container.orientation = .vertical
        container.alignment = .width
        container.spacing = 6
        container.translatesAutoresizingMaskIntoConstraints = false
        addSubview(container)

        NSLayoutConstraint.activate([
            container.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            container.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -7),
            container.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            container.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10)
        ])
    }

    private func configureToggleButton(_ btn: NSButton, title: String, tooltip: String) {
        btn.title = title
        btn.setButtonType(.pushOnPushOff)
        btn.bezelStyle = .rounded
        btn.controlSize = .small
        btn.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .medium)
        btn.toolTip = tooltip
        btn.target = self
        btn.action = #selector(handleOptionChanged)
    }

    private func configureIconButton(_ btn: NSButton, symbol: String, tooltip: String, action: Selector) {
        btn.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip)
        btn.bezelStyle = .texturedRounded
        btn.controlSize = .small
        btn.isBordered = false
        btn.toolTip = tooltip
        btn.target = self
        btn.action = action
    }

    private func updateReplaceVisibility() {
        replaceRow.isHidden = !(supportsReplace && isReplaceVisible)
    }

    public func updateMatchCount(currentIndex: Int?, total: Int) {
        if searchField.stringValue.isEmpty {
            countLabel.stringValue = ""
            countLabel.textColor = .secondaryLabelColor
        } else if total == 0 {
            countLabel.stringValue = L("No matches")
            countLabel.textColor = .systemRed
        } else {
            let idx = (currentIndex ?? 0) + 1
            countLabel.stringValue = "\(idx) / \(total)"
            countLabel.textColor = .secondaryLabelColor
        }
    }

    public func focusSearchField(initialText: String? = nil) {
        if let text = initialText, !text.isEmpty {
            searchField.stringValue = text
            notifyQueryChanged()
        }
        window?.makeFirstResponder(searchField)
        searchField.currentEditor()?.selectAll(nil)
    }

    private func notifyQueryChanged() {
        onQueryChanged?(searchField.stringValue, isCaseSensitive, isRegexEnabled)
    }

    @objc private func handleOptionChanged() {
        notifyQueryChanged()
    }

    @objc private func handlePrev() {
        onFindPrevious?()
    }

    @objc private func handleNext() {
        onFindNext?()
    }

    @objc private func handleReplaceOne() {
        onReplaceCurrent?(replaceField.stringValue)
    }

    @objc private func handleReplaceAll() {
        onReplaceAll?(replaceField.stringValue)
    }

    @objc private func handleClose() {
        onClose?()
    }

    // MARK: - NSTextFieldDelegate

    public func controlTextDidChange(_ obj: Notification) {
        guard let field = obj.object as? NSTextField, field === searchField else { return }
        notifyQueryChanged()
    }

    public func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            let shift = NSApp.currentEvent?.modifierFlags.contains(.shift) ?? false
            if control === replaceField {
                onReplaceCurrent?(replaceField.stringValue)
            } else if shift {
                onFindPrevious?()
            } else {
                onFindNext?()
            }
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            onClose?()
            return true
        }
        return false
    }
}
