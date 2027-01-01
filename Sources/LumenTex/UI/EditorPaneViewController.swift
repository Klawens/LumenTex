import AppKit
import LumenTexCore

public final class EditorDocumentTab {
    public var url: URL
    public var content: String { didSet { updateDirty() } }
    public var savedContent: String { didSet { updateDirty() } }
    public var lastDiskFingerprint: FileFingerprint?
    public var lastPromptedFingerprint: FileFingerprint?
    public var selectedRange: NSRange = NSRange(location: 0, length: 0)
    public var scrollOrigin: NSPoint = .zero
    public var kind: FileKind { FileKind.detect(for: url) }
    public private(set) var isDirty = false

    // A single literal comparison preserves differences in Unicode normalization.
    private func updateDirty() {
        let current = content as NSString
        isDirty = current.length != (savedContent as NSString).length ||
            current.compare(savedContent, options:.literal) != .orderedSame
    }

    public init(url: URL, content: String) {
        self.url = url.standardizedFileURL
        self.content = content
        self.savedContent = content
        self.lastDiskFingerprint = FileFingerprint.capture(at: self.url)
    }
}

public protocol EditorPaneDelegate: AnyObject {
    func editorPane(_ pane: EditorPaneViewController, didChangeActiveDocument url: URL?, content: String)
    func editorPane(_ pane: EditorPaneViewController, didSaveDocument url: URL)
    func editorPane(_ pane: EditorPaneViewController, didReloadExternallyModifiedDocument url: URL)
    func editorPane(_ pane: EditorPaneViewController, didRequestForwardSync url: URL, line: Int)
    func editorPane(_ pane: EditorPaneViewController, didSelectDiagnostic diagnostic: BuildDiagnostic)
    func editorPane(_ pane: EditorPaneViewController, didRequestInstallMissingPackages files: [String])
}

public final class EditorPaneViewController: NSViewController, NSTextViewDelegate, NSTableViewDataSource, NSTableViewDelegate {
    public weak var delegate: EditorPaneDelegate?

    public private(set) var openTabs: [EditorDocumentTab] = []
    public private(set) var activeTabIndex: Int? = nil

    public var activeTab: EditorDocumentTab? {
        guard let idx = activeTabIndex, openTabs.indices.contains(idx) else { return nil }
        return openTabs[idx]
    }

    // UI elements
    private let tabBarBg = NSView()
    private let tabBarScroll = NSScrollView()
    private let tabStack = NSStackView()
    public let findBar = FindBarView(supportsReplace: true, placeholder: L("Find in file (⌘F)..."))
    private let editorContainer = NSView()
    private let editorScrollView = NSScrollView()
    private var textStorage: NSTextStorage!
    private var layoutManager: NSLayoutManager!
    public private(set) var textView: CodeTextView!
    private var gutterView: LineNumberGutterView!
    private var gutterWidthConstraint: NSLayoutConstraint!
    private let emptyStateView = NSView()
    private let emptyTitleLabel = NSTextField(labelWithString: L("Open a Manuscript"))
    private let emptySubtitleLabel = NSTextField(labelWithString: L("Choose a LaTeX project folder (⌘O) or select a source file from the sidebar."))
    private var editorTopToFindConstraint: NSLayoutConstraint!
    private var editorTopToTabsConstraint: NSLayoutConstraint!

    // Bottom Build Log / Diagnostics drawer
    private let verticalSplit = NSSplitView()
    private let topContainer = NSView()
    private let logContainer = NSView()
    private let logModeControl = NSSegmentedControl(labels: [L("Issues"), L("Build Log")], trackingMode: .selectOne, target: nil, action: nil)
    private let logSummaryLabel = NSTextField(labelWithString: L("Ready"))
    private let installMissingBtn = NSButton(title: L("Install Missing Package"), target: nil, action: nil)
    private var currentMissingFiles: [String] = []
    private let issuesScroll = NSScrollView()
    private let issuesTable = NSTableView()
    private let rawLogScroll = NSScrollView()
    private let rawLogView = NSTextView()
    public private(set) var isLogDrawerVisible = false
    private var openedForFailure = false

    private let spellQueue = DispatchQueue(label: "com.lumentex.spellcheck", qos: .utility)
    private var spellGeneration: Int = 0

    private var diagnostics: [BuildDiagnostic] = []
    private var searchMatches: [NSRange] = []
    private var currentMatchIndex: Int? = nil
    private let syntaxQueue = DispatchQueue(label: "com.lumentex.syntax", qos: .userInitiated)
    private var highlightedText = ""
    private var syntaxRevision = 0
    private var highlightDebounceWorkItem: DispatchWorkItem?
    private var analysisDebounceWorkItem: DispatchWorkItem?
    private var isProgrammaticTextChange = false
    private var isShowingExternalConflictPrompt = false

    // Project intelligence & popovers
    private var bibEntries: [BibEntry] = []
    private var projectLabels: [String] = []
    private var figurePaths: [String] = []
    private var texPaths: [String] = []
    private var customMathMacros: String = ""
    private var macroSourceURL: URL?

    private let autocompletePopup = AutocompletePopupController()
    private let equationPopoverVC = EquationPopoverController()
    private let diagnosticPopover = NSPopover()
    private var activeHoverSpan: MathSpan?
    private let referenceQueue = DispatchQueue(label:"com.lumentex.ref",qos:.userInitiated)
    private var referenceWork: DispatchWorkItem?
    private var previewGeneration = 0

