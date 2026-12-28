import AppKit
import PDFKit
import WebKit
import LumenTexCore

public final class PreviewTab {
    public enum ContentType {
        case compiledPDF
        case pdfFile
        case imageFile
    }

    fileprivate var linkHistory: [SyncTeXPDFView.ReadingPosition] = []
    public let id = UUID()
    public var title: String
    public var url: URL?
    public var lastDiskFingerprint: FileFingerprint?
    public let contentType: ContentType
    public var isClosable: Bool { contentType != .compiledPDF }

    public init(title: String, url: URL?, contentType: ContentType) {
        self.title = title
        self.url = url?.standardizedFileURL
        self.contentType = contentType
        if let u = self.url {
            self.lastDiskFingerprint = FileFingerprint.capture(at: u)
        }
    }
}

public protocol PreviewPaneDelegate: AnyObject {
    func previewPane(_ pane: PreviewPaneViewController, didRequestInverseSync page: Int, xTopLeft: CGFloat, yTopLeft: CGFloat)
}

public final class PreviewPaneViewController: NSViewController {
    public weak var delegate: PreviewPaneDelegate?

    public private(set) var tabs: [PreviewTab] = []
    public private(set) var activeTabIndex: Int = 0

    public var activeTab: PreviewTab? {
        tabs.indices.contains(activeTabIndex) ? tabs[activeTabIndex] : nil
    }

    // Tab bar
    private let tabBarBg = NSView()
    private let tabBarScroll = NSScrollView()
    private let tabStack = NSStackView()

    // PDF Search bar (⌘F)
    public let findBar = FindBarView(supportsReplace: false, placeholder: L("Find in PDF (⌘F)..."))

    // PDF Controls bar
    private let controlsBar = NSView()
    private let pageLabel = NSTextField(labelWithString: L("No PDF"))
    private let zoomLabel = NSTextField(labelWithString: "100%")
    private let returnBtn = NSButton()
    private let prevPageBtn = NSButton()
    private let nextPageBtn = NSButton()
    private let zoomOutBtn = NSButton()
    private let zoomInBtn = NSButton()
    private let fitWidthBtn = NSButton()
    private let searchToggleBtn = NSButton()
    private let syncHintLabel = NSTextField(labelWithString: L("⌘-Click → Source"))

    // Content viewers
    private let contentContainer = NSView()
    public let pdfView = SyncTeXPDFView()
    private lazy var linkOverlay = PDFLinkOverlay(pdf: pdfView)
    private let imageScrollView = NSScrollView()
    private let imageView = NSImageView()
    private let svgWebView = WKWebView()
    private let emptyStateView = NSView()
    private let emptyTitleLabel = NSTextField(labelWithString: L("PDF Preview"))
    private let emptySubtitleLabel = NSTextField(labelWithString: L("Press ⌘B to typeset your manuscript, or click any PDF or figure in the sidebar."))

    // Search state
    private var pdfMatches: [PDFSelection] = []
    private var currentMatchIndex: Int? = nil
    private var imageZoomScale: CGFloat = 1.0
    private var currentImageNaturalSize: NSSize = .zero
    private var lastCompiledPDFURL: URL?

