import AppKit
import LumenTexCore

public final class MainWindowController: NSWindowController,
    NSToolbarDelegate,
    NSWindowDelegate,
    NSSplitViewDelegate,
    SidebarDelegate,
    EditorPaneDelegate,
    PreviewPaneDelegate
{
    private let splitView = NSSplitView()
    private let panes = NSSplitView()
    private var layout = PaneLayout(rawValue: UserDefaults.standard.string(forKey: "sourcePDFLayout") ?? "") ?? .sourceLeft
    private var sideFraction: CGFloat = 0.5
    private var stackFraction: CGFloat = 0.5
    private let sideButton = EditorialIconCapsule(symbolName: "rectangle.split.2x1", tooltip: L("Side by side · click again to swap"))
    private let stackButton = EditorialIconCapsule(symbolName: "rectangle.split.1x2", tooltip: L("Stack vertically · click again to swap"))
    public let sidebarVC = SidebarViewController()
    public let editorVC = EditorPaneViewController()
    public let previewVC = PreviewPaneViewController()
    private var isSidebarCollapsed = false
    private var lastSidebarWidth: CGFloat = 240

    // Project & Build state
    public private(set) var projectRootURL: URL?
    public private(set) var mainTexURL: URL?
    public private(set) var allTexFiles: [URL] = []
    private var selectedEngine: TeXEngine = AppSettings.shared.defaultEngine
    private let buildEngine = ShadowBuildEngine()
    private let buildQueue = DispatchQueue(label: "com.lumentex.build", qos: .userInitiated)
    private var isCompiling = false
    private var manuscript: ManuscriptSession?
    private var codex: CodexSession?
    var allowsProposal: Bool { !isCompiling && window?.attachedSheet == nil }
    private var lastBuildResult: BuildResult?
    private let syncQueue = DispatchQueue(label:"com.lumentex.synctex",qos:.userInitiated)
    private var syncGeneration = 0

    // Toolbar controls (unified Apple + Nature editorial glass capsules)
    private let sidebarButton = EditorialIconCapsule(symbolName: "sidebar.left", tooltip: L("Toggle Project Sidebar (⇧⌘L)"))
    private let openFolderButton = EditorialIconCapsule(symbolName: "folder", tooltip: L("Open LaTeX Project Folder (⌘O)"))
    private let mainTexCapsule = EditorialDropdownCapsule(symbolName: "doc.text", maxWidth: 155, tooltip: L("Select Main .tex File to Compile"))
    private let engineCapsule = EditorialDropdownCapsule(symbolName: "cpu", maxWidth: 120, tooltip: L("Select LaTeX Compiler Engine"))
    private let compileCapsule = EditorialCompileCapsule()
    private let compileSpinner = NSProgressIndicator()
    private let cleanAuxButton = EditorialIconCapsule(symbolName: "trash", tooltip: L("Clean Residual Build Files (.aux, .log, .fdb_latexmk, cache) (⇧⌘K)"))
    private let dayNight = EditorialIconCapsule(symbolName: "circle.lefthalf.filled", tooltip: L("Switch the entire window between light and dark"))
    private let formatButton = NSButton(title: L("Format"), target: nil, action: nil)
    private let symbolsButton = EditorialIconCapsule(glyphText: "∑", tooltip: L("Math Symbols & LaTeX Snippets (⌥⌘I)"))
    private let themeCapsuleButton = ThemeCapsuleButton()

    // Popovers & Indexing
    private let symbolPopover = NSPopover()
    private let symbolPopoverVC = SymbolSnippetPopoverController()
    private let appearancePopover = NSPopover()
    private let appearancePopoverVC = AppearancePopoverController()
    private let indexQueue = DispatchQueue(label: "com.lumentex.index", qos: .utility)
    private var wordCountDebounce: DispatchWorkItem?
    private let projectIndex = ProjectIndex()
    private var indexGeneration = 0
    private var wordGeneration = 0
    private var outlineGeneration = 0
    private var outlineWork: DispatchWorkItem?
    private var events: ProjectEvents?
    private var automaticBuild = false
    private var stopRequested = false
    private var rebuildPending = false
    private var localSaves: [URL: FileFingerprint] = [:]
    private var cachedFileWords = 0
    private let wordFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter
    }()
    private var selectionCountWork: DispatchWorkItem?
    private var selectionRevision = 0
    private var externalSyncTimer: Timer?
    private var cachedWholePaperWords: Int = 0

    // Status bar
    private let languageButton = NSButton()
    let presence = PresenceButton()
    private let requestButton = RequestBoardButton()
    let scrollLink = ScrollLink(frame: .zero)
    var onLanguageChange: ((InterfaceLanguage) -> Void)?
    var busyForUpdate: Bool { isCompiling || codex?.transferring == true || codex?.busy == true || manuscript?.busy == true }
    private let statusBar = NSView()
    private let statusProjectLabel = NSTextField(labelWithString: L("No project open"))
    private let statusCloudBadge = NSTextField(labelWithString: "")
    private let statusWordCountLabel = NSTextField(labelWithString: "")
    private let statusBuildLabel = NSTextField(labelWithString: L("Ready"))
    private let statusCursorLabel = NSTextField(labelWithString: "")

    private var compileOnSaveDebounce: DispatchWorkItem?
    public var onOpenSettings: (() -> Void)?

    private enum ToolbarID {
        static let leftGroup = NSToolbarItem.Identifier("leftGroup")
        static let buildGroup = NSToolbarItem.Identifier("buildGroup")
        static let rightGroup = NSToolbarItem.Identifier("rightGroup")
    }

    public init() {
        Self.applyAppearance()
        let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let initW = min(1420, max(760, visible.width - 60))
        let initH = min(900, max(540, visible.height - 60))
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: initW, height: initH),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = "LumenTex"
        win.minSize = NSSize(width: 680, height: 460)
        win.center()
        win.isReleasedWhenClosed = false
        super.init(window: win)

        win.delegate = self
        NotificationCenter.default.addObserver(self, selector: #selector(updateAppearance),
                                               name: AppSettings.didChangeNotification, object: nil)
        setupSplitLayout()
        setupToolbar()
        observeCursorChanges()
        startExternalFileMonitoring()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    deinit {
        externalSyncTimer?.invalidate()
        NotificationCenter.default.removeObserver(self)
    }

    private func startExternalFileMonitoring() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(checkForExternalChanges),
            name: NSWindow.didBecomeKeyNotification,
            object: window
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(checkForExternalChanges),
            name: NSApplication.didBecomeActiveNotification,
            object: nil
        )
        externalSyncTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            self?.checkForExternalChanges()
        }
    }

    @objc private func checkForExternalChanges() {
        guard !isCompiling, window?.isVisible == true else { return }
        editorVC.checkOpenTabsForExternalChanges()
        previewVC.checkExternalChanges()
    }

    private func setupSplitLayout() {
        guard let contentView = window?.contentView else { return }
        contentView.wantsLayer = true

        sidebarVC.delegate = self
        sidebarVC.openPage = { [weak self] page in self?.showManuscript(page) }
        editorVC.delegate = self
        previewVC.delegate = self

        splitView.isVertical = true
        splitView.dividerStyle = .thin
        splitView.delegate = self
        splitView.wantsLayer = true
        splitView.translatesAutoresizingMaskIntoConstraints = false

        splitView.addArrangedSubview(sidebarVC.view)
        panes.isVertical = layout.sideBySide
        panes.dividerStyle = .thin
        panes.delegate = self
        panes.addArrangedSubview(layout.previewFirst ? previewVC.view : editorVC.view)
        panes.addArrangedSubview(layout.previewFirst ? editorVC.view : previewVC.view)
        panes.setHoldingPriority(.defaultLow, forSubviewAt: 0)
        panes.setHoldingPriority(.defaultLow, forSubviewAt: 1)
        splitView.addArrangedSubview(panes)
        editorVC.textView.onRequestCodex = { [weak self] in self?.askCodex() }

        splitView.setHoldingPriority(.defaultLow, forSubviewAt: 0)
        splitView.setHoldingPriority(.defaultLow, forSubviewAt: 1)

        setupStatusBar()

        contentView.addSubview(splitView)
        contentView.addSubview(statusBar)
        scrollLink.install(editor: editorVC, preview: previewVC, in: contentView)

        NSLayoutConstraint.activate([
            splitView.topAnchor.constraint(equalTo: contentView.topAnchor),
            splitView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            splitView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            splitView.bottomAnchor.constraint(equalTo: statusBar.topAnchor),

            statusBar.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            statusBar.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            statusBar.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            statusBar.heightAnchor.constraint(equalToConstant: 28)
        ])

        // Set clean initial split proportions: Sidebar 240, Editor 50%, Preview 50%
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            let totalW = self.splitView.bounds.width
            guard totalW > 400 else { return }
            let sidebarW: CGFloat = min(238, max(192, totalW * 0.17))
            self.splitView.setPosition(sidebarW, ofDividerAt: 0)
            self.resetSplitRatio()
        }
    }

    // MARK: - NSSplitViewDelegate (Freely Resizable Sidebar 52–620pt + Middle Divider!)

    public func splitView(_ splitView: NSSplitView, canCollapseSubview subview: NSView) -> Bool {
        false
    }

    public func splitView(_ splitView: NSSplitView, constrainMinCoordinate proposedMinimumPosition: CGFloat, ofSubviewAt dividerIndex: Int) -> CGFloat {
        if splitView === panes { return splitView.isVertical ? 240 : 162 }
        return SidebarViewController.railWidth
    }

    public func splitView(_ splitView: NSSplitView, constrainMaxCoordinate proposedMaximumPosition: CGFloat, ofSubviewAt dividerIndex: Int) -> CGFloat {
        if splitView === panes {
            return (splitView.isVertical ? splitView.bounds.width - 240 : splitView.bounds.height - 162) - splitView.dividerThickness
        }
        return min(620, max(SidebarViewController.railWidth, splitView.bounds.width - 482))
    }

    private var availableSpan: CGFloat {
        (panes.isVertical ? panes.bounds.width : panes.bounds.height) - panes.dividerThickness
    }

    private func positionPanes(fraction: CGFloat) {
        window?.contentView?.layoutSubtreeIfNeeded()
        let span = availableSpan
        guard span > 0 else { return }
        let minimum = min(span / 2, panes.isVertical ? 240 : 162)
        let firstFraction = layout.previewFirst ? 1 - fraction : fraction
        panes.setPosition(max(minimum, min(span - minimum, span * firstFraction)), ofDividerAt: 0)
        window?.contentView?.layoutSubtreeIfNeeded()
        placeScrollLink()
    }

    func switchLayout(sideBySide: Bool) {
        let pdf = previewVC.pdfView
        let reading = pdf.isHidden ? nil : pdf.readingPosition()
        let source = editorVC.view.frame
        if availableSpan > 0 {
            if panes.isVertical { sideFraction = source.width / availableSpan }
            else { stackFraction = source.height / availableSpan }
        }
        let next = layout.next(sideBySide: sideBySide)
        let swap = next.previewFirst != layout.previewFirst
        layout = next
        panes.isVertical = next.sideBySide
        if swap {
            // Keep the text view attached so selection, marked text and undo survive.
            panes.removeArrangedSubview(previewVC.view)
            previewVC.view.removeFromSuperview()
            panes.insertArrangedSubview(previewVC.view, at: next.previewFirst ? 0 : 1)
            panes.setHoldingPriority(.defaultLow, forSubviewAt: next.previewFirst ? 0 : 1)
        }
        panes.adjustSubviews()
        positionPanes(fraction: sideBySide ? sideFraction : stackFraction)
        if let reading { pdf.restore(reading) }
        UserDefaults.standard.set(next.rawValue, forKey: "sourcePDFLayout")
    }

    public func splitViewDidResizeSubviews(_ notification: Notification) {
        if notification.object as? NSSplitView === splitView && !isSidebarCollapsed && sidebarVC.view.frame.width >= SidebarViewController.railWidth {
            lastSidebarWidth = sidebarVC.view.frame.width
        }
        editorVC.view.needsLayout = true
        placeScrollLink()
    }

    private func placeScrollLink() {
        guard let parent = scrollLink.superview, panes.arrangedSubviews.count == 2 else { return }
        let a = editorVC.view.convert(editorVC.view.bounds, to: parent)
        let b = previewVC.view.convert(previewVC.view.bounds, to: parent)
        let x = panes.isVertical ? max(a.minX, b.minX) - 13 : min(a.maxX, b.maxX) - 36
        let y = panes.isVertical ? min(a.minY, b.minY) + 7 : max(a.minY, b.minY) - 12
        scrollLink.frame = NSRect(x: x, y: y, width: 26, height: 24).integral
    }

    private func setupStatusBar() {
        statusBar.translatesAutoresizingMaskIntoConstraints = false
        statusBar.wantsLayer = true
        statusBar.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor

        let topSep = NSBox()
        topSep.boxType = .separator
        topSep.translatesAutoresizingMaskIntoConstraints = false
        statusBar.addSubview(topSep)

        statusProjectLabel.font = TexTypography.uiFont(sizeDelta: -1.5)
        statusProjectLabel.textColor = .secondaryLabelColor
        statusProjectLabel.lineBreakMode = .byTruncatingMiddle
        statusProjectLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        statusProjectLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)

        statusCloudBadge.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        statusCloudBadge.textColor = NSColor.secondaryLabelColor
        statusCloudBadge.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        statusBuildLabel.font = TexTypography.uiFont(sizeDelta: -1.5, weight: .medium)
        statusBuildLabel.textColor = .secondaryLabelColor
        statusBuildLabel.lineBreakMode = .byTruncatingTail
        statusBuildLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        statusWordCountLabel.font = TexTypography.uiMono(sizeDelta: -1.5, weight: .medium)
        statusWordCountLabel.textColor = .labelColor
        statusWordCountLabel.toolTip = L("LaTeX-aware word count (selection & whole paper)")
        statusWordCountLabel.setContentCompressionResistancePriority(.init(260), for: .horizontal)

        statusCursorLabel.font = TexTypography.uiMono(sizeDelta: -1.5, weight: .regular)
        statusCursorLabel.textColor = .secondaryLabelColor
        statusCursorLabel.setContentCompressionResistancePriority(.init(260), for: .horizontal)

        languageButton.image = NSImage(systemSymbolName: "globe", accessibilityDescription: nil)
        languageButton.isBordered = false
        languageButton.title = ""
        languageButton.toolTip = L("Language")
        languageButton.setAccessibilityLabel(languageButton.toolTip)
        languageButton.target = self
        languageButton.action = #selector(chooseLanguage)
        languageButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        statusCloudBadge.lineBreakMode = .byTruncatingTail
        statusWordCountLabel.lineBreakMode = .byTruncatingTail
        statusCursorLabel.lineBreakMode = .byTruncatingTail
        statusCloudBadge.setContentCompressionResistancePriority(.init(210), for: .horizontal)
        statusBuildLabel.setContentCompressionResistancePriority(.init(270), for: .horizontal)
        statusCursorLabel.setContentCompressionResistancePriority(.init(280), for: .horizontal)
        let left = NSStackView(views: [languageButton, statusProjectLabel, statusCloudBadge, statusBuildLabel])
        let right = NSStackView(views: [statusWordCountLabel, statusCursorLabel])
        for row in [left, right] {
            row.alignment = .centerY
            row.spacing = 10
            row.detachesHiddenViews = true
        }
        for control in [left, right, presence, requestButton] as [NSView] {
            control.translatesAutoresizingMaskIntoConstraints = false
            statusBar.addSubview(control)
            control.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            topSep.topAnchor.constraint(equalTo: statusBar.topAnchor),
            topSep.leadingAnchor.constraint(equalTo: statusBar.leadingAnchor),
            topSep.trailingAnchor.constraint(equalTo: statusBar.trailingAnchor),
            languageButton.widthAnchor.constraint(equalToConstant: 22),
            left.leadingAnchor.constraint(equalTo: statusBar.leadingAnchor, constant: 10),
            right.trailingAnchor.constraint(equalTo: statusBar.trailingAnchor, constant: -10),
            presence.centerXAnchor.constraint(equalTo: statusBar.centerXAnchor),
            left.trailingAnchor.constraint(lessThanOrEqualTo: presence.leadingAnchor, constant: -10),
            requestButton.leadingAnchor.constraint(equalTo: presence.trailingAnchor, constant: 7),
            requestButton.widthAnchor.constraint(equalToConstant: 23),
            requestButton.heightAnchor.constraint(equalToConstant: 23),
            right.leadingAnchor.constraint(greaterThanOrEqualTo: requestButton.trailingAnchor, constant: 10)
        ])
    }

    @objc private func chooseLanguage() {
        let menu = NSMenu()
        for language in InterfaceLanguage.allCases {
            let item = menu.addItem(withTitle: language.name, action: #selector(selectLanguage(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = language
            item.state = language == InterfaceLanguage.current ? .on : .off
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: languageButton.bounds.maxY), in: languageButton)
    }

    @objc private func selectLanguage(_ item: NSMenuItem) {
        if let language = item.representedObject as? InterfaceLanguage { changeLanguage(language) }
    }

    func changeLanguage(_ language: InterfaceLanguage) {
        let old = InterfaceLanguage.current
        guard old != language else { return }
        InterfaceLanguage.current = language
        languageButton.toolTip = L("Language")
        languageButton.setAccessibilityLabel(languageButton.toolTip)
        presence.refresh()
        scrollLink.refresh()
        sidebarVC.refreshLanguage()
        editorVC.refreshLanguage(from: old)
        previewVC.refreshLanguage(from: old)
        for item in window?.toolbar?.items ?? [] { item.view?.refreshLabels(from: old) }
        for vc in [appearancePopoverVC, symbolPopoverVC] as [NSViewController] where vc.isViewLoaded {
            vc.view.refreshLabels(from: old)
        }
        statusBar.refreshLabels(from: old)
        requestButton.refreshLanguage()
        if projectRootURL == nil { statusProjectLabel.stringValue = L("No project open") }
        updateCursorStatus()
        updateWordCountDisplayOnly()
        manuscript?.objectWillChange.send()
        codex?.objectWillChange.send()
        onLanguageChange?(old)
    }

    private static func applyAppearance() {
        let id = AppSettings.shared.editorThemeID
        if id == .autoSystem {
            NSApp.appearance = nil
        } else {
            let name: NSAppearance.Name = EditorTheme.theme(for: id).isDark ? .darkAqua : .aqua
            if NSApp.appearance?.name != name { NSApp.appearance = NSAppearance(named: name) }
        }
    }

    @objc private func updateAppearance() {
        Self.applyAppearance()
        window?.effectiveAppearance.performAsCurrentDrawingAppearance {
            statusBar.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
            previewVC.refreshPaperColor()
        }
    }

    private func setupToolbar() {
        let toolbar = NSToolbar(identifier: "LumenTexMainToolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        window?.toolbar = toolbar
        window?.titleVisibility = .hidden
        window?.toolbarStyle = .unified

        dayNight.onPress = { [weak self] in
            guard let self, let win = self.window else { return }
            let dark = win.effectiveAppearance.bestMatch(from: [.darkAqua,.aqua]) == .darkAqua
            AppSettings.shared.editorThemeID = dark ? .paperLight : .oneDarkPro
        }
        formatButton.bezelStyle = .texturedRounded
        formatButton.contentTintColor = .labelColor
        formatButton.image = NSImage(systemSymbolName: "text.alignleft", accessibilityDescription: nil)
        formatButton.imagePosition = .imageLeading
        formatButton.font = .systemFont(ofSize: 12, weight: .medium)
        formatButton.target = self
        formatButton.action = #selector(formatSource)
        formatButton.toolTip = L("One sentence per line in the selection or current file")
        formatButton.isEnabled = false
        sideButton.onPress = { [weak self] in self?.switchLayout(sideBySide: true) }
        stackButton.onPress = { [weak self] in self?.switchLayout(sideBySide: false) }
        sidebarButton.onPress = { [weak self] in self?.toggleSidebar() }
        openFolderButton.onPress = { [weak self] in self?.openProjectDialog() }

        mainTexCapsule.placeholder = L("No .tex")
        mainTexCapsule.onSelect = { [weak self] _, opt in
            guard let self = self, let url = opt.representedObject as? URL else { return }
            guard !self.isCompiling else { self.rebuildMainTexPopup(); return }
            self.sidebar(self.sidebarVC, didSetMainTex: url)
        }

        engineCapsule.options = TeXEngine.allCases.map {
            EditorialDropdownCapsule.Option(title: $0.shortName, representedObject: $0)
        }
        if let idx = TeXEngine.allCases.firstIndex(of: selectedEngine) {
            engineCapsule.selectedIndex = idx
        }
        engineCapsule.onSelect = { [weak self] _, opt in
            guard let self = self, let eng = opt.representedObject as? TeXEngine else { return }
            self.selectedEngine = eng
            AppSettings.shared.defaultEngine = eng
        }

        compileCapsule.onPress = { [weak self] in self?.compileOrStop() }

        compileSpinner.style = .spinning
        compileSpinner.controlSize = .small
        compileSpinner.isDisplayedWhenStopped = false

        cleanAuxButton.onPress = { [weak self] in self?.cleanBuildCache() }
        symbolsButton.onPress = { [weak self] in self?.toggleSymbolPicker() }

        symbolPopoverVC.onInsertSnippet = { [weak self] text, backOffset in
            guard let self = self else { return }
            self.editorVC.textView.insertSnippet(text, cursorBackOffset: backOffset)
            self.window?.makeFirstResponder(self.editorVC.textView)
        }
        symbolPopover.contentViewController = symbolPopoverVC
        symbolPopover.behavior = .transient

        themeCapsuleButton.activeThemeID = AppSettings.shared.editorThemeID
        themeCapsuleButton.toolTip = L("Editorial Studio — Themes, Typography & Tools")
        themeCapsuleButton.onPress = { [weak self] in
            self?.toggleAppearancePopover()
        }

        appearancePopoverVC.onJumpToPDF = { [weak self] in
            self?.appearancePopover.close()
            self?.triggerForwardSync()
        }
        appearancePopoverVC.onToggleBuildLog = { [weak self] in
            self?.appearancePopover.close()
            self?.toggleLogDrawer()
        }
        appearancePopoverVC.onOpenSettings = { [weak self] in
            self?.appearancePopover.close()
            self?.openSettings()
        }
        appearancePopover.contentViewController = appearancePopoverVC
        appearancePopover.behavior = .transient

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(applyWindowTypography),
            name: AppSettings.didChangeNotification,
            object: nil
        )
    }

    @objc private func applyWindowTypography() {
        themeCapsuleButton.activeThemeID = AppSettings.shared.editorThemeID
        statusProjectLabel.font = TexTypography.uiFont(sizeDelta: -1.5)
        statusBuildLabel.font = TexTypography.uiFont(sizeDelta: -1.5, weight: .medium)
        statusWordCountLabel.font = TexTypography.uiMono(sizeDelta: -1.5, weight: .medium)
        statusCursorLabel.font = TexTypography.uiMono(sizeDelta: -1.5, weight: .regular)
    }

    private func observeCursorChanges() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(updateCursorStatus),
            name: NSTextView.didChangeSelectionNotification,
            object: editorVC.textView
        )
    }

    @objc private func updateCursorStatus() {
        guard let tab = editorVC.activeTab else {
            selectionRevision += 1
            selectionCountWork?.cancel()
            statusWordCountLabel.stringValue = ""
            statusCursorLabel.stringValue = ""
            return
        }
        let line = editorVC.textView.currentLineNumber()
        let ns = editorVC.textView.string as NSString
        let sel = editorVC.textView.selectedRange()
        let lineRange = ns.lineRange(for: NSRange(location: min(sel.location, ns.length), length: 0))
        let col = max(1, sel.location - lineRange.location + 1)
        let langLabel: String
        switch tab.kind {
        case .latex: langLabel = "LaTeX"
        case .bibtex: langLabel = "BibTeX"
        case .texAuxOrLog: langLabel = "TeX Log/Aux"
        case .markdown: langLabel = "Markdown"
        case .python: langLabel = "Python"
        case .json: langLabel = "JSON"
        case .yaml: langLabel = "YAML"
        case .shell: langLabel = "Shell"
        default: langLabel = L("Plain Text")
        }
        statusCursorLabel.stringValue = langLabel + "  •  " + L("Ln %@, Col %@", String(line), String(col))
        updateWordCountDisplayOnly()
    }

    private func scheduleWordCountRefresh() {
        wordGeneration += 1
        wordCountDebounce?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.recalculateWholePaperWordCount()
        }
        wordCountDebounce = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    private func recalculateWholePaperWordCount() {
        let buffers = editorVC.openUnsavedBuffers()
        let mainURL = mainTexURL
        let activeText = editorVC.activeTab?.content ?? ""
        let isLatex = editorVC.activeTab?.kind == .latex
        let countFile = editorVC.activeTab?.url != mainURL
        let generation = wordGeneration
        indexQueue.async { [weak self] in
            let wholePaper: Int
            if let main = mainURL {
                wholePaper = LaTeXWordCounter.countWholePaperWords(mainTexURL: main, unsavedBuffers: buffers)
            } else {
                wholePaper = LaTeXWordCounter.countWords(in: activeText, stripPreamble: isLatex)
            }
            let fileWords = mainURL != nil && isLatex && countFile ? LaTeXWordCounter.countWords(in: activeText, stripPreamble: false) : wholePaper
            DispatchQueue.main.async {
                guard self?.wordGeneration == generation else { return }
                self?.cachedFileWords = fileWords
                self?.cachedWholePaperWords = wholePaper
                self?.updateWordCountDisplayOnly()
            }
        }
    }

    private func updateWordCountDisplayOnly() {
        guard let tab = editorVC.activeTab else {
            statusWordCountLabel.stringValue = ""
            return
        }
        let formatter = wordFormatter
        let paperStr = formatter.string(from: NSNumber(value: cachedWholePaperWords)) ?? "\(cachedWholePaperWords)"

        selectionCountWork?.cancel()
        selectionRevision += 1
        let revision = selectionRevision
        if let sel = editorVC.selectedText() {
            let work = DispatchWorkItem { [weak self] in
                let words = LaTeXWordCounter.countWords(in:sel)
                DispatchQueue.main.async {
                    guard let self, self.selectionRevision == revision else { return }
                    let formatted = self.wordFormatter.string(from:NSNumber(value:words)) ?? "\(words)"
                    self.statusWordCountLabel.stringValue = L("Selection: %@ words", formatted) + "  |  " + L("Paper: %@ words", paperStr)
                }
            }
            selectionCountWork = work
            indexQueue.asyncAfter(deadline:.now() + 0.09,execute:work)
        } else {
            if let main = mainTexURL, main.standardizedFileURL != tab.url.standardizedFileURL, tab.kind == .latex {
                let fileWords = cachedFileWords
                let fileStr = formatter.string(from: NSNumber(value: fileWords)) ?? "\(fileWords)"
                statusWordCountLabel.stringValue = L("File: %@", fileStr) + "  •  " + L("Paper: %@ words", paperStr)
            } else {
                statusWordCountLabel.stringValue = L("Paper: %@ words", paperStr)
            }
        }
    }

    private var markerJob: DispatchWorkItem?
    private var markerRevision = 0

    private func refreshMarkers(after delay: TimeInterval = 0) {
        markerRevision += 1
        markerJob?.cancel()
        guard let root = projectRootURL, let main = mainTexURL else { return }
        let revision = markerRevision
        let buffers = editorVC.openTabs.filter { $0.isDirty }.reduce(into: [URL:String]()) {
            $0[$1.url.standardizedFileURL] = $1.content
        }
        let job = DispatchWorkItem { [weak self] in
            let markers = ProjectMarkers.detect(root: root, main: main, buffers: buffers)
            DispatchQueue.main.async {
                guard let self, self.markerRevision == revision,
                      self.projectRootURL == root, self.mainTexURL == main else { return }
                self.sidebarVC.updateMarkers(markers)
            }
        }
        markerJob = job
        indexQueue.asyncAfter(deadline: .now() + delay, execute: job)
    }

    private func rebuildProjectIntelligenceIndex(invalidating: Set<URL> = []) {
        guard let root = projectRootURL else { return }
        refreshMarkers()
        let mainURL = mainTexURL
        indexGeneration += 1
        let generation = indexGeneration, index = projectIndex
        indexQueue.async { [weak self] in
            let intel = LaTeXIntelligence.shared
            let (bibs, labels, figs, texs) = index.refresh(root: root, invalidating: invalidating)
            var macros = ""
            if let main = mainURL, let src = try? String(contentsOf: main, encoding: .utf8) {
                macros = intel.extractCustomMathMacros(from: src)
            }
            DispatchQueue.main.async {
                guard self?.indexGeneration == generation else { return }
                self?.editorVC.updateProjectIndex(
                    bibEntries: bibs,
                    labels: labels,
                    figurePaths: figs,
                    texPaths: texs,
                    customMathMacros: macros, mainSourceURL: mainURL
                )
            }
        }
    }

    // MARK: - NSToolbarDelegate

    public func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [
            ToolbarID.leftGroup,
            .flexibleSpace,
            ToolbarID.buildGroup,
            .flexibleSpace,
            ToolbarID.rightGroup
        ]
    }

    public func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarAllowedItemIdentifiers(toolbar)
    }

    public func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        item.autovalidates = false
        if #available(macOS 26.0, *) { item.isBordered = false }
        switch itemIdentifier {
        case ToolbarID.leftGroup:
            item.label = L("Project")
            let brand = EditorialWordmark(frame: .zero)
            let stack = NSStackView(views: [brand, sidebarButton, openFolderButton, sideButton, stackButton])
            stack.setCustomSpacing(16,after:brand)
            stack.orientation = .horizontal
            stack.spacing = 7
            stack.alignment = .centerY
            item.view = stack
        case ToolbarID.buildGroup:
            item.label = L("Build")
            let stack = NSStackView(views: [mainTexCapsule, engineCapsule, compileCapsule, compileSpinner])
            stack.orientation = .horizontal
            stack.spacing = 8
            stack.alignment = .centerY
            item.view = stack
        case ToolbarID.rightGroup:
            item.label = L("Studio")
            let stack = NSStackView(views: [formatButton, symbolsButton, dayNight, themeCapsuleButton])
            stack.orientation = .horizontal
            stack.spacing = 7
            stack.alignment = .centerY
            item.view = stack
        default:
            return nil
        }
        return item
    }

    // MARK: - Opening Projects & Files

    @objc public func openProjectDialog() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = L("Choose a LaTeX project folder (supports iCloud Drive & Google Drive) or a .tex file.")
        panel.prompt = L("Open")
        panel.beginSheetModal(for: window!) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            self?.openProjectOrFile(at: url)
        }
    }

    public func openProjectOrFile(at url: URL) {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { return }

        if isDir.boolValue {
            openProjectFolder(url)
        } else {
            let folder = url.deletingLastPathComponent()
            openProjectFolder(folder, initialFile: url)
        }
    }

    public func openProjectFolder(_ folderURL: URL, initialFile: URL? = nil) {
        guard !isCompiling else {
            statusBuildLabel.stringValue = L("Stop the build before switching projects")
            NSSound.beep()
            return
        }
        guard confirmLeavingProject() else { return }
        compileOnSaveDebounce?.cancel()
        let stdFolder = folderURL.standardizedFileURL
        finishManuscriptHistory()
        manuscript = ManuscriptSession(root: stdFolder, owner: self)
        projectRootURL = stdFolder
        syncGeneration += 1
        editorVC.clearBuildDiagnostics()
        localSaves.removeAll()
        rebuildPending = false
        events = ProjectEvents(root: stdFolder) { [weak self] urls, dropped in
            guard let self, self.projectRootURL == stdFolder else { return }
            self.checkForExternalChanges()
            let inputs = Set(urls.map { $0.standardizedFileURL }).filter { url in
                guard ProjectEvents.isInput(url, root: stdFolder, main: self.mainTexURL) else { return false }
                if let saved = self.localSaves.removeValue(forKey: url), FileFingerprint.capture(at: url) == saved {
                    return false
                }
                return true
            }
            if dropped || !inputs.isEmpty || urls.contains(where: { ManuscriptHistory.isText($0.path) && !FileKind.isBuildArtifact($0) }) {
                self.manuscript?.record(L("Saved changes"))
            }
            guard dropped || !inputs.isEmpty else { return }
            if dropped || self.sidebarVC.treeNeedsRefresh(for: inputs) {
                self.refreshProjectTree()
            } else {
                self.rebuildProjectIntelligenceIndex(invalidating: inputs)
            }
            self.scheduleWordCountRefresh()
            self.scheduleAutomaticBuild()
        }
        AppSettings.shared.addRecentProject(stdFolder)
        lastBuildResult = nil

        editorVC.closeAllTabs()
        previewVC.clearCompiledPDF()

        window?.title = "LumenTex — \(stdFolder.lastPathComponent)"
        statusProjectLabel.stringValue = "▸  " + stdFolder.lastPathComponent
        statusProjectLabel.toolTip = stdFolder.path

        // Indicate shadow build protection for iCloud/Google Drive or special-symbol paths
        let pathStr = stdFolder.path
        if pathStr.contains("com~apple~CloudDocs") || pathStr.contains("Mobile Documents") {
            statusCloudBadge.stringValue = L("☁ iCloud Shadow Build")
        } else if pathStr.contains("GoogleDrive") || pathStr.contains("CloudStorage") {
            statusCloudBadge.stringValue = L("☁ Cloud Drive Shadow Build")
        } else if !ShadowBuildEngine.isSafeTeXPath(pathStr) {
            statusCloudBadge.stringValue = L("🛡 Safe Shadow Build")
        } else {
            statusCloudBadge.stringValue = L("Shadow Build")
        }

        // Detect main .tex and scan tree
        mainTexURL = MarkerPreferences(root: stdFolder).selected(.main, main: nil)
        if let initFile = initialFile, initFile.pathExtension.lowercased() == "tex" {
            if let text = try? String(contentsOf: initFile, encoding: .utf8),
               text.contains("\\documentclass") {
                mainTexURL = initFile.standardizedFileURL
            }
        }

        refreshProjectTree()

        // Open initial file or main .tex in the left editor
        if let fileToOpen = initialFile {
            handleOpenFile(fileToOpen)
        } else if let main = mainTexURL {
            editorVC.openFile(main)
        }

        // Load existing compiled PDF on the right if one already exists in the folder
        if let main = mainTexURL {
            let existingPDF = main.deletingPathExtension().appendingPathExtension("pdf")
            if FileManager.default.fileExists(atPath: existingPDF.path) {
                previewVC.loadCompiledPDF(at: existingPDF, switchToTab: true)
            }
        }

        statusBuildLabel.stringValue = L("Ready")
        manuscript?.record(L("Project opened"), debounce: false)
    }

    public func refreshProjectTree() {
        guard let root = projectRootURL else { return }
        let stagingDir = buildEngine.stagingDirectory(for: root)
        let nodes = ProjectScanner.scanProjectTree(
            at: root,
            showAuxFiles: AppSettings.shared.showAuxFiles,
            shadowStagingURL: stagingDir
        )
        allTexFiles = ProjectScanner.findAllTexFiles(in: root)
        if mainTexURL == nil || !FileManager.default.fileExists(atPath: mainTexURL!.path) {
            mainTexURL = ProjectScanner.detectMainTexFile(in: root, candidates: allTexFiles)
        }
        sidebarVC.updateProject(rootURL: root, nodes: nodes, mainTexURL: mainTexURL)
        rebuildMainTexPopup()
        rebuildProjectIntelligenceIndex()
        scheduleWordCountRefresh()
    }

    private func rebuildMainTexPopup() {
        guard let root = projectRootURL, !allTexFiles.isEmpty else {
            mainTexCapsule.options = []
            return
        }
        let prefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
        mainTexCapsule.options = allTexFiles.map { tex in
            let rel = tex.path.hasPrefix(prefix) ? String(tex.path.dropFirst(prefix.count)) : tex.lastPathComponent
            return EditorialDropdownCapsule.Option(title: rel, representedObject: tex)
        }
        if let main = mainTexURL, let idx = allTexFiles.firstIndex(of: main.standardizedFileURL) {
            mainTexCapsule.selectedIndex = idx
        }
    }

    private func handleOpenFile(_ url: URL, line: Int? = nil) {
        let kind = FileKind.detect(for: url)
        if kind.opensInPreviewPane {
            previewVC.openFigureOrPDF(at: url)
        } else {
            editorVC.openFile(url, line: line)
        }
    }

    // MARK: - Compilation

    @objc public func compileOrStop() {
        compileOnSaveDebounce?.cancel()
        rebuildPending = false
        if isCompiling {
            stopRequested = true
            buildEngine.cancelCurrentBuild()
            return
        }
        startCompilation()
    }

    private func scheduleAutomaticBuild() {
        compileOnSaveDebounce?.cancel()
        guard AppSettings.shared.compileOnSave, mainTexURL != nil else { return }
        if isCompiling {
            rebuildPending = true
            if automaticBuild { buildEngine.cancelCurrentBuild() }
            return
        }
        let work = DispatchWorkItem { [weak self] in
            guard let self, AppSettings.shared.compileOnSave, self.window?.isVisible == true,
                  self.window?.attachedSheet == nil, !self.editorVC.hasUnsavedChanges else { return }
            self.startCompilation(automatic: true)
        }
        compileOnSaveDebounce = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    public func startCompilation(automatic: Bool = false) {
        compileOnSaveDebounce?.cancel()
        guard !isCompiling else { return }
        guard let root = projectRootURL else {
            openProjectDialog()
            return
        }

        // If no main .tex set, fall back to active .tex tab
        var targetMain = mainTexURL
        if targetMain == nil, let active = editorVC.activeTab?.url, active.pathExtension.lowercased() == "tex" {
            targetMain = active
            mainTexURL = active
            sidebarVC.updateMainTex(active)
            refreshMarkers()
        }
        guard let mainURL = targetMain else {
            statusBuildLabel.stringValue = L("No .tex file selected")
            return
        }

        // Save all dirty files before compiling
        let edited = editorVC.openTabs.filter { $0.isDirty }.map { $0.url }
        guard editorVC.saveAllDirtyDocuments() else {
            statusBuildLabel.stringValue = L("Build stopped — save failed")
            return
        }

        for url in edited { localSaves[url] = FileFingerprint.capture(at: url) }
        syncGeneration += 1
        stopRequested = false
        automaticBuild = automatic
        isCompiling = true
        compileCapsule.isCompiling = true
        compileSpinner.startAnimation(nil)
        statusBuildLabel.stringValue = L("Compiling with %@...", selectedEngine.shortName)
        editorVC.resetBuildLogForNewBuild(automatic: automatic)

        let engine = selectedEngine
        let archive = manuscript
        let customBin = AppSettings.shared.customTeXBinPath

        buildQueue.async { [weak self] in
            guard let self = self else { return }
            let result = self.buildEngine.compile(
                projectRoot: root,
                mainTexURL: mainURL,
                engine: engine,
                customTeXBinPath: customBin,
                onLogChunk: { chunk in
                    DispatchQueue.main.async {
                        self.editorVC.appendBuildLogChunk(chunk)
                    }
                }
            )

            archive?.recordBuild(result)
            DispatchQueue.main.async {
                self.isCompiling = false
                defer {
                    self.checkForExternalChanges()
                    if self.rebuildPending {
                        self.rebuildPending = false
                        self.scheduleAutomaticBuild()
                    }
                }
                self.lastBuildResult = result
                self.compileCapsule.isCompiling = false
                self.compileSpinner.stopAnimation(nil)
                self.statusBuildLabel.stringValue = (result.success ? "✓   " : "") + result.summaryMessage
                let superseded = self.stopRequested || (automatic && self.rebuildPending)
                let reveal = result.shouldRevealOutput(automatic: automatic, superseded: superseded)
                self.editorVC.updateBuildResult(result, revealOutput: reveal)

                if let pdfURL = result.outputPDFURL {
                    self.previewVC.loadCompiledPDF(at: pdfURL, switchToTab: !automatic && !superseded)
                    if AppSettings.shared.showAuxFiles { self.refreshProjectTree() }
                }
            }
        }
    }

    func previewFailure() {
        guard !isCompiling, let result = lastBuildResult, !result.success,
              let pdf = result.stagingPDFURL, FileManager.default.fileExists(atPath: pdf.path) else {
            statusBuildLabel.stringValue = L("No failed build PDF available")
            return
        }
        let preview = result.stagingDirectory.deletingLastPathComponent().appendingPathComponent("Failed build.pdf")
        do {
            try Data(contentsOf: pdf).write(to: preview, options: .atomic)
            previewVC.openFigureOrPDF(at: preview)
        } catch { NSAlert(error: error).runModal() }
    }

    @objc public func cleanBuildCache() {
        guard !isCompiling, let root = projectRootURL else { return }
        let alert = NSAlert()
        alert.messageText = L("Clean build files in %@?", root.lastPathComponent)
        alert.informativeText = L("This removes the local build cache and common TeX outputs with matching source names, including .log and .out files in subfolders.")
        alert.addButton(withTitle: L("Cancel"))
        alert.addButton(withTitle: L("Clean"))
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        cleanFiles()
    }

    private func cleanFiles() {
        guard !isCompiling else { NSSound.beep(); return }
        guard let root = projectRootURL else { return }
        do {
            let outcome = try buildEngine.cleanAllBuildResiduals(for: root)
            let count = outcome.removedProjectFiles.count
            if count > 0 && outcome.clearedShadowCache {
                statusBuildLabel.stringValue = "Cleaned \(count) residual file\(count == 1 ? "" : "s") + build cache"
            } else if count > 0 {
                statusBuildLabel.stringValue = "Cleaned \(count) residual file\(count == 1 ? "" : "s")"
            } else if outcome.clearedShadowCache {
                statusBuildLabel.stringValue = L("Cleaned shadow build cache — ready to recompile")
            } else {
                statusBuildLabel.stringValue = L("Already clean (no residual build files found)")
            }
            refreshProjectTree()
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    @objc public func cleanAndRecompile() {
        guard !isCompiling else { NSSound.beep(); return }
        guard projectRootURL != nil else {
            openProjectDialog()
            return
        }
        guard let root = projectRootURL else { return }
        do { try buildEngine.cleanStagingDirectory(for: root) }
        catch { NSAlert(error: error).runModal(); return }
        startCompilation()
    }

    // MARK: - SyncTeX (Forward & Inverse)

    @objc public func triggerForwardSync() {
        guard let tab = editorVC.activeTab,
              tab.url.pathExtension.lowercased() == "tex",
              let root = projectRootURL,
              let main = mainTexURL else {
            return
        }
        let line = editorVC.textView.currentLineNumber()
        performForwardSync(url: tab.url, line: line, projectRoot: root, mainTexURL: main)
    }

    private func performForwardSync(url: URL, line: Int, projectRoot: URL, mainTexURL: URL) {
        guard lastBuildResult?.success != false else {
            statusBuildLabel.stringValue = L("SyncTeX needs a successful build")
            return
        }
        let stagingRoot = lastBuildResult?.stagingDirectory ?? buildEngine.stagingDirectory(for: projectRoot)
        let stagingPDF: URL
        if let resPDF = lastBuildResult?.stagingPDFURL {
            stagingPDF = resPDF
        } else {
            let rootPrefix = projectRoot.standardizedFileURL.path + "/"
            let relMain = mainTexURL.standardizedFileURL.path.hasPrefix(rootPrefix)
                ? String(mainTexURL.standardizedFileURL.path.dropFirst(rootPrefix.count))
                : mainTexURL.lastPathComponent
            let relPDF = (relMain as NSString).deletingPathExtension + ".pdf"
            stagingPDF = stagingRoot.appendingPathComponent(relPDF)
        }

        let path = AppSettings.shared.customTeXBinPath
        syncGeneration += 1
        let generation = syncGeneration
        syncQueue.async { [weak self] in
            let hit = SyncTeXService.shared.forwardSearch(realTexURL:url,line:line,stagingPDFURL:stagingPDF,
                stagingRoot:stagingRoot,projectRoot:projectRoot,customTeXBinPath:path)
            DispatchQueue.main.async {
                guard let self, self.syncGeneration == generation, self.projectRootURL == projectRoot,
                      self.mainTexURL == mainTexURL, self.editorVC.activeTab?.url == url else { return }
                if let hit {
                    self.previewVC.highlightSyncTeXLocation(hit)
                    self.statusBuildLabel.stringValue = "SyncTeX → Page \(hit.page)"
                } else {
                    self.statusBuildLabel.stringValue = L("SyncTeX unavailable (compile first)")
                }
            }
        }
    }

    // MARK: - Context-Aware Find (⌘F / ⌥⌘F / ⌘G / ⇧⌘G)

    private func isPreviewPaneFocused() -> Bool {
        guard let responder = window?.firstResponder as? NSView else { return false }
        return responder.isDescendant(of: previewVC.view)
    }

    @objc public func performContextAwareFind() {
        if isPreviewPaneFocused() && previewVC.isViewingSearchablePDF {
            previewVC.showFindBar()
        } else {
            editorVC.showFindBar(replace: false)
        }
    }

    @objc public func performFindInPDF() {
        if previewVC.isViewingSearchablePDF {
            previewVC.showFindBar()
        }
    }

    @objc public func performFindAndReplace() {
        editorVC.showFindBar(replace: true)
    }

    @objc public func performContextAwareFindNext() {
        if isPreviewPaneFocused() || (!previewVC.findBar.isHidden && editorVC.findBar.isHidden) {
            previewVC.findNext()
        } else {
            editorVC.findNext()
        }
    }

    @objc public func performContextAwareFindPrevious() {
        if isPreviewPaneFocused() || (!previewVC.findBar.isHidden && editorVC.findBar.isHidden) {
            previewVC.findPrevious()
        } else {
            editorVC.findPrevious()
        }
    }

    // MARK: - Actions

    @objc public func toggleSidebar() {
        isSidebarCollapsed.toggle()
        sidebarVC.view.isHidden = isSidebarCollapsed
        splitView.adjustSubviews()
        if !isSidebarCollapsed {
            let targetW = min(max(lastSidebarWidth, SidebarViewController.railWidth), 620)
            splitView.setPosition(targetW, ofDividerAt: 0)
        }
    }

    @objc public func toggleAppearancePopover() {
        if appearancePopover.isShown {
            appearancePopover.close()
        } else {
            appearancePopoverVC.refreshState()
            appearancePopover.show(relativeTo: themeCapsuleButton.bounds, of: themeCapsuleButton, preferredEdge: .maxY)
        }
    }

    @objc func formatSource() {
        guard editorVC.canFormatSource else { NSSound.beep(); return }
        let count = editorVC.formatSentences()
        if !isCompiling {
            statusBuildLabel.stringValue = count == 0 ? L("No sentence breaks added") : L("Line breaks added: %@", String(count))
        }
    }

    @objc public func toggleSymbolPicker() {
        if symbolPopover.isShown {
            symbolPopover.close()
        } else {
            symbolPopover.show(relativeTo: symbolsButton.bounds, of: symbolsButton, preferredEdge: .maxY)
        }
    }

    @objc public func previewEquationAtCaret() {
        editorVC.previewEquationAtCaret()
    }

    @objc public func triggerAutocomplete() {
        editorVC.triggerAutocomplete()
    }

    @objc public func toggleLogDrawer() {
        editorVC.toggleLogDrawer()
    }

    @objc public func openSettings() {
        onOpenSettings?()
    }

    @objc public func resetSplitRatio() {
        positionPanes(fraction: 0.5)
    }

    @objc public func zoomInActivePane() {
        if isPreviewPaneFocused() {
            previewVC.zoomIn()
        } else {
            AppSettings.shared.editorFontSize += 1
        }
    }

    @objc public func zoomOutActivePane() {
        if isPreviewPaneFocused() {
            previewVC.zoomOut()
        } else {
            AppSettings.shared.editorFontSize -= 1
        }
    }

    @objc public func zoomResetActivePane() {
        if isPreviewPaneFocused() {
            previewVC.zoomFitWidth()
        } else {
            AppSettings.shared.editorFontSize = 13.5
        }
    }

    // MARK: - SidebarDelegate

    public func sidebar(_ sidebar: SidebarViewController, didSelectFile url: URL) {
        handleOpenFile(url)
    }

    public func sidebar(_ sidebar: SidebarViewController, didSetMainTex url: URL) {
        guard !isCompiling else { sidebarVC.updateMainTex(mainTexURL); return }
        if url.standardizedFileURL != mainTexURL {
            syncGeneration += 1
            lastBuildResult = nil
            let pdf = url.deletingPathExtension().appendingPathExtension("pdf")
            if FileManager.default.fileExists(atPath:pdf.path) {
                previewVC.loadCompiledPDF(at:pdf,switchToTab:false)
            } else {
                previewVC.clearCompiledPDF(keepingFigures:true)
            }
            editorVC.clearBuildDiagnostics()
        }
        if let root = projectRootURL {
            MarkerPreferences(root: root).set(.main, main: nil, to: url)
        }
        mainTexURL = url.standardizedFileURL
        rebuildProjectIntelligenceIndex()
        scheduleWordCountRefresh()
        sidebarVC.updateMainTex(mainTexURL)
        rebuildMainTexPopup()
    }

    public func sidebar(_ sidebar: SidebarViewController, didRequestNewFileIn directory: URL) {
        editorVC.createNewUntitledFile(in: directory)
    }

    public func sidebar(_ sidebar: SidebarViewController, didSelectOutlineItem item: OutlineItem) {
        editorVC.textView.scrollToLine(item.lineNumber, flash: true)
        window?.makeFirstResponder(editorVC.textView)
    }

    public func sidebarDidRequestOpenFolder(_ sidebar: SidebarViewController) {
        openProjectDialog()
    }

    public func sidebarDidRequestRefresh(_ sidebar: SidebarViewController) {
        refreshProjectTree()
    }

    // MARK: - EditorPaneDelegate

    public func editorPane(_ pane: EditorPaneViewController, didChangeActiveDocument url: URL?, content: String) {
        formatButton.isEnabled = pane.canFormatSource
        sidebarVC.markActiveFile(url)
        outlineGeneration += 1
        outlineWork?.cancel()
        let revision = outlineGeneration
        if let u = url, FileKind.detect(for: u) == .latex {
            refreshMarkers(after: 0.45)
            let work = DispatchWorkItem { [weak self] in
                let outline = ProjectScanner.extractOutline(from: content)
                DispatchQueue.main.async {
                    guard let self, self.outlineGeneration == revision else { return }
                    self.sidebarVC.updateOutline(outline)
                }
            }
            outlineWork = work
            indexQueue.asyncAfter(deadline: .now() + 0.15, execute: work)
        } else {
            sidebarVC.updateOutline([])
        }
        updateCursorStatus()
        scheduleWordCountRefresh()
    }

    public func editorPane(_ pane: EditorPaneViewController, didSaveDocument url: URL) {
        // The save callback already schedules a build. Ignore its matching filesystem echo.
        localSaves[url.standardizedFileURL] = FileFingerprint.capture(at: url)
        manuscript?.record(L("Saved changes"))
        // Only refresh sidebar if this is a brand-new .tex file not yet tracked (avoids disrupting folder state on ⌘S)
        let stdURL = url.standardizedFileURL
        if stdURL.pathExtension.lowercased() == "tex", !allTexFiles.contains(stdURL) {
            refreshProjectTree()
        } else if stdURL.pathExtension.lowercased() == "bib" || stdURL.pathExtension.lowercased() == "tex" {
            rebuildProjectIntelligenceIndex()
            scheduleWordCountRefresh()
        }
        statusBuildLabel.stringValue = L("Saved %@", url.lastPathComponent)
        scheduleAutomaticBuild()
    }

    public func editorPane(_ pane: EditorPaneViewController, didReloadExternallyModifiedDocument url: URL) {
        if events == nil { scheduleAutomaticBuild() }
        statusBuildLabel.stringValue = L("Reloaded %@ (updated on disk)", url.lastPathComponent)
        rebuildProjectIntelligenceIndex()
        scheduleWordCountRefresh()
    }

    public func editorPane(_ pane: EditorPaneViewController, didRequestForwardSync url: URL, line: Int) {
        guard let root = projectRootURL, let main = mainTexURL else { return }
        performForwardSync(url: url, line: line, projectRoot: root, mainTexURL: main)
    }

    public func editorPane(_ pane: EditorPaneViewController, didSelectDiagnostic diagnostic: BuildDiagnostic) {
        if let fileURL = diagnostic.fileURL, FileManager.default.fileExists(atPath: fileURL.path) {
            editorVC.openFile(fileURL, line: diagnostic.line)
        } else if let line = diagnostic.line, let main = mainTexURL {
            editorVC.openFile(main, line: line)
        }
    }

    public func editorPane(_ pane: EditorPaneViewController, didRequestInstallMissingPackages files: [String]) {
        guard !isCompiling else { return }
        statusBuildLabel.stringValue = "Installing \(files.joined(separator: ", ")) via tlmgr..."
        compileSpinner.startAnimation(nil)
        editorVC.setLogDrawerVisible(true)
        let customBin = AppSettings.shared.customTeXBinPath

        buildQueue.async { [weak self] in
            guard let self = self else { return }
            let res = self.buildEngine.installMissingPackages(
                files,
                customTeXBinPath: customBin,
                onLogChunk: { chunk in
                    DispatchQueue.main.async {
                        self.editorVC.appendBuildLogChunk(chunk)
                    }
                }
            )
            DispatchQueue.main.async {
                self.compileSpinner.stopAnimation(nil)
                self.editorVC.resetInstallButtonState()
                if res.success {
                    self.statusBuildLabel.stringValue = "Installed \(res.installedPackages.joined(separator: ", ")) — recompiling..."
                    self.startCompilation()
                } else {
                    self.statusBuildLabel.stringValue = L("Package install failed (check Build Log)")
                }
            }
        }
    }

    // MARK: - PreviewPaneDelegate (Inverse SyncTeX)

    public func previewPane(_ pane: PreviewPaneViewController, didRequestInverseSync page: Int, xTopLeft: CGFloat, yTopLeft: CGFloat) {
        guard let root = projectRootURL, let main = mainTexURL else { return }
        guard lastBuildResult?.success != false else {
            statusBuildLabel.stringValue = L("SyncTeX needs a successful build")
            return
        }
        let stagingRoot = lastBuildResult?.stagingDirectory ?? buildEngine.stagingDirectory(for: root)
        let stagingPDF: URL
        if let resPDF = lastBuildResult?.stagingPDFURL {
            stagingPDF = resPDF
        } else {
            let rootPrefix = root.standardizedFileURL.path + "/"
            let relMain = main.standardizedFileURL.path.hasPrefix(rootPrefix)
                ? String(main.standardizedFileURL.path.dropFirst(rootPrefix.count))
                : main.lastPathComponent
            let relPDF = (relMain as NSString).deletingPathExtension + ".pdf"
            stagingPDF = stagingRoot.appendingPathComponent(relPDF)
        }

        let path = AppSettings.shared.customTeXBinPath
        syncGeneration += 1
        let generation = syncGeneration
        syncQueue.async { [weak self] in
            let hit = SyncTeXService.shared.inverseSearch(page:page,xTopLeft:xTopLeft,yTopLeft:yTopLeft,
                stagingPDFURL:stagingPDF,stagingRoot:stagingRoot,projectRoot:root,customTeXBinPath:path)
            DispatchQueue.main.async {
                guard let self, self.syncGeneration == generation, self.projectRootURL == root,
                      self.mainTexURL == main, self.previewVC.activeTabIndex == 0 else { return }
                if let hit, FileManager.default.fileExists(atPath:hit.fileURL.path) {
                    self.editorVC.openFile(hit.fileURL,line:hit.line)
                    self.statusBuildLabel.stringValue = "SyncTeX → \(hit.fileURL.lastPathComponent):\(hit.line)"
                } else {
                    self.statusBuildLabel.stringValue = L("SyncTeX inverse search unavailable (compile first)")
                }
            }
        }
    }

    // MARK: - NSWindowDelegate

    public func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard confirmLeavingProject() else { return false }
        if UserDefaults.standard.bool(forKey: "quitOnClose") {
            finishManuscriptHistory()
            editorVC.closeAllTabs()
            DispatchQueue.main.async { NSApp.terminate(nil) }
            return true
        }
        // Keep the editor, undo stack and preview available for a Dock reopen.
        if editorVC.hasUnsavedChanges { editorVC.discardDirtyTabs() }
        manuscript?.hidePanel()
        codex?.hidePanel()
        sender.orderOut(nil)
        return false
    }

    func confirmLeavingProject() -> Bool {
        guard codex?.transferring != true else { NSSound.beep(); return false }
        if editorVC.hasUnsavedChanges {
            let alert = NSAlert()
            alert.messageText = L("You have unsaved changes.")
            alert.informativeText = L("Do you want to save all modified files before leaving this project?")
            alert.addButton(withTitle: L("Save All"))
            alert.addButton(withTitle: L("Discard Changes"))
            alert.addButton(withTitle: L("Cancel"))
            let response = alert.runModal()
            if response == .alertThirdButtonReturn { return false }
            if response == .alertFirstButtonReturn {
                return editorVC.saveAllDirtyDocuments()
            }
        }
        return true
    }
}

extension MainWindowController {
    var manuscriptEngine: String { selectedEngine.rawValue }
    var manuscriptLog: String { lastBuildResult?.mainTexURL == mainTexURL ? lastBuildResult?.logOutput ?? "" : "" }
    var canEditHistory: Bool { !isCompiling && window?.attachedSheet == nil && !editorVC.hasUnsavedChanges }

    func askCodex(connect: Bool = false) {
        guard let root = projectRootURL else { openProjectDialog(); return }
        if codex == nil { codex = CodexSession(owner: self, root: root) }
        codex?.present(connect: connect)
    }

    func finishManuscriptHistory() {
        syncGeneration += 1
        codex?.shutdown()
        codex = nil
        manuscript?.close()
        manuscript = nil
    }

    func showManuscript(_ page: ManuscriptPage) {
        guard let manuscript else { openProjectDialog(); return }
        manuscript.show(page)
    }

    func historyWarning(_ message: String) {
        statusBuildLabel.stringValue = "History · " + message
    }

    func locateManuscriptFile(_ url: URL, line: Int, sync: Bool) {
        window?.makeKeyAndOrderFront(nil)
        handleOpenFile(url, line: line)
        if sync, let root = projectRootURL, let main = mainTexURL {
            performForwardSync(url: url, line: line, projectRoot: root, mainTexURL: main)
        }
    }

    func didEditManuscript() {
        lastBuildResult = nil
        editorVC.closeMissingCleanTabs()
        editorVC.checkOpenTabsForExternalChanges()
        previewVC.checkExternalChanges()
        refreshProjectTree()
        statusBuildLabel.stringValue = L("Updated saved files · Recompile to refresh the PDF")
    }
}