    public override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 640, height: 700))
        view.wantsLayer = true
        setupUI()
        observeSettings()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func observeSettings() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(applyEditorSettings),
            name: AppSettings.didChangeNotification,
            object: nil
        )
    }

    private func setupUI() {
        verticalSplit.isVertical = false
        verticalSplit.dividerStyle = .thin
        verticalSplit.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(verticalSplit)
        NSLayoutConstraint.activate([
            verticalSplit.topAnchor.constraint(equalTo: view.topAnchor),
            verticalSplit.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            verticalSplit.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            verticalSplit.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        setupTopEditorArea()
        setupLogDrawer()

        verticalSplit.addArrangedSubview(topContainer)
        verticalSplit.addArrangedSubview(logContainer)
        logContainer.isHidden = true
    }

    private func setupTopEditorArea() {
        topContainer.wantsLayer = true

        // Tab bar (layer-backed so macOS 27 compositing keeps it crisp above the editor)
        tabBarBg.wantsLayer = true
        tabBarBg.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        tabBarBg.translatesAutoresizingMaskIntoConstraints = false

        tabBarScroll.drawsBackground = false
        tabBarScroll.wantsLayer = true
        tabBarScroll.hasHorizontalScroller = false
        tabBarScroll.hasVerticalScroller = false
        tabBarScroll.translatesAutoresizingMaskIntoConstraints = false

        tabStack.orientation = .horizontal
        tabStack.alignment = .centerY
        tabStack.spacing = 4
        tabStack.edgeInsets = NSEdgeInsets(top: 0, left: 8, bottom: 0, right: 8)
        tabStack.translatesAutoresizingMaskIntoConstraints = false
        tabBarScroll.documentView = tabStack

        tabBarBg.addSubview(tabBarScroll)
        let tabSep = NSBox()
        tabSep.boxType = .separator
        tabSep.translatesAutoresizingMaskIntoConstraints = false
        tabBarBg.addSubview(tabSep)

        NSLayoutConstraint.activate([
            tabBarBg.heightAnchor.constraint(equalToConstant: 39),
            tabBarScroll.topAnchor.constraint(equalTo: tabBarBg.topAnchor),
            tabBarScroll.bottomAnchor.constraint(equalTo: tabBarBg.bottomAnchor),
            tabBarScroll.leadingAnchor.constraint(equalTo: tabBarBg.leadingAnchor),
            tabBarScroll.trailingAnchor.constraint(equalTo: tabBarBg.trailingAnchor),
            tabSep.leadingAnchor.constraint(equalTo: tabBarBg.leadingAnchor),
            tabSep.trailingAnchor.constraint(equalTo: tabBarBg.trailingAnchor),
            tabSep.bottomAnchor.constraint(equalTo: tabBarBg.bottomAnchor)
        ])

        // Find Bar
        findBar.isHidden = true
        findBar.onQueryChanged = { [weak self] _, _, _ in self?.performSearch(jumpToFirst: true) }
        findBar.onFindNext = { [weak self] in self?.findNext() }
        findBar.onFindPrevious = { [weak self] in self?.findPrevious() }
        findBar.onReplaceCurrent = { [weak self] replacement in self?.replaceCurrentMatch(with: replacement) }
        findBar.onProject = { [weak self] in self?.previewProjectSearch() }
        findBar.onReplaceAll = { [weak self] replacement in self?.replaceAllMatches(with: replacement) }
        findBar.onClose = { [weak self] in self?.hideFindBar() }

        // Side-by-side Gutter + ScrollView container (pure layer-backed, zero NSRulerView glitches!)
        editorContainer.wantsLayer = true
        editorContainer.clipsToBounds = true
        editorContainer.layer?.masksToBounds = true
        editorContainer.translatesAutoresizingMaskIntoConstraints = false

        editorScrollView.wantsLayer = true
        editorScrollView.contentView.wantsLayer = true
        editorScrollView.hasVerticalScroller = true
        editorScrollView.hasHorizontalScroller = true
        editorScrollView.autohidesScrollers = true
        editorScrollView.borderType = .noBorder
        editorScrollView.translatesAutoresizingMaskIntoConstraints = false

        textStorage = NSTextStorage()
        NotificationCenter.default.addObserver(self, selector: #selector(trackSyntaxDamage(_:)),
            name: NSTextStorage.didProcessEditingNotification, object: textStorage)
        layoutManager = NSLayoutManager()
        textStorage.addLayoutManager(layoutManager)
        let textContainer = NSTextContainer(size: NSSize(width: 600, height: CGFloat.greatestFiniteMagnitude))
        textContainer.widthTracksTextView = true
        layoutManager.addTextContainer(textContainer)

        textView = CodeTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 600), textContainer: textContainer)
        textView.wantsLayer = true
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.delegate = self
        textView.onRequestForwardSync = { [weak self] line in
            guard let self = self, let tab = self.activeTab else { return }
            self.delegate?.editorPane(self, didRequestForwardSync: tab.url, line: line)
        }
        textView.onRequestAutocomplete = { [weak self] in self?.triggerAutocomplete() }
        textView.onDismissAutocomplete = { [weak self] in self?.autocompletePopup.dismiss() }
        textView.onMoveAutocompleteSelection = { [weak self] delta in
            self?.autocompletePopup.moveSelection(delta: delta) ?? false
        }
        textView.onCommitAutocomplete = { [weak self] in
            self?.autocompletePopup.commitSelected() ?? false
        }
        textView.onHoverReference = { [weak self] hit, rect in
            self?.showReference(hit, anchor:rect)
        }
        textView.onHoverMathSpan = { [weak self] span, rect in
            self?.handleHoverMathSpan(span, anchorRect: rect)
        }
        textView.onFoldStateChanged = { [weak self] in
            guard let self = self else { return }
            self.gutterView.foldedStartLines = self.textView.foldedStartLines
            self.gutterView.invalidate()
        }
        textView.onSpellWordChanged = { [weak self] in
            self?.scheduleAnalysisAndDecorations()
        }

        autocompletePopup.onSelect = { [weak self] item, range in
            self?.applyCompletion(item, replaceRange: range)
        }

        textView.isOverPreviewCard = { [weak self] in self?.equationPopoverVC.isOverCard($0) ?? false }
        textView.isOverPreviewAnchor = { [weak self] in self?.equationPopoverVC.isOverAnchor($0) ?? false }
        textView.onDismissPreview = { [weak self] in self?.resetEquationPreview() }
        NotificationCenter.default.addObserver(self, selector: #selector(previewBoundsChanged(_:)),
            name: NSView.boundsDidChangeNotification, object: editorScrollView.contentView)
        NotificationCenter.default.addObserver(self, selector: #selector(previewWindowResigned(_:)),
            name: NSWindow.didResignKeyNotification, object: nil)

        diagnosticPopover.behavior = .transient

        editorScrollView.documentView = textView

        gutterView = LineNumberGutterView(textView: textView, scrollView: editorScrollView)
        textView.lineGutter = gutterView
        gutterView.onToggleFold = { [weak self] startLine in
            self?.textView.toggleFold(atStartLine: startLine)
        }
        gutterView.onClickDiagnostic = { [weak self] line, diags, rect in
            self?.showDiagnosticPopover(line: line, diagnostics: diags, rect: rect)
        }
        gutterWidthConstraint = gutterView.widthAnchor.constraint(equalToConstant: gutterView.gutterWidth)
        gutterView.onWidthChanged = { [weak self] newW in
            self?.gutterWidthConstraint.constant = newW
            self?.syncTextContainerWidth()
        }

        editorContainer.addSubview(gutterView)
        editorContainer.addSubview(editorScrollView)

        NSLayoutConstraint.activate([
            gutterView.topAnchor.constraint(equalTo: editorContainer.topAnchor),
            gutterView.bottomAnchor.constraint(equalTo: editorContainer.bottomAnchor),
            gutterView.leadingAnchor.constraint(equalTo: editorContainer.leadingAnchor),
            gutterWidthConstraint,

            editorScrollView.topAnchor.constraint(equalTo: editorContainer.topAnchor),
            editorScrollView.bottomAnchor.constraint(equalTo: editorContainer.bottomAnchor),
            editorScrollView.leadingAnchor.constraint(equalTo: gutterView.trailingAnchor),
            editorScrollView.trailingAnchor.constraint(equalTo: editorContainer.trailingAnchor)
        ])

        setupEmptyState()

        topContainer.addSubview(tabBarBg)
        topContainer.addSubview(findBar)
        topContainer.addSubview(editorContainer)
        topContainer.addSubview(emptyStateView)

        editorTopToTabsConstraint = editorContainer.topAnchor.constraint(equalTo: tabBarBg.bottomAnchor)
        editorTopToFindConstraint = editorContainer.topAnchor.constraint(equalTo: findBar.bottomAnchor)

        NSLayoutConstraint.activate([
            tabBarBg.topAnchor.constraint(equalTo: topContainer.topAnchor),
            tabBarBg.leadingAnchor.constraint(equalTo: topContainer.leadingAnchor),
            tabBarBg.trailingAnchor.constraint(equalTo: topContainer.trailingAnchor),

            findBar.topAnchor.constraint(equalTo: tabBarBg.bottomAnchor),
            findBar.leadingAnchor.constraint(equalTo: topContainer.leadingAnchor),
            findBar.trailingAnchor.constraint(equalTo: topContainer.trailingAnchor),

            editorTopToTabsConstraint,
            editorContainer.bottomAnchor.constraint(equalTo: topContainer.bottomAnchor),
            editorContainer.leadingAnchor.constraint(equalTo: topContainer.leadingAnchor),
            editorContainer.trailingAnchor.constraint(equalTo: topContainer.trailingAnchor),

            emptyStateView.topAnchor.constraint(equalTo: tabBarBg.bottomAnchor),
            emptyStateView.bottomAnchor.constraint(equalTo: topContainer.bottomAnchor),
            emptyStateView.leadingAnchor.constraint(equalTo: topContainer.leadingAnchor),
            emptyStateView.trailingAnchor.constraint(equalTo: topContainer.trailingAnchor)
        ])

        applyEditorSettings()
        updateEmptyStateVisibility()
    }

    public override func viewDidLayout() {
        super.viewDidLayout()
        syncTextContainerWidth()
    }

    private func syncTextContainerWidth() {
        guard let tc = textView?.textContainer else { return }
        let contentW = editorScrollView.contentSize.width
        guard contentW > 60 else { return }
        if AppSettings.shared.softWrap {
            tc.widthTracksTextView = true
            if abs(textView.frame.size.width - contentW) > 1 {
                var f = textView.frame
                f.size.width = contentW
                textView.frame = f
            }
            if abs(tc.containerSize.width - contentW) > 1 {
                tc.containerSize = NSSize(width: contentW, height: CGFloat.greatestFiniteMagnitude)
                layoutManager.ensureLayout(for: tc)
            }
        }
    }

    private func setupEmptyState() {
        emptyStateView.translatesAutoresizingMaskIntoConstraints = false
        emptyStateView.wantsLayer = true
        emptyStateView.layer?.backgroundColor = NSColor.textBackgroundColor.cgColor

        emptyTitleLabel.font = TexTypography.editorialHeading(sizeDelta: 5, weight: .semibold)
        emptyTitleLabel.textColor = .secondaryLabelColor
        emptyTitleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        emptySubtitleLabel.font = TexTypography.uiFont(sizeDelta: -0.5)
        emptySubtitleLabel.textColor = .tertiaryLabelColor
        emptySubtitleLabel.lineBreakMode = .byTruncatingTail
        emptySubtitleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let vstack = NSStackView(views: [emptyTitleLabel, emptySubtitleLabel])
        vstack.orientation = .vertical
        vstack.alignment = .centerX
        vstack.spacing = 8
        vstack.translatesAutoresizingMaskIntoConstraints = false
        emptyStateView.addSubview(vstack)

        NSLayoutConstraint.activate([
            vstack.centerXAnchor.constraint(equalTo: emptyStateView.centerXAnchor),
            vstack.centerYAnchor.constraint(equalTo: emptyStateView.centerYAnchor),
            vstack.leadingAnchor.constraint(greaterThanOrEqualTo: emptyStateView.leadingAnchor, constant: 16),
            vstack.trailingAnchor.constraint(lessThanOrEqualTo: emptyStateView.trailingAnchor, constant: -16)
        ])
    }

    private func setupLogDrawer() {
        logContainer.translatesAutoresizingMaskIntoConstraints = false

        let header = NSView()
        header.wantsLayer = true
        header.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        header.translatesAutoresizingMaskIntoConstraints = false

        logModeControl.selectedSegment = 0
        logModeControl.segmentStyle = .rounded
        logModeControl.controlSize = .small
        logModeControl.target = self
        logModeControl.action = #selector(logModeChanged)

        logSummaryLabel.font = TexTypography.uiFont(sizeDelta: -1.0)
        logSummaryLabel.textColor = .secondaryLabelColor
        logSummaryLabel.lineBreakMode = .byTruncatingTail
        logSummaryLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        installMissingBtn.bezelStyle = .rounded
        installMissingBtn.controlSize = .small
        installMissingBtn.contentTintColor = .controlAccentColor
        installMissingBtn.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        installMissingBtn.target = self
        installMissingBtn.action = #selector(handleInstallMissingPackages)
        installMissingBtn.isHidden = true

        let closeBtn = NSButton()
        closeBtn.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: L("Hide Log"))
        closeBtn.isBordered = false
        closeBtn.target = self
        closeBtn.action = #selector(hideLogDrawer)

        let hstack = NSStackView(views: [logModeControl, logSummaryLabel, installMissingBtn, NSView(), closeBtn])
        hstack.orientation = .horizontal
        hstack.alignment = .centerY
        hstack.spacing = 10
        hstack.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(hstack)

        let sep = NSBox()
        sep.boxType = .separator
        sep.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(sep)

        NSLayoutConstraint.activate([
            header.heightAnchor.constraint(equalToConstant: 28),
            hstack.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 8),
            hstack.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -8),
            hstack.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            sep.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            sep.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            sep.bottomAnchor.constraint(equalTo: header.bottomAnchor)
        ])

        // Issues table
        let sevCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("severity"))
        sevCol.title = ""
        sevCol.width = 24
        let locCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("location"))
        locCol.title = L("File : Line")
        locCol.width = 160
        let msgCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("message"))
        msgCol.title = L("Message")
        msgCol.width = 400
        issuesTable.addTableColumn(sevCol)
        issuesTable.addTableColumn(locCol)
        issuesTable.addTableColumn(msgCol)
        issuesTable.headerView = nil
        issuesTable.rowHeight = 22
        issuesTable.usesAlternatingRowBackgroundColors = true
        issuesTable.dataSource = self
        issuesTable.delegate = self
        issuesTable.target = self
        issuesTable.action = #selector(handleIssueRowClick)
        issuesScroll.documentView = issuesTable
        issuesScroll.hasVerticalScroller = true
        issuesScroll.borderType = .noBorder
        issuesScroll.translatesAutoresizingMaskIntoConstraints = false

        // Raw log text view
        rawLogView.isEditable = false
        rawLogView.isSelectable = true
        rawLogView.font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
        rawLogView.textContainerInset = NSSize(width: 8, height: 6)
        rawLogView.autoresizingMask = [.width]
        rawLogScroll.documentView = rawLogView
        rawLogScroll.hasVerticalScroller = true
        rawLogScroll.borderType = .noBorder
        rawLogScroll.translatesAutoresizingMaskIntoConstraints = false
        rawLogScroll.isHidden = true

        logContainer.addSubview(header)
        logContainer.addSubview(issuesScroll)
        logContainer.addSubview(rawLogScroll)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: logContainer.topAnchor),
            header.leadingAnchor.constraint(equalTo: logContainer.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: logContainer.trailingAnchor),

            issuesScroll.topAnchor.constraint(equalTo: header.bottomAnchor),
            issuesScroll.bottomAnchor.constraint(equalTo: logContainer.bottomAnchor),
            issuesScroll.leadingAnchor.constraint(equalTo: logContainer.leadingAnchor),
            issuesScroll.trailingAnchor.constraint(equalTo: logContainer.trailingAnchor),

            rawLogScroll.topAnchor.constraint(equalTo: header.bottomAnchor),
            rawLogScroll.bottomAnchor.constraint(equalTo: logContainer.bottomAnchor),
            rawLogScroll.leadingAnchor.constraint(equalTo: logContainer.leadingAnchor),
            rawLogScroll.trailingAnchor.constraint(equalTo: logContainer.trailingAnchor)
        ])
    }

    // MARK: - Settings & Highlighting

    @objc public func applyEditorSettings() {
        let font = currentEditorFont()
        let theme = currentEditorTheme()
        textView.font = font
        textView.theme = theme
        gutterView.theme = theme
        tabBarBg.layer?.backgroundColor = theme.gutterBackground.cgColor
        editorScrollView.backgroundColor = theme.background
        editorScrollView.drawsBackground = true
        emptyStateView.layer?.backgroundColor = theme.background.cgColor
        emptyTitleLabel.font = TexTypography.editorialHeading(sizeDelta: 5, weight: .semibold)
        emptySubtitleLabel.font = TexTypography.uiFont(sizeDelta: -0.5)
        logSummaryLabel.font = TexTypography.uiFont(sizeDelta: -1.0)

        let softWrap = AppSettings.shared.softWrap
        if let tc = textView.textContainer {
            if softWrap {
                tc.widthTracksTextView = true
                let safeW = max(editorScrollView.contentSize.width, 400)
                tc.containerSize = NSSize(width: safeW, height: CGFloat.greatestFiniteMagnitude)
                textView.isHorizontallyResizable = false
            } else {
                tc.widthTracksTextView = false
                tc.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
                textView.isHorizontallyResizable = true
            }
        }
        rebuildTabBar()
        issuesTable.reloadData()
        applySyntaxHighlightingNow()
        refreshFoldRegionsAndDecorations()
        syncTextContainerWidth()
        gutterView.invalidate()
    }

    private func currentEditorFont() -> NSFont {
        TexTypography.editorFont()
    }

    private func isSystemDarkMode() -> Bool {
        view.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    private func currentEditorTheme() -> EditorTheme {
        EditorTheme.resolve(AppSettings.shared.editorThemeID, systemIsDark: isSystemDarkMode())
    }

    private func applySyntaxHighlightingNow(range: NSRange? = nil, matches: [[NSRange]]? = nil) {
        syntaxRevision += 1
        highlightDebounceWorkItem?.cancel()
        guard let storage = textView.textStorage, let tab = activeTab else { return }
        highlightedText = storage.string
        let selected = textView.selectedRange()
        let undoMgr = textView.undoManager
        let theme = currentEditorTheme()
        undoMgr?.disableUndoRegistration()
        SyntaxHighlighter.shared.applyHighlighting(
            to: storage,
            kind: tab.kind,
            font: currentEditorFont(),
            theme: theme, range: range, matches: matches
        )
        undoMgr?.enableUndoRegistration()
        if NSMaxRange(selected) <= (storage.string as NSString).length {
            textView.setSelectedRange(selected)
        }
        // Re-apply search match highlights if find bar is visible
        if !findBar.isHidden && !findBar.query.isEmpty {
            performSearch(jumpToFirst: false)
        }
    }

    /// A text diff cannot see unchanged context whose attributes were replaced.
    /// Record the actual TextKit damage, including paste, undo and redo.
    @objc private func trackSyntaxDamage(_ note: Notification) {
        guard let storage = note.object as? NSTextStorage, storage.editedMask.contains(.editedCharacters),
              SyntaxHighlighter.replacesMultipleLines(storage.mutableString, range: storage.editedRange)
        else { return }
        highlightedText = ""
    }

    private func scheduleSyntaxHighlighting() {
        highlightDebounceWorkItem?.cancel()
        guard let tab = activeTab else { return }
        syntaxRevision += 1
        let revision = syntaxRevision, previous = highlightedText, current = textView.string, kind = tab.kind
        let work = DispatchWorkItem { [weak self] in
            let ns = current as NSString
            let range = kind == .latex ? SyntaxHighlighter.affectedRange(previous: previous, current: current)
                : NSRange(location: 0, length: ns.length)
            let fragment = ns.substring(with: range)
            let matches = SyntaxHighlighter.shared.rules(for: kind).map {
                $0.regex.matches(in: fragment, range: NSRange(location: 0, length: range.length)).map(\.range)
            }
            DispatchQueue.main.async {
                guard let self, self.syntaxRevision == revision, self.activeTab === tab,
                      self.textView.string.utf8.elementsEqual(current.utf8) else { return }
                self.applySyntaxHighlightingNow(range: range, matches: matches)
            }
        }
        highlightDebounceWorkItem = work
        syntaxQueue.asyncAfter(deadline: .now() + 0.08, execute: work)
    }

    // MARK: - Tab & File Management

    public func openFile(_ url: URL, line: Int? = nil) {
        let stdURL = url.standardizedFileURL

        // If already open, switch to it
        if let idx = openTabs.firstIndex(where: { $0.url == stdURL }) {
            selectTab(at: idx)
            if let line = line {
                textView.scrollToLine(line, flash: true)
            }
            return
        }

        // Load content from disk
        let content: String
        if let str = try? String(contentsOf: stdURL, encoding: .utf8) {
            content = str
        } else if let str = try? String(contentsOf: stdURL, encoding: .isoLatin1) {
            content = str
        } else {
            return
        }

        saveCurrentTabViewState()
        let tab = EditorDocumentTab(url: stdURL, content: content)
        openTabs.append(tab)
        selectTab(at: openTabs.count - 1)
        if let line = line {
            textView.scrollToLine(line, flash: true)
        }
    }

    public func createNewUntitledFile(in directory: URL) {
        let panel = NSSavePanel()
        panel.directoryURL = directory
        panel.nameFieldStringValue = "untitled.tex"
        panel.title = L("Create New File")
        panel.beginSheetModal(for: view.window!) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            let template = url.pathExtension.lowercased() == "tex"
                ? "\\documentclass{article}\n\\usepackage[utf8]{inputenc}\n\\title{Untitled}\n\\begin{document}\n\\maketitle\n\n\\section{Introduction}\n\n\\end{document}\n"
                : ""
            guard let self else { return }
            if self.openTabs.contains(where: { $0.url == url.standardizedFileURL }) {
                self.openFile(url)
                return
            }
            do {
                try template.write(to:url,atomically:true,encoding:.utf8)
                self.openFile(url)
                self.delegate?.editorPane(self,didSaveDocument:url)
            } catch { NSAlert(error:error).runModal() }
        }
    }

    private func saveCurrentTabViewState() {
        guard let tab = activeTab else { return }
        tab.content = textView.string
        tab.selectedRange = textView.selectedRange()
        tab.scrollOrigin = editorScrollView.contentView.bounds.origin
    }

    public func selectTab(at index: Int) {
        guard openTabs.indices.contains(index) else { return }
        if activeTabIndex == index {
            view.window?.makeFirstResponder(textView)
            return
        }
        saveCurrentTabViewState()
        activeTabIndex = index
        let tab = openTabs[index]

        isProgrammaticTextChange = true
        autocompletePopup.dismiss()
        resetEquationPreview()
        textView.unfoldAll()
        textView.fileKind = tab.kind
        textView.string = tab.content
        textView.undoManager?.removeAllActions()
        applySyntaxHighlightingNow()
        let len = (tab.content as NSString).length
        let clampedLoc = min(tab.selectedRange.location, len)
        let clampedLen = min(tab.selectedRange.length, len - clampedLoc)
        textView.setSelectedRange(NSRange(location: clampedLoc, length: clampedLen))
        editorScrollView.contentView.scroll(to: tab.scrollOrigin)
        editorScrollView.reflectScrolledClipView(editorScrollView.contentView)
        refreshFoldRegionsAndDecorations()
        syncTextContainerWidth()
        gutterView.invalidate()
        isProgrammaticTextChange = false

        rebuildTabBar()
        updateEmptyStateVisibility()
        textView.needsDisplay = true
        delegate?.editorPane(self, didChangeActiveDocument: tab.url, content: tab.content)
        view.window?.makeFirstResponder(textView)
    }

    public func closeTab(at index: Int) {
        guard openTabs.indices.contains(index) else { return }
        if index == activeTabIndex {
            saveCurrentTabViewState()
        }
        let tab = openTabs[index]
        if tab.isDirty {
            let alert = NSAlert()
            alert.messageText = L("Save changes to “%@”?", tab.url.lastPathComponent)
            alert.informativeText = L("Your changes will be lost if you close without saving.")
            alert.addButton(withTitle: L("Save"))
            alert.addButton(withTitle: L("Don't Save"))
            alert.addButton(withTitle: L("Cancel"))
            let result = alert.runModal()
            if result == .alertThirdButtonReturn { return }
            if result == .alertFirstButtonReturn {
                guard saveTab(tab) else { return }
            }
        }

        openTabs.remove(at: index)
        if let active = activeTabIndex, active != index {
            activeTabIndex = active > index ? active - 1 : active
            rebuildTabBar()
            return
        }
        if openTabs.isEmpty {
            resetEquationPreview()
            activeTabIndex = nil
            isProgrammaticTextChange = true
            textView.string = ""
            isProgrammaticTextChange = false
            rebuildTabBar()
            updateEmptyStateVisibility()
            delegate?.editorPane(self, didChangeActiveDocument: nil, content: "")
        } else {
            let nextIdx = min(index, openTabs.count - 1)
            activeTabIndex = nil
            selectTab(at: nextIdx)
        }
    }

    public func closeActiveTab() {
        guard let idx = activeTabIndex else { return }
        closeTab(at: idx)
    }

    func closeMissingCleanTabs() {
        for i in openTabs.indices.reversed() where !openTabs[i].isDirty && !FileManager.default.fileExists(atPath: openTabs[i].url.path) {
            closeTab(at: i)
        }
    }

    func refreshLanguage(from old: InterfaceLanguage) {
        for area in [emptyStateView, logContainer, findBar] { area.refreshLabels(from: old) }
        rebuildTabBar()
    }

    func discardDirtyTabs() {
        for tab in openTabs where tab.isDirty { tab.content = tab.savedContent }
        if let index = activeTabIndex {
            isProgrammaticTextChange = true
            textView.string = openTabs[index].content
            isProgrammaticTextChange = false
            textView.undoManager?.removeAllActions()
            activeTabIndex = nil
            selectTab(at: index)
        }
        rebuildTabBar()
    }

    public func closeAllTabs() {
        resetEquationPreview()
        openTabs.removeAll()
        activeTabIndex = nil
        isProgrammaticTextChange = true
        textView.string = ""
        isProgrammaticTextChange = false
        rebuildTabBar()
        updateEmptyStateVisibility()
    }

    @discardableResult
    public func saveActiveDocument() -> Bool {
        guard let tab = activeTab else { return false }
        tab.content = textView.string
        let ok = saveTab(tab)
        if ok {
            rebuildTabBar()
            delegate?.editorPane(self, didSaveDocument: tab.url)
        }
        return ok
    }

    public func saveActiveDocumentAs() {
        guard let tab = activeTab, let win = view.window else { return }
        tab.content = textView.string
        let panel = NSSavePanel()
        panel.directoryURL = tab.url.deletingLastPathComponent()
        panel.nameFieldStringValue = tab.url.lastPathComponent
        panel.beginSheetModal(for: win) { [weak self] response in
            guard response == .OK, let url = panel.url, let self = self else { return }
            do {
                if url.standardizedFileURL == tab.url {
                    guard self.saveTab(tab) else { return }
                } else {
                    guard !self.openTabs.contains(where: { $0.url == url.standardizedFileURL }) else {
                        let alert = NSAlert()
                        alert.messageText = L("Close the destination tab before replacing it.")
                        alert.runModal()
                        return
                    }
                    try tab.content.write(to: url, atomically: true, encoding: .utf8)
                }
                tab.url = url.standardizedFileURL
                tab.savedContent = tab.content
                tab.lastDiskFingerprint = FileFingerprint.capture(at: tab.url)
                tab.lastPromptedFingerprint = nil
                self.textView.fileKind = tab.kind
                self.applySyntaxHighlightingNow()
                self.rebuildTabBar()
                self.delegate?.editorPane(self, didSaveDocument: tab.url)
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }

    @discardableResult
    public func saveAllDirtyDocuments() -> Bool {
        if let tab = activeTab {
            tab.content = textView.string
        }
        var allOK = true
        for tab in openTabs where tab.isDirty {
            if !saveTab(tab) {
                allOK = false
            }
        }
        rebuildTabBar()
        return allOK
    }

    public var hasUnsavedChanges: Bool {
        if let tab = activeTab {
            tab.content = textView.string
        }
        return openTabs.contains { $0.isDirty }
    }

    private func saveTab(_ tab: EditorDocumentTab) -> Bool {
        do {
            try DocumentWriter.save(tab.content, to: tab.url, expecting: tab.savedContent)
            tab.savedContent = tab.content
            tab.lastDiskFingerprint = FileFingerprint.capture(at: tab.url)
            tab.lastPromptedFingerprint = nil
            return true
        } catch DocumentWriter.Conflict.changed {
            let alert = NSAlert()
            alert.messageText = L("The file has changed on disk.")
            alert.informativeText = L("Your edits are still open. Use Save As to keep a separate copy, or reload the disk version.")
            alert.addButton(withTitle: L("OK"))
            alert.runModal()
            tab.lastPromptedFingerprint = nil
            return false
        } catch {
            NSAlert(error: error).runModal()
            return false
        }
    }

    // MARK: - External File Change Detection & Auto-Reload

    public func checkOpenTabsForExternalChanges() {
        guard !isShowingExternalConflictPrompt else { return }
        if let active = activeTab {
            active.content = textView.string
        }

        for (idx, tab) in openTabs.enumerated() {
            let action = ExternalChangeEvaluator.evaluate(
                url: tab.url,
                lastKnownFingerprint: tab.lastDiskFingerprint,
                lastPromptedFingerprint: tab.lastPromptedFingerprint,
                savedContent: tab.savedContent,
                isDirty: tab.isDirty
            )

            switch action {
            case .unchanged:
                // Refresh fingerprint if timestamp changed but content stayed identical
                if let fp = FileFingerprint.capture(at: tab.url), !tab.isDirty {
                    tab.lastDiskFingerprint = fp
                }

            case .reloadSilently(let newContent, let fp):
                applyExternalReload(to: tab, tabIndex: idx, newContent: newContent, fingerprint: fp)

            case .promptConflict(let newContent, let fp):
                tab.lastPromptedFingerprint = fp
                promptExternalConflict(for: tab, tabIndex: idx, newContent: newContent, fingerprint: fp)
                return // Show one conflict sheet at a time
            }
        }
    }

    private func applyExternalReload(to tab: EditorDocumentTab, tabIndex: Int, newContent: String, fingerprint: FileFingerprint) {
        tab.content = newContent
        tab.savedContent = newContent
        tab.lastDiskFingerprint = fingerprint
        tab.lastPromptedFingerprint = nil

        if tabIndex == activeTabIndex {
            let savedScroll = editorScrollView.contentView.bounds.origin
            let savedSel = textView.selectedRange()

            isProgrammaticTextChange = true
            textView.unfoldAll()
            resetEquationPreview()
            textView.string = newContent
            textView.undoManager?.removeAllActions()
            applySyntaxHighlightingNow()
            let len = (newContent as NSString).length
            let clampedLoc = min(savedSel.location, len)
            let clampedLen = min(savedSel.length, max(0, len - clampedLoc))
            textView.setSelectedRange(NSRange(location: clampedLoc, length: clampedLen))
            editorScrollView.contentView.scroll(to: savedScroll)
            editorScrollView.reflectScrolledClipView(editorScrollView.contentView)
            refreshFoldRegionsAndDecorations()
            syncTextContainerWidth()
            gutterView.invalidate()
            isProgrammaticTextChange = false

            delegate?.editorPane(self, didChangeActiveDocument: tab.url, content: newContent)
        }

        rebuildTabBar()
        delegate?.editorPane(self, didReloadExternallyModifiedDocument: tab.url)
    }

    private func promptExternalConflict(for tab: EditorDocumentTab, tabIndex: Int, newContent: String, fingerprint: FileFingerprint) {
        guard let win = view.window else { return }
        isShowingExternalConflictPrompt = true

        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = L("%@ changed outside LumenTex", tab.url.lastPathComponent)
        alert.informativeText = L("This file has unsaved edits in LumenTex and a newer version was saved on disk. Reloading will replace your unsaved changes.")
        alert.addButton(withTitle: L("Keep My Changes"))
        alert.addButton(withTitle: L("Reload from Disk"))

        alert.beginSheetModal(for: win) { [weak self] response in
            guard let self = self else { return }
            self.isShowingExternalConflictPrompt = false
            guard self.openTabs.indices.contains(tabIndex), self.openTabs[tabIndex] === tab, FileFingerprint.capture(at: tab.url) == fingerprint else { return }
            if response == .alertSecondButtonReturn {
                self.applyExternalReload(to: tab, tabIndex: tabIndex, newContent: newContent, fingerprint: fingerprint)
            } else {
                // Remember disk fingerprint so we don't re-prompt until another external change occurs
                tab.lastPromptedFingerprint = fingerprint
            }
        }
    }

    private func updateEmptyStateVisibility() {
        let hasTab = activeTab != nil
        emptyStateView.isHidden = hasTab
        editorScrollView.isHidden = false
    }

    private func rebuildTabBar() {
        for sub in tabStack.arrangedSubviews {
            tabStack.removeArrangedSubview(sub)
            sub.removeFromSuperview()
        }

        for (idx, tab) in openTabs.enumerated() {
            let isActive = (idx == activeTabIndex)
            let pill = makeTabPill(index: idx, tab: tab, isActive: isActive)
            tabStack.addArrangedSubview(pill)
        }
    }

    private func makeTabPill(index: Int, tab: EditorDocumentTab, isActive: Bool) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        if isActive {
            let rule = NSView()
            rule.translatesAutoresizingMaskIntoConstraints = false
            rule.wantsLayer = true
            rule.layer?.backgroundColor = NSColor(srgbRed: 0.80, green: 0.19, blue: 0.23, alpha: 1).cgColor
            container.addSubview(rule)
            NSLayoutConstraint.activate([rule.heightAnchor.constraint(equalToConstant: 2),
                rule.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                rule.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                rule.bottomAnchor.constraint(equalTo: container.bottomAnchor)])
        }
        container.translatesAutoresizingMaskIntoConstraints = false

        let theme = currentEditorTheme()
        let title = (tab.isDirty ? "• " : "") + tab.url.lastPathComponent
        let titleBtn = NSButton(title: title, target: self, action: #selector(handleTabClicked(_:)))
        titleBtn.tag = index
        titleBtn.isBordered = false
        titleBtn.font = TexTypography.uiFont(sizeDelta: -0.5, weight: isActive ? .semibold : .regular)
        titleBtn.contentTintColor = isActive ? theme.text : theme.gutterActiveText
        titleBtn.toolTip = tab.url.path

        let closeBtn = NSButton()
        closeBtn.tag = index
        closeBtn.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: L("Close Tab"))
        closeBtn.isBordered = false
        closeBtn.controlSize = .mini
        closeBtn.target = self
        closeBtn.action = #selector(handleTabCloseClicked(_:))
        closeBtn.contentTintColor = theme.gutterText

        let icon = NSImageView(image: NSImage(systemSymbolName: tab.kind == .bibtex ? "books.vertical" : "doc.text", accessibilityDescription: nil) ?? NSImage())
        icon.symbolConfiguration = .init(pointSize: 11, weight: .medium)
        icon.contentTintColor = isActive ? theme.section : theme.gutterText
        let row = NSStackView(views: [icon, titleBtn, closeBtn])
        row.orientation = .horizontal
        row.spacing = 4
        row.alignment = .centerY
        row.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(row)

        NSLayoutConstraint.activate([
            container.heightAnchor.constraint(equalToConstant: 38),
            row.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 8),
            row.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -6),
            row.centerYAnchor.constraint(equalTo: container.centerYAnchor)
        ])

        return container
    }

    @objc private func handleTabClicked(_ sender: NSButton) {
        selectTab(at: sender.tag)
    }

    @objc private func handleTabCloseClicked(_ sender: NSButton) {
        closeTab(at: sender.tag)
    }

    // MARK: - NSTextViewDelegate

    public func textDidChange(_ notification: Notification) {
        guard !isProgrammaticTextChange, let tab = activeTab else { return }
        resetEquationPreview()
        let wasDirty = tab.isDirty
        tab.content = textView.string
        if wasDirty != tab.isDirty {
            rebuildTabBar()
        }
        spellGeneration += 1
        searchMatches.removeAll(keepingCapacity:true)
        currentMatchIndex = nil
        scheduleSyntaxHighlighting()
        scheduleAnalysisAndDecorations()
        gutterView.invalidate()
        delegate?.editorPane(self, didChangeActiveDocument: tab.url, content: tab.content)
    }

    // MARK: - Find & Replace (⌘F / ⌥⌘F / ⌘G / ⇧⌘G)

    public func showFindBar(replace: Bool = false) {
        guard activeTab != nil else { return }
        findBar.isHidden = false
        findBar.isReplaceVisible = true
        editorTopToTabsConstraint.isActive = false
        editorTopToFindConstraint.isActive = true
        let sel = textView.selectedRange()
        var initial: String? = nil
        if sel.length > 0 && sel.length < 120 {
            let selectedStr = (textView.string as NSString).substring(with: sel)
            if !selectedStr.contains("\n") {
                initial = selectedStr
            }
        }
        // A literal selection should not silently become a regex.
        if findBar.isRegexEnabled, let selected = initial {
            initial = NSRegularExpression.escapedPattern(for: selected)
        }
        findBar.focusSearchField(initialText: initial)
        if replace && !findBar.query.isEmpty {
            view.window?.makeFirstResponder(findBar.replaceField)
            findBar.replaceField.currentEditor()?.selectAll(nil)
        }
        if !findBar.query.isEmpty {
            performSearch(jumpToFirst: false)
        }
    }

    public func hideFindBar() {
        findBar.isHidden = true
        editorTopToFindConstraint.isActive = false
        editorTopToTabsConstraint.isActive = true
        clearSearchHighlights()
        searchMatches.removeAll()
        currentMatchIndex = nil
        view.window?.makeFirstResponder(textView)
    }

    private func clearSearchHighlights() {
        guard let lm = textView.layoutManager else { return }
        let len = (textView.string as NSString).length
        if len > 0 {
            lm.removeTemporaryAttribute(.backgroundColor, forCharacterRange: NSRange(location: 0, length: len))
        }
    }

    public func performSearch(jumpToFirst: Bool) {
        clearSearchHighlights()
        searchMatches.removeAll()
        currentMatchIndex = nil

        let query = findBar.query
        guard !query.isEmpty else {
            findBar.updateMatchCount(currentIndex: nil, total: 0)
            return
        }

        do {
            searchMatches = try findBar.sourceSearch().matches(textView.string).map(\.range)
        } catch {
            findBar.showError(error)
            return
        }

        guard !searchMatches.isEmpty else {
            findBar.updateMatchCount(currentIndex: nil, total: 0)
            return
        }

        // Pick match nearest to current caret
        let caret = textView.selectedRange().location
        if let firstAfter = searchMatches.firstIndex(where: { $0.location >= caret }) {
            currentMatchIndex = firstAfter
        } else {
            currentMatchIndex = 0
        }

        applySearchHighlights(scrollToCurrent: jumpToFirst)
    }

    private func applySearchHighlights(scrollToCurrent: Bool) {
        guard let lm = textView.layoutManager else { return }
        clearSearchHighlights()

        let theme = currentEditorTheme()
        let passiveColor = theme.findMatch
        let activeColor = theme.findActiveMatch
        let len = (textView.string as NSString).length

        for (i, range) in searchMatches.enumerated() {
            guard NSMaxRange(range) <= len else { continue }
            guard range.length > 0 else { continue }
            let color = (i == currentMatchIndex) ? activeColor : passiveColor
            lm.addTemporaryAttribute(.backgroundColor, value: color, forCharacterRange: range)
        }

        findBar.updateMatchCount(currentIndex: currentMatchIndex, total: searchMatches.count)

        if scrollToCurrent, let idx = currentMatchIndex, searchMatches.indices.contains(idx) {
            let range = searchMatches[idx]
            if NSMaxRange(range) <= len {
                textView.scrollRangeToVisible(range)
                if range.length > 0 { textView.showFindIndicator(for: range) }
            }
        }
    }

    public func findNext() {
        if findBar.isHidden {
            showFindBar(replace: false)
            return
        }
        guard !searchMatches.isEmpty else {
            performSearch(jumpToFirst: true)
            return
        }
        let next = ((currentMatchIndex ?? -1) + 1) % searchMatches.count
        currentMatchIndex = next
        applySearchHighlights(scrollToCurrent: true)
    }

    public func findPrevious() {
        if findBar.isHidden {
            showFindBar(replace: false)
            return
        }
        guard !searchMatches.isEmpty else {
            performSearch(jumpToFirst: true)
            return
        }
        let prev = ((currentMatchIndex ?? 0) - 1 + searchMatches.count) % searchMatches.count
        currentMatchIndex = prev
        applySearchHighlights(scrollToCurrent: true)
    }

    private func replaceCurrentMatch(with replacement: String) {
        replaceSource(replacement, all: false)
    }

    private func replaceSource(_ replacement: String, all: Bool) {
        guard !findBar.query.isEmpty, textView.isEditable, !textView.hasMarkedText() else { return }
        do {
            let search = try findBar.sourceSearch()
            let text = textView.string
            let hits = try search.matches(text)
            guard !hits.isEmpty else { performSearch(jumpToFirst: false); return }
            if searchMatches != hits.map(\.range) { performSearch(jumpToFirst: false) }
            guard let index = currentMatchIndex, hits.indices.contains(index) else { return }
            let ns = text as NSString
            let edits = try (all ? hits : [hits[index]]).map {
                ($0.range, try search.replacement(replacement, for: $0, in: ns))
            }
            textView.unfoldAll()
            guard replaceRanges(edits) else { return }
            textView.undoManager?.setActionName(L("Replace"))
            let next = edits[0].0.location + edits[0].1.utf16.count
            if !all { textView.setSelectedRange(NSRange(location: next, length: 0)) }
            performSearch(jumpToFirst: false)
            if !all && !searchMatches.isEmpty {
                currentMatchIndex = searchMatches.firstIndex { $0.location >= next && (edits[0].0.length > 0 || $0.location > next) } ?? 0
                applySearchHighlights(scrollToCurrent: true)
            }
        } catch { findBar.showError(error) }
    }

    var canFormatSource: Bool {
        guard let ext = activeTab?.url.pathExtension.lowercased() else { return false }
        return ["tex", "ltx"].contains(ext)
    }

    /// One undo group. A selection constrains both sides of each break.
    @discardableResult
    func formatSentences() -> Int {
        guard canFormatSource, textView.isEditable, !textView.hasMarkedText(),
              textView.selectedRanges.count == 1 else { return 0 }
        let selected = textView.selectedRange()
        let edits = SentenceFormatter.edits(in: textView.string, selection: selected)
        guard !edits.isEmpty else { return 0 }
        textView.unfoldAll()
        guard replaceRanges(edits) else { return 0 }
        textView.undoManager?.setActionName(L("Format"))
        let offset = edits.reduce(0) { $0 + $1.1.utf16.count - $1.0.length }
        let next: NSRange
        if selected.length > 0 {
            next = NSRange(location: selected.location, length: selected.length + offset)
        } else {
            var caret = selected.location
            for (range, value) in edits where range.location < selected.location {
                caret += value.utf16.count - min(range.length, selected.location - range.location)
            }
            next = NSRange(location: caret, length: 0)
        }
        textView.window?.makeFirstResponder(textView)
        textView.setSelectedRange(next)
        if next.length == 0 { textView.scrollRangeToVisible(next) }
        return edits.count
    }

    private func replaceAllMatches(with replacement: String) {
        replaceSource(replacement, all: true)
    }

    /// Replacing the entire buffer with a plain string propagates the first
    /// token's attributes across untouched lines. Edit just the actual ranges
    /// in reverse UTF-16 order, registering one undo operation for the batch.
    private func replaceRanges(_ edits: [(NSRange, String)]) -> Bool {
        guard !edits.isEmpty, let storage = textView.textStorage else { return false }
        let ranges = edits.map { NSValue(range: $0.0) }
        let strings = edits.map { $0.1 }
        textView.breakUndoCoalescing()
        guard textView.shouldChangeText(inRanges: ranges, replacementStrings: strings) else { return false }
        storage.beginEditing()
        for (range, replacement) in edits.reversed() {
            storage.replaceCharacters(in: range, with: replacement)
        }
        storage.endEditing()
        textView.didChangeText()
        textView.breakUndoCoalescing()
        return true
    }

    // MARK: - Build Log & Diagnostics Drawer

    public func toggleLogDrawer() {
        setLogDrawerVisible(!isLogDrawerVisible)
    }

    @objc public func hideLogDrawer() {
        setLogDrawerVisible(false)
    }

    public func setLogDrawerVisible(_ visible: Bool) {
        openedForFailure = false
        isLogDrawerVisible = visible
        logContainer.isHidden = !visible
        if visible {
            let totalH = max(300, verticalSplit.bounds.height)
            verticalSplit.setPosition(totalH - 190, ofDividerAt: 0)
        }
    }

    func clearBuildDiagnostics() {
        resetBuildLogForNewBuild(automatic:true)
        logSummaryLabel.stringValue = L("Ready")
        refreshFoldRegionsAndDecorations()
    }

    public func resetBuildLogForNewBuild(automatic: Bool = false) {
        // Dismiss only output that the app revealed. Respect a manually opened log.
        if automatic && openedForFailure { setLogDrawerVisible(false) }
        rawLogView.string = ""
        diagnostics = []
        currentMissingFiles = []
        installMissingBtn.isHidden = true
        issuesTable.reloadData()
        logSummaryLabel.stringValue = "Compiling..."
    }

    public func appendBuildLogChunk(_ chunk: String) {
        let shouldAutoScroll = rawLogScroll.verticalScroller?.floatValue ?? 1.0 > 0.92
        rawLogView.textStorage?.append(NSAttributedString(
            string: chunk,
            attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular),
                .foregroundColor: NSColor.labelColor
            ]
        ))
        if isLogDrawerVisible && shouldAutoScroll {
            rawLogView.scrollToEndOfDocument(nil)
        }
    }

    public func updateBuildResult(_ result: BuildResult, revealOutput: Bool) {
        diagnostics = result.diagnostics
        currentMissingFiles = result.missingFiles
        if !result.missingFiles.isEmpty {
            let first = result.missingFiles[0]
            let extra = result.missingFiles.count > 1 ? " +\(result.missingFiles.count - 1)" : ""
            installMissingBtn.title = "Install \(first)\(extra) & Recompile"
            installMissingBtn.isHidden = false
        } else {
            installMissingBtn.isHidden = true
        }
        issuesTable.reloadData()
        logSummaryLabel.stringValue = result.summaryMessage
        refreshFoldRegionsAndDecorations()
        if revealOutput {
            logModeControl.selectedSegment = result.diagnostics.isEmpty ? 1 : 0
            logModeChanged()
            if !isLogDrawerVisible {
                setLogDrawerVisible(true)
                openedForFailure = true
            }
        }
    }

    @objc private func handleInstallMissingPackages() {
        guard !currentMissingFiles.isEmpty else { return }
        installMissingBtn.isEnabled = false
        installMissingBtn.title = L("Installing via tlmgr...")
        delegate?.editorPane(self, didRequestInstallMissingPackages: currentMissingFiles)
    }

    public func resetInstallButtonState() {
        installMissingBtn.isEnabled = true
    }

    // MARK: - Project Intelligence, Autocomplete, Folding, Gutter Diagnostics, Spell Check & Math Preview

    public func updateProjectIndex(
        bibEntries: [BibEntry],
        labels: [String],
        figurePaths: [String],
        texPaths: [String],
        customMathMacros: String,
        mainSourceURL: URL? = nil
    ) {
        self.bibEntries = bibEntries
        self.projectLabels = labels
        self.figurePaths = figurePaths
        self.texPaths = texPaths
        self.customMathMacros = customMathMacros
        macroSourceURL = mainSourceURL?.standardizedFileURL
    }

    public func openUnsavedBuffers() -> [URL: String] {
        if let tab = activeTab {
            tab.content = textView.string
        }
        var map: [URL: String] = [:]
        for tab in openTabs {
            map[tab.url.standardizedFileURL] = tab.content
        }
        return map
    }

    public func selectedText() -> String? {
        guard activeTab != nil else { return nil }
        let sel = textView.selectedRange()
        guard sel.length > 0 else { return nil }
        let ns = textView.string as NSString
        guard NSMaxRange(sel) <= ns.length else { return nil }
        return ns.substring(with: sel)
    }

    public func triggerAutocomplete() {
        guard let tab = activeTab, tab.kind == .latex, let win = view.window else {
            autocompletePopup.dismiss()
            return
        }
        let caret = textView.selectedRange().location
        // Scan live labels only in a reference argument, never for ordinary prose.
        let source = textView.string
        let ns = source as NSString
        guard caret <= ns.length else { autocompletePopup.dismiss(); return }
        let line = ns.lineRange(for:NSRange(location:caret,length:0))
        let prefix = NSRange(location:line.location,length:caret-line.location)
        guard ns.range(of:"\\",options:.literal,range:prefix).location != NSNotFound else {
            autocompletePopup.dismiss()
            return
        }
        var allLabels = projectLabels
        if ns.range(of:"ref{",options:.literal,range:prefix).location != NSNotFound {
            let live = LaTeXIntelligence.shared.parseLabelFiles([],extraActiveSource:source)
            allLabels = Set(projectLabels).union(live).sorted()
        }

        guard let result = LaTeXIntelligence.shared.completions(
            in: textView.string,
            at: caret,
            bibEntries: bibEntries,
            labels: allLabels,
            figurePaths: figurePaths,
            texPaths: texPaths
        ) else {
            autocompletePopup.dismiss()
            return
        }

        let caretScreen = textView.firstRect(forCharacterRange: NSRange(location: caret, length: 0), actualRange: nil)
        autocompletePopup.show(
            items: result.items,
            replaceRange: result.replaceRange,
            atScreenRect: caretScreen,
            parentWindow: win
        )
    }

    private func applyCompletion(_ item: CompletionItem, replaceRange: NSRange) {
        let ns = textView.string as NSString
        guard NSMaxRange(replaceRange) <= ns.length else { return }
        if textView.shouldChangeText(in: replaceRange, replacementString: item.insertText) {
            textView.replaceCharacters(in: replaceRange, with: item.insertText)
            textView.didChangeText()
            let newPos = replaceRange.location + (item.insertText as NSString).length - item.cursorBackOffset
            textView.setSelectedRange(NSRange(location: max(replaceRange.location, newPos), length: 0))
            // If completed a command that opens `{}` (e.g. \cite{}, \ref{}, \begin{}), chain autocomplete!
            if item.kind == .command && item.insertText.hasSuffix("{}") {
                DispatchQueue.main.async { [weak self] in
                    self?.triggerAutocomplete()
                }
            }
        }
    }

    private func scheduleAnalysisAndDecorations() {
        analysisDebounceWorkItem?.cancel()
        guard let tab = activeTab else { return }
        let text = textView.string, kind = tab.kind
        let work = DispatchWorkItem { [weak self] in
            let regions = kind == .latex ? LaTeXIntelligence.shared.detectFoldRegions(in: text) : []
            DispatchQueue.main.async {
                guard let self, self.activeTab === tab, self.textView.string.utf8.elementsEqual(text.utf8) else { return }
                self.refreshFoldRegionsAndDecorations(precomputed: regions)
            }
        }
        analysisDebounceWorkItem = work
        syntaxQueue.asyncAfter(deadline: .now() + 0.30, execute: work)
    }

    public func refreshFoldRegionsAndDecorations(precomputed: [FoldRegion]? = nil) {
        guard let tab = activeTab, let lm = textView.layoutManager else {
            gutterView.foldRegionsByStartLine = [:]
            gutterView.diagnosticsByLine = [:]
            gutterView.invalidate()
            return
        }

        let source = textView.string
        let ns = source as NSString
        let fullRange = NSRange(location: 0, length: ns.length)

        // 1. Code folding regions
        if tab.kind == .latex {
            let regions = precomputed ?? LaTeXIntelligence.shared.detectFoldRegions(in: source)
            textView.updateFoldRegions(regions)
            gutterView.foldRegionsByStartLine = textView.foldRegionsByStartLine
            gutterView.foldedStartLines = textView.foldedStartLines
        } else {
            textView.updateFoldRegions([])
            gutterView.foldRegionsByStartLine = [:]
            gutterView.foldedStartLines = []
        }

        // 2. Clear previous underline decorations (without affecting syntax colors or undo)
        if fullRange.length > 0 {
            lm.removeTemporaryAttribute(.underlineStyle, forCharacterRange: fullRange)
            lm.removeTemporaryAttribute(.underlineColor, forCharacterRange: fullRange)
        }

        // 3. Gutter + inline underlines for build diagnostics matching active file
        var byLine: [Int: [BuildDiagnostic]] = [:]
        let activePath = tab.url.standardizedFileURL.path
        for d in diagnostics {
            guard let line = d.line, line > 0 else { continue }
            let matchesFile: Bool
            if let fURL = d.fileURL {
                matchesFile = (fURL.standardizedFileURL.path == activePath)
            } else {
                matchesFile = (tab.kind == .latex)
            }
            if matchesFile {
                byLine[line, default: []].append(d)
            }
        }
        gutterView.diagnosticsByLine = byLine

        let theme = currentEditorTheme()
        for (lineNum, diags) in byLine {
            if let lineRange = rangeOfLine(lineNum, in: ns), lineRange.length > 0 {
                let hasError = diags.contains { $0.severity == .error }
                let color = hasError ? theme.error : theme.warning
                let style = NSUnderlineStyle.single.rawValue | NSUnderlineStyle.patternDot.rawValue
                lm.addTemporaryAttribute(.underlineStyle, value: style, forCharacterRange: lineRange)
                lm.addTemporaryAttribute(.underlineColor, value: color, forCharacterRange: lineRange)
            }
        }

        // 4. LaTeX-aware spell check underlines (async off main thread for instant large-file rendering!)
        spellGeneration += 1
        let gen = spellGeneration
        let spellTag = textView.spellDocumentTag
        if tab.kind == .latex && AppSettings.shared.spellCheckEnabled && ns.length > 0 && ns.length < 250_000 {
            spellQueue.async { [weak self] in
                let misspelled = LaTeXSpellChecker.shared.findMisspelledRanges(in: source, documentTag: spellTag)
                DispatchQueue.main.async {
                    guard let self = self, self.spellGeneration == gen, self.activeTab === tab, let lm = self.textView.layoutManager else { return }
                    let currentLen = (self.textView.string as NSString).length
                    guard currentLen == ns.length else { return }
                    self.textView.misspelledRanges = misspelled
                    let style = NSUnderlineStyle.single.rawValue | NSUnderlineStyle.patternDot.rawValue
                    let spellColor = NSColor.systemRed.withAlphaComponent(0.75)
                    for r in misspelled where NSMaxRange(r) <= currentLen {
                        lm.addTemporaryAttribute(.underlineStyle, value: style, forCharacterRange: r)
                        lm.addTemporaryAttribute(.underlineColor, value: spellColor, forCharacterRange: r)
                    }
                }
            }
        } else {
            textView.misspelledRanges = []
        }

        textView.updateBracketMatchHighlights()
        gutterView.invalidate()
    }

    private func rangeOfLine(_ targetLine: Int, in ns: NSString) -> NSRange? {
        guard targetLine >= 1, ns.length > 0 else { return nil }
        guard var r = gutterView.lines.range(row:targetLine - 1), NSMaxRange(r) <= ns.length else { return nil }
        // Trim trailing newline from underline
        while r.length > 0 {
            let last = ns.character(at: NSMaxRange(r) - 1)
            if last == 10 || last == 13 { r.length -= 1 } else { break }
        }
        return r
    }

    private func showDiagnosticPopover(line: Int, diagnostics: [BuildDiagnostic], rect: NSRect) {
        let vc = NSViewController()
        let vstack = NSStackView()
        vstack.orientation = .vertical
        vstack.alignment = .leading
        vstack.spacing = 6
        vstack.translatesAutoresizingMaskIntoConstraints = false

        let header = NSTextField(labelWithString: "Line \(line) Diagnostics")
        header.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        vstack.addArrangedSubview(header)

        for d in diagnostics.prefix(6) {
            let prefix = d.severity == .error ? "● Error: " : "▲ Warning: "
            let lbl = NSTextField(wrappingLabelWithString: prefix + d.message)
            lbl.font = NSFont.systemFont(ofSize: 11.5)
            lbl.textColor = d.severity == .error ? .systemRed : .systemOrange
            lbl.preferredMaxLayoutWidth = 340
            vstack.addArrangedSubview(lbl)
        }

        let container = NSView(frame: NSRect(x: 0, y: 0, width: 360, height: 80))
        container.addSubview(vstack)
        NSLayoutConstraint.activate([
            vstack.topAnchor.constraint(equalTo: container.topAnchor, constant: 10),
            vstack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -10),
            vstack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
            vstack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -12)
        ])
        vc.view = container
        diagnosticPopover.contentViewController = vc
        diagnosticPopover.show(relativeTo: rect, of: gutterView, preferredEdge: .maxX)
    }

    // MARK: - Live Equation Hover / Caret Preview

    public func previewEquationAtCaret() {
        guard let tab = activeTab, tab.kind == .latex else { return }
        let caret = textView.selectedRange().location
        if let span = LaTeXIntelligence.shared.findMathSpan(in: textView.string, at: caret) {
            let rect = textView.boundingRect(for: span.range)
            handleHoverMathSpan(span, anchorRect: rect)
        }
    }

    @objc private func previewBoundsChanged(_ note: Notification) { resetEquationPreview() }

    @objc private func previewWindowResigned(_ note: Notification) {
        if let window = note.object as? NSWindow, window === textView.window { resetEquationPreview() }
    }

    private func resetEquationPreview() {
        textView.resetEquationHover()
        if activeHoverSpan != nil || referenceWork != nil { handleHoverMathSpan(nil, anchorRect: .zero) }
    }

    func showReference(_ hit: ReferenceHit, anchor: NSRect) {
        guard let owner = delegate as? MainWindowController, let root = owner.projectRootURL,
              let active = activeTab?.url else { return }
        let main = owner.mainTexURL ?? active
        let buffers = openUnsavedBuffers()
        referenceWork?.cancel()
        previewGeneration += 1
        let generation = previewGeneration
        let dark = currentEditorTheme().isDark
        let path = AppSettings.shared.customTeXBinPath
        equationPopoverVC.showLoading(L("Loading reference…"))
        equationPopoverVC.present(at:anchor,in:textView,dark:dark)
        let work = DispatchWorkItem { [weak self] in
            let result = Result { () throws -> (ReferencePreview,NSImage?) in
                let target = try ReferencePreview.resolve(key:hit.key,root:root,main:main,active:active,buffers:buffers)
                if case .figure(let url) = target.content { return (target,ReferencePreview.thumbnail(url)) }
                return (target,nil)
            }
            DispatchQueue.main.async {
                guard let self, self.previewGeneration == generation else { return }
                switch result {
                case .failure(let error): self.equationPopoverVC.showError(error.localizedDescription)
                case .success(let (target,image)):
                    let body: String, table: Bool
                    switch target.content {
                    case .figure:
                        if let image { self.equationPopoverVC.showImage(image,location:target.location) }
                        else { self.equationPopoverVC.showSource(target) }
                        return
                    case .source: self.equationPopoverVC.showSource(target); return
                    case .equation(let code): body = code; table = false
                    case .table(let code): body = code; table = true
                    }
                    let span = MathSpan(range:hit.range,latexBody:body,isDisplay:!table)
                    EquationPreviewService.shared.renderPreview(for:span,customMacros:target.macros,
                        isDarkTheme:dark,customTeXBinPath:path,isTable:table) { [weak self] rendered in
                        guard let self, self.previewGeneration == generation else { return }
                        if case .success(let image) = rendered {
                            self.equationPopoverVC.showImage(image,location:target.location)
                        } else { self.equationPopoverVC.showSource(target) }
                    }
                }
            }
        }
        referenceWork = work
        referenceQueue.async(execute:work)
    }

    private func handleHoverMathSpan(_ span: MathSpan?, anchorRect: NSRect) {
        referenceWork?.cancel()
        referenceWork = nil
        previewGeneration += 1
        let generation = previewGeneration
        guard let span = span else {
            activeHoverSpan = nil
            equationPopoverVC.dismiss()
            return
        }

        activeHoverSpan = span
        let theme = currentEditorTheme()
        equationPopoverVC.showLoading()

        let clampedRect = anchorRect.intersection(textView.visibleRect)
        let showRect = clampedRect.isEmpty ? anchorRect : clampedRect
        equationPopoverVC.present(at:showRect,in:textView,dark:theme.isDark)

        // Prefer the open buffer over its disk snapshot, including unsaved macro changes.
        let intel = LaTeXIntelligence.shared
        let localMacros = intel.extractCustomMathMacros(from: textView.string)
        var combinedMacros = localMacros
        if activeTab?.url.standardizedFileURL != macroSourceURL {
            let main = openTabs.first { $0.url.standardizedFileURL == macroSourceURL }
            let projectMacros = main.map { intel.extractCustomMathMacros(from: $0.content) } ?? customMathMacros
            combinedMacros = projectMacros + "\n" + localMacros
        }

        EquationPreviewService.shared.renderPreview(
            for: span,
            customMacros: combinedMacros,
            isDarkTheme: theme.isDark,
            customTeXBinPath: AppSettings.shared.customTeXBinPath
        ) { [weak self] result in
            guard let self, self.previewGeneration == generation else { return }
            switch result {
            case .success(let img):
                self.equationPopoverVC.showImage(img)
            case .failure(let err):
                self.equationPopoverVC.showError(err.localizedDescription)
            }
        }
    }

    public func toggleFoldAtCurrentLine() {
        let line = textView.currentLineNumber()
        if textView.foldRegionsByStartLine[line] != nil {
            textView.toggleFold(atStartLine: line)
            return
        }
        // Otherwise fold the innermost block enclosing current line
        let enclosing = textView.foldRegionsByStartLine.values
            .filter { line >= $0.startLine && line <= $0.endLine }
            .max { $0.startLine < $1.startLine }
        if let reg = enclosing {
            textView.toggleFold(atStartLine: reg.startLine)
        }
    }

    @objc private func logModeChanged() {
        let showIssues = logModeControl.selectedSegment == 0
        issuesScroll.isHidden = !showIssues
        rawLogScroll.isHidden = showIssues
    }

    @objc private func handleIssueRowClick() {
        let row = issuesTable.clickedRow >= 0 ? issuesTable.clickedRow : issuesTable.selectedRow
        guard diagnostics.indices.contains(row) else { return }
        delegate?.editorPane(self, didSelectDiagnostic: diagnostics[row])
    }

    // MARK: - NSTableViewDataSource & Delegate (Diagnostics)

    public func numberOfRows(in tableView: NSTableView) -> Int {
        diagnostics.count
    }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard diagnostics.indices.contains(row) else { return nil }
        let d = diagnostics[row]
        let id = tableColumn?.identifier.rawValue ?? ""

        let cell = NSTextField(labelWithString: "")
        cell.lineBreakMode = .byTruncatingTail
        cell.font = TexTypography.uiFont(sizeDelta: -1.0)

        switch id {
        case "severity":
            cell.stringValue = d.severity == .error ? "●" : (d.severity == .warning ? "▲" : "ℹ")
            cell.textColor = d.severity == .error ? .systemRed : (d.severity == .warning ? .systemOrange : .systemBlue)
            cell.alignment = .center
        case "location":
            if let line = d.line {
                cell.stringValue = "\(d.fileDisplay):\(line)"
            } else {
                cell.stringValue = d.fileDisplay
            }
            cell.font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .medium)
            cell.textColor = .secondaryLabelColor
        default:
            cell.stringValue = d.message
            cell.textColor = .labelColor
        }
        return cell
    }

    // MARK: - Go to Line

    public func promptGoToLine() {
        guard activeTab != nil, let win = view.window else { return }
        let alert = NSAlert()
        alert.messageText = L("Go to Line")
        alert.informativeText = L("Enter a line number:")
        alert.addButton(withTitle: L("Go"))
        alert.addButton(withTitle: L("Cancel"))
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 160, height: 24))
        field.stringValue = "\(textView.currentLineNumber())"
        alert.accessoryView = field
        alert.beginSheetModal(for: win) { [weak self] response in
            guard response == .alertFirstButtonReturn,
                  let num = Int(field.stringValue.trimmingCharacters(in: .whitespaces)) else { return }
            self?.textView.scrollToLine(num, flash: true)
        }
    }
}