    public override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 700))
        tabs = [PreviewTab(title: L("Compiled PDF"), url: nil, contentType: .compiledPDF)]
        activeTabIndex = 0
        setupUI()
        observePDFNotifications()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    func refreshLanguage(from old: InterfaceLanguage) {
        for area in [emptyStateView, controlsBar, findBar] { area.refreshLabels(from: old) }
        updateReturnLabels()
        if let tab = tabs.first, tab.url == nil { tab.title = L("Compiled PDF") }
        rebuildTabBar()
    }

    private func setupUI() {
        // Tab bar

        tabBarBg.wantsLayer = true
        tabBarBg.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        tabBarBg.translatesAutoresizingMaskIntoConstraints = false

        tabBarScroll.drawsBackground = false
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
        findBar.onQueryChanged = { [weak self] _, _, _ in self?.performPDFSearch(jumpToFirst: true) }
        findBar.onFindNext = { [weak self] in self?.findNext() }
        findBar.onFindPrevious = { [weak self] in self?.findPrevious() }
        findBar.onClose = { [weak self] in self?.hideFindBar() }

        // Controls bar
        setupControlsBar()

        // Content container
        contentContainer.translatesAutoresizingMaskIntoConstraints = false

        // PDFView
        pdfView.translatesAutoresizingMaskIntoConstraints = false
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.displaysPageBreaks = true
        refreshPaperColor()
        pdfView.pageBreakMargins = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        pdfView.onFollowLink = { [weak self] position, destination in
            guard let self, let tab = self.activeTab, tab.contentType != .imageFile else { return }
            if tab.linkHistory.count == 64 { tab.linkHistory.removeFirst() }
            tab.linkHistory.append(position)
            self.linkOverlay.show(destination)
            self.updateReturnButton()
        }
        pdfView.onInverseSync = { [weak self] page, x, y in
            guard let self = self else { return }
            if self.activeTab?.contentType == .compiledPDF {
                self.delegate?.previewPane(self, didRequestInverseSync: page, xTopLeft: x, yTopLeft: y)
            }
        }

        // Image scroll view for figures
        imageScrollView.translatesAutoresizingMaskIntoConstraints = false
        imageScrollView.hasVerticalScroller = true
        imageScrollView.hasHorizontalScroller = true
        imageScrollView.autohidesScrollers = true
        imageScrollView.allowsMagnification = true
        imageScrollView.minMagnification = 0.1
        imageScrollView.maxMagnification = 10.0
        imageScrollView.backgroundColor = NSColor.windowBackgroundColor
        imageScrollView.drawsBackground = true
        imageScrollView.borderType = .noBorder

        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.imageAlignment = .alignCenter
        imageScrollView.documentView = imageView
        imageScrollView.isHidden = true

        // SVG WebView fallback
        svgWebView.translatesAutoresizingMaskIntoConstraints = false
        svgWebView.isHidden = true

        // Empty state
        setupEmptyState()

        contentContainer.addSubview(pdfView)
        contentContainer.addSubview(linkOverlay)
        contentContainer.addSubview(imageScrollView)
        contentContainer.addSubview(svgWebView)
        contentContainer.addSubview(emptyStateView)

        for sub in [pdfView, linkOverlay, imageScrollView, svgWebView, emptyStateView] {
            sub.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                sub.topAnchor.constraint(equalTo: contentContainer.topAnchor),
                sub.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor),
                sub.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
                sub.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor)
            ])
        }

        let tools = NSStackView(views: [tabBarBg, controlsBar])
        tools.orientation = .horizontal
        tools.alignment = .centerY
        tools.spacing = 0
        let tabMin = tabBarBg.widthAnchor.constraint(greaterThanOrEqualToConstant: 112)
        tabMin.priority = .defaultHigh
        tabMin.isActive = true
        tabBarBg.setContentHuggingPriority(.defaultLow,for:.horizontal)
        let mainStack = NSStackView(views: [tools, findBar, contentContainer])
        mainStack.orientation = .vertical
        mainStack.alignment = .width
        mainStack.spacing = 0
        mainStack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(mainStack)

        NSLayoutConstraint.activate([
            mainStack.topAnchor.constraint(equalTo: view.topAnchor),
            mainStack.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            mainStack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            mainStack.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        rebuildTabBar()
        refreshActiveTabDisplay(preservePosition: false)
    }

    func refreshPaperColor() {
        let dark = NSApp.effectiveAppearance.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua
        let surface = dark ? NSColor(srgbRed:0.13,green:0.135,blue:0.152,alpha:1) :
            NSColor(srgbRed:0.91,green:0.905,blue:0.89,alpha:1)
        pdfView.backgroundColor = surface
        let bar = dark ? NSColor(srgbRed:0.12,green:0.124,blue:0.14,alpha:1) :
            NSColor(srgbRed:0.98,green:0.976,blue:0.966,alpha:1)
        tabBarBg.layer?.backgroundColor = bar.cgColor
        controlsBar.layer?.backgroundColor = bar.cgColor
    }

    private func setupControlsBar() {
        controlsBar.wantsLayer = true
        controlsBar.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        controlsBar.translatesAutoresizingMaskIntoConstraints = false

        configureIconBtn(returnBtn, symbol: "arrow.uturn.backward", tooltip: L("Return to previous reading position"), action: #selector(returnToReadingPosition))
        linkOverlay.back.target = self
        linkOverlay.back.action = #selector(returnToReadingPosition)
        updateReturnLabels()
        configureIconBtn(prevPageBtn, symbol: "chevron.left", tooltip: L("Previous Page"), action: #selector(goPrevPage))
        configureIconBtn(nextPageBtn, symbol: "chevron.right", tooltip: L("Next Page"), action: #selector(goNextPage))
        configureIconBtn(zoomOutBtn, symbol: "minus.magnifyingglass", tooltip: L("Zoom Out (⌘-)"), action: #selector(zoomOut))
        configureIconBtn(zoomInBtn, symbol: "plus.magnifyingglass", tooltip: L("Zoom In (⌘+)"), action: #selector(zoomIn))
        configureIconBtn(fitWidthBtn, symbol: "arrow.left.and.right.righttriangle.left.righttriangle.right", tooltip: L("Fit Width"), action: #selector(zoomFitWidth))
        configureIconBtn(searchToggleBtn, symbol: "magnifyingglass", tooltip: L("Search PDF (⌘F)"), action: #selector(toggleFindBar))

        pageLabel.font = TexTypography.uiMono(sizeDelta: -1.5)
        pageLabel.textColor = .secondaryLabelColor
        pageLabel.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)

        zoomLabel.font = TexTypography.uiMono(sizeDelta: -1.5)
        zoomLabel.textColor = .secondaryLabelColor
        zoomLabel.alignment = .center
        zoomLabel.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)

        syncHintLabel.font = TexTypography.uiFont(sizeDelta: -2.0)
        syncHintLabel.textColor = .tertiaryLabelColor
        syncHintLabel.lineBreakMode = .byTruncatingTail
        syncHintLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let row = NSStackView(views: [
            returnBtn, prevPageBtn, pageLabel, nextPageBtn,
            zoomOutBtn, zoomLabel, zoomInBtn, fitWidthBtn, searchToggleBtn
        ])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 9
        row.setCustomSpacing(20,after:nextPageBtn)
        row.setCustomSpacing(16,after:fitWidthBtn)
        row.translatesAutoresizingMaskIntoConstraints = false
        controlsBar.addSubview(row)

        let sep = NSBox()
        sep.boxType = .separator
        sep.translatesAutoresizingMaskIntoConstraints = false
        controlsBar.addSubview(sep)

        NSLayoutConstraint.activate([
            controlsBar.heightAnchor.constraint(equalToConstant: 39),
            row.leadingAnchor.constraint(equalTo: controlsBar.leadingAnchor, constant: 8),
            row.trailingAnchor.constraint(equalTo: controlsBar.trailingAnchor, constant: -8),
            row.centerYAnchor.constraint(equalTo: controlsBar.centerYAnchor),
            sep.leadingAnchor.constraint(equalTo: controlsBar.leadingAnchor),
            sep.trailingAnchor.constraint(equalTo: controlsBar.trailingAnchor),
            sep.bottomAnchor.constraint(equalTo: controlsBar.bottomAnchor)
        ])
    }

    private func configureIconBtn(_ btn: NSButton, symbol: String, tooltip: String, action: Selector) {
        btn.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip)
        btn.isBordered = false
        btn.controlSize = .small
        btn.toolTip = tooltip
        btn.target = self
        btn.action = action
    }

    private func setupEmptyState() {
        emptyStateView.translatesAutoresizingMaskIntoConstraints = false
        emptyStateView.wantsLayer = true
        emptyStateView.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor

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

    private func observePDFNotifications() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(updatePDFStatusLabels),
            name: .PDFViewPageChanged,
            object: pdfView
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(updatePDFStatusLabels),
            name: .PDFViewScaleChanged,
            object: pdfView
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(applyPreviewTypography),
            name: AppSettings.didChangeNotification,
            object: nil
        )
    }

    @objc private func applyPreviewTypography() {
        emptyTitleLabel.font = TexTypography.editorialHeading(sizeDelta: 5, weight: .semibold)
        emptySubtitleLabel.font = TexTypography.uiFont(sizeDelta: -0.5)
        pageLabel.font = TexTypography.uiMono(sizeDelta: -1.5)
        zoomLabel.font = TexTypography.uiMono(sizeDelta: -1.5)
        syncHintLabel.font = TexTypography.uiFont(sizeDelta: -2.0)
        rebuildTabBar()
    }

    // MARK: - Loading PDFs & Figures

    public func loadCompiledPDF(at url: URL, switchToTab: Bool = true) {
        let stdURL = url.standardizedFileURL
        let isSameFile = (lastCompiledPDFURL == stdURL)
        lastCompiledPDFURL = stdURL

        if let compiledTab = tabs.first {
            if !isSameFile { compiledTab.linkHistory.removeAll() }
            compiledTab.url = stdURL
            compiledTab.title = stdURL.lastPathComponent
            compiledTab.lastDiskFingerprint = FileFingerprint.capture(at: stdURL)
        }
        if !switchToTab { rebuildTabBar() }

        if switchToTab {
            activeTabIndex = 0
            rebuildTabBar()
            refreshActiveTabDisplay(preservePosition: isSameFile)
        } else if activeTabIndex == 0 {
            refreshActiveTabDisplay(preservePosition: isSameFile)
        }
    }

    public func clearCompiledPDF(keepingFigures: Bool = false) {
        lastCompiledPDFURL = nil
        if let compiledTab = tabs.first {
            compiledTab.linkHistory.removeAll()
            compiledTab.url = nil
            compiledTab.title = L("Compiled PDF")
        }
        if keepingFigures && activeTabIndex != 0 {
            rebuildTabBar()
            return
        }
        if !keepingFigures && tabs.count > 1 {
            tabs.removeSubrange(1..<tabs.count)
        }
        activeTabIndex = 0
        pdfView.document = nil
        rebuildTabBar()
        refreshActiveTabDisplay(preservePosition: false)
    }

    public func openFigureOrPDF(at url: URL) {
        let stdURL = url.standardizedFileURL
        let kind = FileKind.detect(for: stdURL)

        if let compiledURL = tabs.first?.url, compiledURL == stdURL {
            selectTab(at: 0)
            return
        }

        if let existingIdx = tabs.firstIndex(where: { $0.url == stdURL }) {
            selectTab(at: existingIdx)
            return
        }

        let contentType: PreviewTab.ContentType = (kind == .pdf) ? .pdfFile : .imageFile
        let newTab = PreviewTab(title: stdURL.lastPathComponent, url: stdURL, contentType: contentType)
        tabs.append(newTab)
        selectTab(at: tabs.count - 1)
    }

    public func selectTab(at index: Int) {
        guard tabs.indices.contains(index) else { return }
        activeTabIndex = index
        rebuildTabBar()
        refreshActiveTabDisplay(preservePosition: false)
    }

    public func closeTab(at index: Int) {
        guard tabs.indices.contains(index), tabs[index].isClosable else { return }
        tabs.remove(at: index)
        if activeTabIndex != index {
            if activeTabIndex > index { activeTabIndex -= 1 }
            rebuildTabBar()
            return
        }
        if activeTabIndex >= tabs.count {
            activeTabIndex = max(0, tabs.count - 1)
        }
        rebuildTabBar()
        refreshActiveTabDisplay(preservePosition: false)
    }

    private func refreshActiveTabDisplay(preservePosition: Bool) {
        guard let tab = activeTab else { return }

        linkOverlay.clear()
        defer { updateReturnButton() }
        switch tab.contentType {
        case .compiledPDF, .pdfFile:
            imageScrollView.isHidden = true
            svgWebView.isHidden = true

            guard let url = tab.url,
                  let data = try? Data(contentsOf: url),
                  let newDoc = PDFDocument(data: data) else {
                pdfView.document = nil
                pdfView.isHidden = true
                emptyStateView.isHidden = false
                searchToggleBtn.isEnabled = false
                syncHintLabel.isHidden = true
                pageLabel.stringValue = L("No PDF")
                zoomLabel.stringValue = "—"
                return
            }

            var savedPageIdx: Int?
            var savedPoint: NSPoint?
            var savedScale: CGFloat?
            var savedAutoScales: Bool?
            if preservePosition, let currentDoc = pdfView.document, let curPage = pdfView.currentPage {
                savedPageIdx = currentDoc.index(for: curPage)
                savedScale = pdfView.scaleFactor
                savedAutoScales = pdfView.autoScales
                let visRect = pdfView.convert(pdfView.bounds, to: curPage)
                savedPoint = NSPoint(x: visRect.minX, y: visRect.maxY)
            }

            pdfView.isHidden = false
            emptyStateView.isHidden = true
            searchToggleBtn.isEnabled = true
            syncHintLabel.isHidden = (tab.contentType != .compiledPDF)
            prevPageBtn.isHidden = false
            nextPageBtn.isHidden = false

            tab.linkHistory.removeAll { $0.index >= newDoc.pageCount }
            pdfView.document = newDoc

            if let idx = savedPageIdx, let scale = savedScale, let autoScales = savedAutoScales {
                pdfView.autoScales = autoScales
                if !autoScales {
                    pdfView.scaleFactor = scale
                }
                let clampedIdx = min(idx, max(0, newDoc.pageCount - 1))
                if let targetPage = newDoc.page(at: clampedIdx) {
                    if let pt = savedPoint {
                        pdfView.go(to: PDFDestination(page: targetPage, at: pt))
                    } else {
                        pdfView.go(to: targetPage)
                    }
                }
            } else {
                pdfView.autoScales = true
            }

            updatePDFStatusLabels()

            if !findBar.isHidden && !findBar.query.isEmpty {
                performPDFSearch(jumpToFirst: false)
            }

        case .imageFile:
            pdfView.isHidden = true
            findBar.isHidden = true
            syncHintLabel.isHidden = true
            searchToggleBtn.isEnabled = false
            prevPageBtn.isHidden = true
            nextPageBtn.isHidden = true

            guard let url = tab.url else {
                imageScrollView.isHidden = true
                svgWebView.isHidden = true
                emptyStateView.isHidden = false
                return
            }

            if url.pathExtension.lowercased() == "svg" {
                imageScrollView.isHidden = true
                emptyStateView.isHidden = true
                svgWebView.isHidden = false
                svgWebView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
                pageLabel.stringValue = L("SVG Figure")
                zoomLabel.stringValue = L("Fit")
                return
            }

            svgWebView.isHidden = true
            if let img = NSImage(contentsOf: url) {
                imageScrollView.isHidden = false
                emptyStateView.isHidden = true
                imageView.image = img
                let size = img.size.width > 0 ? img.size : NSSize(width: 600, height: 400)
                currentImageNaturalSize = size
                fitImageToView()
                pageLabel.stringValue = "\(Int(size.width)) × \(Int(size.height)) px"
            } else {
                imageScrollView.isHidden = true
                emptyStateView.isHidden = false
                emptyTitleLabel.stringValue = L("Cannot Preview Figure")
                emptySubtitleLabel.stringValue = "Unsupported image format: \(url.lastPathComponent)"
            }
        }
    }

    private func fitImageToView() {
        guard currentImageNaturalSize.width > 0 && currentImageNaturalSize.height > 0 else { return }
        let avail = imageScrollView.contentSize
        let sx = (avail.width - 24) / currentImageNaturalSize.width
        let sy = (avail.height - 24) / currentImageNaturalSize.height
        let scale = max(0.1, min(1.0, min(sx, sy)))
        setImageZoom(scale)
    }

    private func setImageZoom(_ scale: CGFloat) {
        imageZoomScale = min(max(scale, 0.1), 8.0)
        let w = currentImageNaturalSize.width * imageZoomScale
        let h = currentImageNaturalSize.height * imageZoomScale
        imageView.frame = NSRect(x: 0, y: 0, width: max(w, 20), height: max(h, 20))
        zoomLabel.stringValue = "\(Int(round(imageZoomScale * 100)))%"
    }

    @objc private func updatePDFStatusLabels() {
        guard activeTab?.contentType != .imageFile else { return }
        if let doc = pdfView.document, doc.pageCount > 0 {
            let cur = (pdfView.currentPage.map { doc.index(for: $0) } ?? 0) + 1
            pageLabel.stringValue = "\(cur) / \(doc.pageCount)"
            zoomLabel.stringValue = "\(Int(round(pdfView.scaleFactor * 100)))%"
        } else {
            pageLabel.stringValue = L("No PDF")
            zoomLabel.stringValue = "—"
        }
    }

    // MARK: - Tab Bar Rendering

    private func rebuildTabBar() {
        for sub in tabStack.arrangedSubviews {
            tabStack.removeArrangedSubview(sub)
            sub.removeFromSuperview()
        }

        for (idx, tab) in tabs.enumerated() {
            let isActive = (idx == activeTabIndex)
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

            let iconName: String
            switch tab.contentType {
            case .compiledPDF: iconName = "doc.richtext"
            case .pdfFile: iconName = "doc.fill"
            case .imageFile: iconName = "photo"
            }

            let iconView = NSImageView(image: NSImage(systemSymbolName: iconName, accessibilityDescription: nil) ?? NSImage())
            iconView.contentTintColor = isActive ? .systemRed : .secondaryLabelColor
            iconView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 11, weight: .medium)

            let titleBtn = NSButton(title: tab.title, target: self, action: #selector(handleTabClicked(_:)))
            titleBtn.tag = idx
            titleBtn.isBordered = false
            titleBtn.font = TexTypography.uiFont(sizeDelta: -0.5, weight: isActive ? .semibold : .regular)
            titleBtn.contentTintColor = isActive ? .labelColor : .secondaryLabelColor
            titleBtn.toolTip = tab.url?.path ?? L("Compiled PDF")

            var views: [NSView] = [iconView, titleBtn]
            if tab.isClosable {
                let closeBtn = NSButton()
                closeBtn.tag = idx
                closeBtn.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: L("Close Tab"))
                closeBtn.isBordered = false
                closeBtn.controlSize = .mini
                closeBtn.target = self
                closeBtn.action = #selector(handleTabCloseClicked(_:))
                closeBtn.contentTintColor = .tertiaryLabelColor
                views.append(closeBtn)
            }

            let row = NSStackView(views: views)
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
            tabStack.addArrangedSubview(container)
        }
    }

    @objc private func handleTabClicked(_ sender: NSButton) {
        selectTab(at: sender.tag)
    }

    @objc private func handleTabCloseClicked(_ sender: NSButton) {
        closeTab(at: sender.tag)
    }

    // MARK: - PDF Navigation & Zoom Controls

    private func updateReturnLabels() {
        for button in [returnBtn, linkOverlay.back] {
            button.toolTip = L("Return to previous reading position")
            button.setAccessibilityLabel(button.toolTip)
        }
    }

    private func updateReturnButton() {
        returnBtn.isHidden = activeTab?.contentType == .imageFile
        returnBtn.isEnabled = pdfView.document != nil && activeTab?.linkHistory.isEmpty == false
        returnBtn.contentTintColor = returnBtn.isEnabled ? .systemBlue : .disabledControlTextColor
    }

    @objc private func returnToReadingPosition() {
        guard let position = activeTab?.linkHistory.popLast() else { return }
        linkOverlay.clear()
        pdfView.restore(position)
        updateReturnButton()
        updatePDFStatusLabels()
    }

    @objc public func goPrevPage() { pdfView.goToPreviousPage(nil) }
    @objc public func goNextPage() { pdfView.goToNextPage(nil) }

    @objc public func zoomIn() {
        if activeTab?.contentType == .imageFile {
            setImageZoom(imageZoomScale * 1.25)
            return
        }
        pdfView.autoScales = false
        pdfView.scaleFactor = min(pdfView.scaleFactor * 1.2, 6.0)
        updatePDFStatusLabels()
    }

    @objc public func zoomOut() {
        if activeTab?.contentType == .imageFile {
            setImageZoom(imageZoomScale / 1.25)
            return
        }
        pdfView.autoScales = false
        pdfView.scaleFactor = max(pdfView.scaleFactor / 1.2, 0.25)
        updatePDFStatusLabels()
    }

    @objc public func zoomFitWidth() {
        if activeTab?.contentType == .imageFile {
            fitImageToView()
            return
        }
        pdfView.autoScales = true
        updatePDFStatusLabels()
    }

    // MARK: - PDF Search (⌘F / ⌘G / ⇧⌘G)

    public var isViewingSearchablePDF: Bool {
        activeTab?.contentType != .imageFile && pdfView.document != nil
    }

    @objc public func toggleFindBar() {
        if findBar.isHidden { showFindBar() } else { hideFindBar() }
    }

    public func showFindBar() {
        guard isViewingSearchablePDF else { return }
        findBar.isHidden = false
        let initial = pdfView.currentSelection?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
        findBar.focusSearchField(initialText: (initial?.count ?? 0) < 80 ? initial : nil)
        if !findBar.query.isEmpty {
            performPDFSearch(jumpToFirst: false)
        }
    }

    public func hideFindBar() {
        findBar.isHidden = true
        pdfMatches.removeAll()
        currentMatchIndex = nil
        pdfView.highlightedSelections = nil
        pdfView.clearSelection()
        view.window?.makeFirstResponder(pdfView)
    }

    public func performPDFSearch(jumpToFirst: Bool) {
        pdfMatches.removeAll()
        currentMatchIndex = nil
        pdfView.highlightedSelections = nil

        let query = findBar.query
        guard !query.isEmpty, let doc = pdfView.document else {
            findBar.updateMatchCount(currentIndex: nil, total: 0)
            return
        }

        let opts: NSString.CompareOptions = findBar.isCaseSensitive ? [] : [.caseInsensitive]
        let results = doc.findString(query, withOptions: opts)
        pdfMatches = results

        for sel in results {
            sel.color = NSColor.systemYellow.withAlphaComponent(0.45)
        }
        pdfView.highlightedSelections = results

        guard !results.isEmpty else {
            findBar.updateMatchCount(currentIndex: nil, total: 0)
            return
        }

        let curPageIdx = pdfView.currentPage.map { doc.index(for: $0) } ?? 0
        if let firstOnPage = results.firstIndex(where: { sel in
            guard let p = sel.pages.first else { return false }
            return doc.index(for: p) >= curPageIdx
        }) {
            currentMatchIndex = firstOnPage
        } else {
            currentMatchIndex = 0
        }

        if jumpToFirst {
            focusCurrentMatch()
        } else {
            findBar.updateMatchCount(currentIndex: currentMatchIndex, total: results.count)
        }
    }

    private func focusCurrentMatch() {
        guard let idx = currentMatchIndex, pdfMatches.indices.contains(idx) else { return }
        for (i, sel) in pdfMatches.enumerated() {
            sel.color = (i == idx)
                ? NSColor.systemOrange.withAlphaComponent(0.65)
                : NSColor.systemYellow.withAlphaComponent(0.40)
        }
        pdfView.highlightedSelections = pdfMatches
        let match = pdfMatches[idx]
        pdfView.setCurrentSelection(match, animate: true)
        pdfView.go(to: match)
        findBar.updateMatchCount(currentIndex: idx, total: pdfMatches.count)
    }

    public func findNext() {
        if findBar.isHidden { showFindBar(); return }
        guard !pdfMatches.isEmpty else { performPDFSearch(jumpToFirst: true); return }
        currentMatchIndex = ((currentMatchIndex ?? -1) + 1) % pdfMatches.count
        focusCurrentMatch()
    }

    public func findPrevious() {
        if findBar.isHidden { showFindBar(); return }
        guard !pdfMatches.isEmpty else { performPDFSearch(jumpToFirst: true); return }
        currentMatchIndex = ((currentMatchIndex ?? 0) - 1 + pdfMatches.count) % pdfMatches.count
        focusCurrentMatch()
    }

    // MARK: - SyncTeX Forward Highlight

    public func highlightSyncTeXLocation(_ location: SyncTeXPDFLocation) {
        if activeTabIndex != 0 {
            selectTab(at: 0)
        }
        pdfView.jumpAndFlash(to: location)
    }

    /// Checks whether the currently visible PDF or figure tab was updated externally on disk and reloads it smoothly.
    public func checkExternalChanges() {
        guard let tab = activeTab, let url = tab.url else { return }
        guard let currentFP = FileFingerprint.capture(at: url) else { return }
        if currentFP != tab.lastDiskFingerprint {
            tab.lastDiskFingerprint = currentFP
            refreshActiveTabDisplay(preservePosition: true)
        }
    }
}
