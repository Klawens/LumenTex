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
    private let wordButton = NSButton()
    private let preserveButton = NSButton()
    private let projectButton = NSButton()
    private let expandButton = NSButton()
    var projectBusy = false {
        didSet {
            projectButton.isEnabled = !projectBusy
            projectButton.title = projectBusy ? "…" : L("Project…")
        }
    }
    public var onProject: (() -> Void)?
    var isWholeWord: Bool { wordButton.state == .on }
    var preservesCase: Bool { preserveButton.state == .on }
    func sourceSearch() throws -> SourceSearch {
        try SourceSearch(query, sensitive: isCaseSensitive, whole: isWholeWord,
                         regex: isRegexEnabled, preserve: preservesCase)
    }
    func showError(_ error: Error) {
        let message: String
        switch error {
        case SourceSearch.Failure.timeout: message = L("Regex timed out")
        case SourceSearch.Failure.invalidGroup: message = L("Invalid group")
        case SourceSearch.Failure.tooMany: message = L("Too many matches")
        case SourceSearch.Failure.changed: message = L("Source changed. Search again.")
        default: message = L("Invalid regex")
        }
        countLabel.stringValue = message
        countLabel.toolTip = message
        countLabel.textColor = .systemRed
    }
    private let prevButton = NSButton()
    private let nextButton = NSButton()
    private let closeButton = NSButton()
    private let replaceRow = NSStackView()
    private let topRow = NSStackView()
    private var compact = false

    public override func layout() {
        super.layout()
        guard supportsReplace, bounds.width > 0 else { return }
        let narrow = bounds.width < 408
        if compact != narrow {
            compact = narrow
            for button in [projectButton, replaceOneButton, replaceAllButton] {
                button.imagePosition = narrow ? .imageOnly : .noImage
            }
        }
        let tight = bounds.width < 342
        if prevButton.isHidden != tight {
            topRow.spacing = tight ? 2 : 6
            prevButton.isHidden = tight
            nextButton.isHidden = tight
        }
    }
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
        countLabel.lineBreakMode = .byTruncatingTail
        countLabel.setContentCompressionResistancePriority(.init(490), for: .horizontal)
        countLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 105).isActive = true
        if supportsReplace {
            let minimum = searchField.widthAnchor.constraint(greaterThanOrEqualToConstant: 64)
            minimum.priority = .init(755)
            minimum.isActive = true
        }

        configureToggleButton(caseButton, title: "Aa", tooltip: L("Case Sensitive"))
        configureToggleButton(regexButton, title: ".*", tooltip: L("Regular Expression"))
        configureToggleButton(wordButton, title: "ab", tooltip: L("Whole word"))
        configureToggleButton(preserveButton, title: "AB", tooltip: L("Preserve case"))
        configureIconButton(expandButton, symbol: "chevron.down", tooltip: L("Replace"), action: #selector(toggleReplace))
        projectButton.title = L("Project…")
        projectButton.toolTip = L("Find and replace in project")
        projectButton.controlSize = .small
        projectButton.target = self
        projectButton.action = #selector(project)
        for b in [wordButton, regexButton, expandButton] { b.isHidden = !supportsReplace }

        configureIconButton(prevButton, symbol: "chevron.up", tooltip: L("Previous Match (⇧⌘G)"), action: #selector(handlePrev))
        configureIconButton(nextButton, symbol: "chevron.down", tooltip: L("Next Match (⌘G)"), action: #selector(handleNext))
        configureIconButton(closeButton, symbol: "xmark", tooltip: L("Close (Esc)"), action: #selector(handleClose))

        topRow.setViews([
            expandButton, searchField,
            countLabel,
            caseButton, wordButton,
            regexButton,
            prevButton,
            nextButton,
            closeButton
        ], in: .leading)
        topRow.orientation = .horizontal
        topRow.alignment = .centerY
        topRow.spacing = 6

        // Replace row (editor only)
        replaceField.placeholderString = L("Replace with...")
        replaceField.font = NSFont.systemFont(ofSize: 12.5)
        replaceField.bezelStyle = .roundedBezel
        replaceField.delegate = self
        replaceField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        replaceField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        replaceField.toolTip = L("Regex groups: $1, $2 · $$ = $")

        replaceOneButton.bezelStyle = .rounded
        replaceOneButton.controlSize = .small
        replaceOneButton.target = self
        replaceOneButton.action = #selector(handleReplaceOne)

        replaceAllButton.toolTip = L("Replace all in current file")
        replaceAllButton.bezelStyle = .rounded
        replaceAllButton.controlSize = .small
        replaceAllButton.target = self
        replaceAllButton.action = #selector(handleReplaceAll)

        replaceOneButton.toolTip = L("Replace")
        for (button, symbol) in [(projectButton, "folder"), (replaceOneButton, "arrow.right"),
                                 (replaceAllButton, "arrow.right.to.line")] {
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: button.toolTip)
            button.imagePosition = .noImage
        }
        replaceRow.setViews([replaceField, preserveButton, replaceOneButton, replaceAllButton, projectButton], in: .leading)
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
        btn.widthAnchor.constraint(greaterThanOrEqualToConstant: 29).isActive = true
        btn.bezelStyle = .rounded
        btn.controlSize = .small
        btn.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .medium)
        btn.toolTip = tooltip
        btn.setAccessibilityLabel(tooltip)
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

    @objc private func project() { onProject?() }
    @objc private func toggleReplace() { isReplaceVisible.toggle() }

    private func updateReplaceVisibility() {
        expandButton.image = NSImage(systemSymbolName: isReplaceVisible ? "chevron.down" : "chevron.right", accessibilityDescription: L("Replace"))
        replaceRow.isHidden = !(supportsReplace && isReplaceVisible)
    }

    public func updateMatchCount(currentIndex: Int?, total: Int) {
        countLabel.toolTip = nil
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

    @objc private func handleOptionChanged(_ button: NSButton) {
        button.contentTintColor = button.state == .on ? .systemBlue : .labelColor
        button.bezelColor = button.state == .on ? .systemBlue : nil
        if button !== preserveButton { notifyQueryChanged() }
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