extension EditorPaneViewController {
    /// Accept into editable buffers. A normal Save/Save All is still required to publish to disk.
    func applyCodex(_ proposal: Proposal, ids: Set<Int>) throws {
        let chosen = proposal.remaining.filter { ids.contains($0.id) }
        guard let first = chosen.first else { return }
        let files = Set(chosen.map(\.file))
        try proposal.validate(files:files,buffers:openUnsavedBuffers())
        var staged = [(EditorDocumentTab, String)]()
        for index in files.sorted() {
            let doc = proposal.draft.documents[index]
            let current = proposal.text(file:index)
            let tab = openTabs.first { $0.url == doc.url } ?? EditorDocumentTab(url:doc.url,content:current)
            staged.append((tab,proposal.text(file:index,including:ids)))
        }
        if let tab = activeTab, staged.contains(where: { $0.0 === tab }) {
            let edits = chosen.filter { proposal.draft.documents[$0.file].url == tab.url }
                .map { (proposal.rangeInEditor($0), $0.after) }
            textView.unfoldAll()
            guard replaceRanges(edits) else {
                throw ManuscriptError("The editor declined this replacement.")
            }
            textView.undoManager?.setActionName("Accept Codex Changes")
        }
        for (tab, text) in staged {
            if !openTabs.contains(where:{ $0 === tab }) { openTabs.append(tab) }
            tab.content = text
        }
        rebuildTabBar()
        if let index = openTabs.firstIndex(where: { $0.url == proposal.draft.documents[first.file].url }) {
            if index != activeTabIndex { selectTab(at:index) }
            let range = NSRange(location:proposal.rangeInEditor(first).location,length:first.after.utf16.count)
            if NSMaxRange(range) <= textView.string.utf16.count {
                textView.setSelectedRange(range)
                textView.scrollRangeToVisible(range)
            }
        }
    }

    func locateCodex(_ item: ProposedEdit, in proposal: Proposal) throws {
        try proposal.validate(files:[item.file],buffers:openUnsavedBuffers())
        let url = proposal.draft.documents[item.file].url
        if activeTab?.url != url { openFile(url) }
        let range = proposal.rangeInEditor(item)
        guard activeTab?.url == url, NSMaxRange(range) <= textView.string.utf16.count,
              (textView.string as NSString).substring(with:range).utf8.elementsEqual(item.before.utf8)
        else { throw ManuscriptError("The source changed. Refresh the selection.") }
        textView.unfoldAll()
        textView.setSelectedRange(range)
        textView.scrollRangeToVisible(range)
    }
}

extension EditorPaneViewController {
    func previewProjectSearch() {
        guard let owner = delegate as? MainWindowController, let root = owner.projectRootURL,
              !findBar.query.isEmpty, !textView.hasMarkedText(), !findBar.projectBusy else { return }
        let query = findBar.query, replacement = findBar.replaceField.stringValue
        let buffers = openUnsavedBuffers()
        let search: SourceSearch
        do { search = try findBar.sourceSearch() }
        catch { findBar.showError(error); return }
        findBar.projectBusy = true
        Task {
            defer { findBar.projectBusy = false }
            do {
                let files = try await Task.detached(priority: .userInitiated) {
                    try search.project(root, buffers: buffers, replacement: replacement)
                }.value
                guard owner.projectRootURL == root, !findBar.isHidden,
                      findBar.query == query, findBar.replaceField.stringValue == replacement,
                      try findBar.sourceSearch() == search else { return }
                guard !files.isEmpty else {
                    findBar.updateMatchCount(currentIndex: nil, total: 0)
                    return
                }
                let preview = ProjectSearchPreview(files, root: root)
                let apply = preview.review()
                guard owner.projectRootURL == root else { return }
                if let (url, range) = preview.destination, let file = files.first(where: { $0.url == url }) {
                    try file.validate(buffer: openUnsavedBuffers()[url])
                    openFile(url)
                    guard activeTab?.url == url, textView.string.utf8.elementsEqual(file.original.utf8) else {
                        throw SourceSearch.Failure.changed
                    }
                    textView.unfoldAll()
                    textView.setSelectedRange(range)
                    textView.scrollRangeToVisible(range)
                    performSearch(jumpToFirst: false)
                } else if apply {
                    try applyProjectSearch(files, selected: preview.selected)
                }
            } catch { findBar.showError(error) }
        }
    }

    struct SearchChange {
        let tab: EditorDocumentTab
        let before: String
        let after: String
    }

    func applyProjectSearch(_ files: [SourceSearch.File], selected: Set<Int>) throws {
        let buffers = openUnsavedBuffers()
        var changes = [SearchChange]()
        var offset = 0
        for file in files {
            let edits = file.edits.enumerated().filter { selected.contains(offset + $0.offset) }
            offset += file.edits.count
            guard !edits.isEmpty else { continue }
            try file.validate(buffer: buffers[file.url])
            let tab = openTabs.first { $0.url == file.url } ?? EditorDocumentTab(url: file.url, content: file.original)
            guard tab.savedContent.utf8.elementsEqual(file.disk.utf8) else { throw SourceSearch.Failure.changed }
            let result = NSMutableString(string: file.original)
            for (_, edit) in edits.reversed() { result.replaceCharacters(in: edit.0, with: edit.1) }
            let after = result as String
            if !after.utf8.elementsEqual(file.original.utf8) {
                changes.append(SearchChange(tab: tab, before: file.original, after: after))
            }
        }
        guard !changes.isEmpty else { return }
        for change in changes where !openTabs.contains(where: { $0 === change.tab }) { openTabs.append(change.tab) }
        if !changes.contains(where: { $0.tab === activeTab }),
           let index = openTabs.firstIndex(where: { $0 === changes[0].tab }) { selectTab(at: index) }
        applySearchChanges(changes)
        view.window?.makeFirstResponder(textView)
    }

    private func applySearchChanges(_ changes: [SearchChange]) {
        guard changes.allSatisfy({ change in
            openTabs.contains(where: { $0 === change.tab }) && change.tab.content.utf8.elementsEqual(change.before.utf8)
        }) else { findBar.showError(SourceSearch.Failure.changed); return }
        let undo = textView.undoManager
        textView.breakUndoCoalescing()
        for change in changes { change.tab.content = change.after }
        if let tab = activeTab, changes.contains(where: { $0.tab === tab }) {
            let selected = textView.selectedRange()
            undo?.disableUndoRegistration()
            isProgrammaticTextChange = true
            resetEquationPreview()
            textView.unfoldAll()
            textView.string = tab.content
            textView.setSelectedRange(NSRange(location: min(selected.location, tab.content.utf16.count), length: 0))
            isProgrammaticTextChange = false
            undo?.enableUndoRegistration()
            applySyntaxHighlightingNow()
            refreshFoldRegionsAndDecorations()
            gutterView.invalidate()
            delegate?.editorPane(self, didChangeActiveDocument: tab.url, content: tab.content)
        }
        rebuildTabBar()
        undo?.registerUndo(withTarget: self) { editor in
            editor.applySearchChanges(changes.map { SearchChange(tab: $0.tab, before: $0.after, after: $0.before) })
        }
        undo?.setActionName(L("Replace selected"))
    }
}
