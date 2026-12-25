import AppKit
import LumenTexCore

public protocol SidebarDelegate: AnyObject {
    func sidebar(_ sidebar: SidebarViewController, didSelectFile url: URL)
    func sidebar(_ sidebar: SidebarViewController, didSetMainTex url: URL)
    func sidebar(_ sidebar: SidebarViewController, didRequestNewFileIn directory: URL)
    func sidebar(_ sidebar: SidebarViewController, didSelectOutlineItem item: OutlineItem)
    func sidebarDidRequestOpenFolder(_ sidebar: SidebarViewController)
    func sidebarDidRequestRefresh(_ sidebar: SidebarViewController)
}

// MARK: - Bespoke Apple + Nature Full-Width Segmented Pill (Files | Outline)

private final class EditorialSegmentedPill: NSControl {
    var titles: [String]
    var selectedIndex: Int = 0 {
        didSet { needsDisplay = true }
    }
    var onSelectionChanged: ((Int) -> Void)?

    private var hoveredIndex: Int? = nil
    private var trackingArea: NSTrackingArea?

    init(titles: [String]) {
        self.titles = titles
        super.init(frame: NSRect(x: 0, y: 0, width: 200, height: 28))
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: 28).isActive = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea { removeTrackingArea(existing) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        let idx = segmentIndex(for: convert(event.locationInWindow, from: nil))
        if hoveredIndex != idx {
            hoveredIndex = idx
            needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        hoveredIndex = nil
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        if let idx = segmentIndex(for: convert(event.locationInWindow, from: nil)), idx != selectedIndex {
            selectedIndex = idx
            onSelectionChanged?(idx)
        }
    }

    private func segmentIndex(for pt: NSPoint) -> Int? {
        guard !titles.isEmpty, bounds.width > 0 else { return nil }
        let segW = bounds.width / CGFloat(titles.count)
        let idx = Int(floor(pt.x / segW))
        return (idx >= 0 && idx < titles.count) ? idx : nil
    }

    override func draw(_ dirtyRect: NSRect) {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let outer = bounds.insetBy(dx: 0.5, dy: 0.5)
        let trackPath = NSBezierPath(roundedRect: outer, xRadius: 8.5, yRadius: 8.5)

        let trackFill = isDark
            ? NSColor.black.withAlphaComponent(0.28)
            : NSColor.black.withAlphaComponent(0.055)
        trackFill.setFill()
        trackPath.fill()

        let trackStroke = isDark
            ? NSColor.white.withAlphaComponent(0.10)
            : NSColor.black.withAlphaComponent(0.08)
        trackStroke.setStroke()
        trackPath.lineWidth = 0.75
        trackPath.stroke()

        guard !titles.isEmpty else { return }
        let segW = (outer.width - 4) / CGFloat(titles.count)

        for (i, title) in titles.enumerated() {
            let segRect = NSRect(
                x: outer.minX + 2 + CGFloat(i) * segW,
                y: outer.minY + 2,
                width: segW,
                height: outer.height - 4
            )
            let isActive = (i == selectedIndex)

            if isActive {
                let pill = NSBezierPath(roundedRect: segRect, xRadius: 6.5, yRadius: 6.5)
                let fill = isDark
                    ? NSColor.white.withAlphaComponent(0.14)
                    : NSColor.white
                fill.setFill()
                pill.fill()

                let stroke = isDark
                    ? NSColor.white.withAlphaComponent(0.18)
                    : NSColor.black.withAlphaComponent(0.10)
                stroke.setStroke()
                pill.lineWidth = 0.75
                pill.stroke()
            } else if hoveredIndex == i {
                let pill = NSBezierPath(roundedRect: segRect, xRadius: 6.5, yRadius: 6.5)
                let hoverFill = isDark
                    ? NSColor.white.withAlphaComponent(0.05)
                    : NSColor.black.withAlphaComponent(0.03)
                hoverFill.setFill()
                pill.fill()
            }

            let font = TexTypography.uiFont(sizeDelta: -1.0, weight: isActive ? .semibold : .regular)
            let color: NSColor = isActive ? .labelColor : .secondaryLabelColor
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
            let ns = title as NSString
            let sz = ns.size(withAttributes: attrs)
            ns.draw(
                at: NSPoint(x: segRect.midX - sz.width / 2.0, y: segRect.midY - sz.height / 2.0 + 0.5),
                withAttributes: attrs
            )
        }
    }
}

// MARK: - Subtle Footer Pill Button (Aux Toggle, New File, Refresh)

private final class SidebarFooterPill: NSControl {
    var onPress: (() -> Void)?
    var isOn: Bool = false { didSet { needsDisplay = true } }
    private let titleText: String?
    private let symbolName: String?
    private var isHovered = false
    private var trackingArea: NSTrackingArea?

    init(title: String? = nil, symbol: String? = nil, tooltip: String) {
        self.titleText = title
        self.symbolName = symbol
        super.init(frame: NSRect(x: 0, y: 0, width: title != nil ? 58 : 26, height: 22))
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        toolTip = tooltip
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    override var intrinsicContentSize: NSSize {
        if let t = titleText {
            let font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
            let w = (t as NSString).size(withAttributes: [.font: font]).width
            return NSSize(width: ceil(w) + 24, height: 22)
        }
        return NSSize(width: 26, height: 22)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea { removeTrackingArea(existing) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { isHovered = false; needsDisplay = true }
    override func mouseDown(with event: NSEvent) { onPress?() }

    override func draw(_ dirtyRect: NSRect) {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let pill = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)

        if isOn {
            NSColor(srgbRed: 0.74, green: 0.13, blue: 0.17, alpha: 0.92).setFill()
            pill.fill()
            NSColor.white.withAlphaComponent(0.22).setStroke()
            pill.lineWidth = 0.75
            pill.stroke()
        } else if isHovered {
            (isDark ? NSColor.white.withAlphaComponent(0.09) : NSColor.black.withAlphaComponent(0.06)).setFill()
            pill.fill()
        } else if titleText != nil {
            (isDark ? NSColor.white.withAlphaComponent(0.04) : NSColor.black.withAlphaComponent(0.03)).setFill()
            pill.fill()
            (isDark ? NSColor.white.withAlphaComponent(0.10) : NSColor.black.withAlphaComponent(0.08)).setStroke()
            pill.lineWidth = 0.65
            pill.stroke()
        }

        if let title = titleText {
            // Tiny status dot + title
            let dotRect = NSRect(x: 7, y: (bounds.height - 5) / 2.0, width: 5, height: 5)
            let dotColor = isOn ? NSColor.white : NSColor.tertiaryLabelColor
            dotColor.setFill()
            NSBezierPath(ovalIn: dotRect).fill()

            let font = NSFont.systemFont(ofSize: 10.5, weight: isOn ? .semibold : .medium)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: isOn ? NSColor.white : NSColor.secondaryLabelColor
            ]
            let ns = title as NSString
            let sz = ns.size(withAttributes: attrs)
            ns.draw(at: NSPoint(x: 16, y: (bounds.height - sz.height) / 2.0 + 0.5), withAttributes: attrs)
        } else if let sym = symbolName,
                  let base = NSImage(systemSymbolName: sym, accessibilityDescription: toolTip) {
            let color = isHovered ? NSColor.labelColor : NSColor.secondaryLabelColor
            let cfg = NSImage.SymbolConfiguration(pointSize: 11.5, weight: .medium)
                .applying(.init(paletteColors: [color]))
            let img = base.withSymbolConfiguration(cfg) ?? base
            let sz = img.size
            img.draw(in: NSRect(x: (bounds.width - sz.width) / 2.0, y: (bounds.height - sz.height) / 2.0, width: sz.width, height: sz.height))
        }
    }
}

// MARK: - Refined Inset Rounded Selection Row View

private final class TaggedBoxView: NSView {
    private let customTag: Int
    override var tag: Int { customTag }
    init(tagValue: Int) {
        self.customTag = tagValue
        super.init(frame: .zero)
    }
    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }
}

private final class EditorialSidebarRowView: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        guard selectionHighlightStyle != .none else { return }
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let inset = bounds.insetBy(dx: 8, dy: 1.5)
        let path = NSBezierPath(roundedRect: inset, xRadius: 7, yRadius: 7)
        let fill = isDark
            ? NSColor.white.withAlphaComponent(0.11)
            : NSColor.black.withAlphaComponent(0.075)
        fill.setFill()
        path.fill()
    }
}

// MARK: - SidebarViewController

public final class SidebarViewController: NSViewController, NSOutlineViewDataSource, NSOutlineViewDelegate, NSTableViewDataSource, NSTableViewDelegate {
    public weak var delegate: SidebarDelegate?

    private var projectRootURL: URL?
    private var mainTexURL: URL?
    private var rootNodes: [ProjectFileNode] = []
    private var outlineItems: [OutlineItem] = []
    private var expandedFolderPaths = Set<String>()
    private var isRestoringExpansion = false

    private let headerView = NSView()
    private let eyebrowLabel = NSTextField(labelWithString: "MANUSCRIPT")
    private let projectTitleLabel = NSTextField(labelWithString: "No Manuscript")
    private let mastheadRule = NSView()
    private let modePill = EditorialSegmentedPill(titles: ["Files", "Outline"])

    private let fileScroll = NSScrollView()
    private let outlineView = NSOutlineView()

    private let tocScroll = NSScrollView()
    private let tocTable = NSTableView()

    private let footerView = NSView()
    private let auxPill = SidebarFooterPill(title: "Aux", tooltip: "Show / Hide .aux, .log, and build files")
    private let newFilePill = SidebarFooterPill(symbol: "doc.badge.plus", tooltip: "New File in Project")
    private let refreshPill = SidebarFooterPill(symbol: "arrow.clockwise", tooltip: "Refresh Project Tree")

    public override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 700))
        view.wantsLayer = true
        setupUI()
        applySurfaceAndTypography()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(applySurfaceAndTypography),
            name: AppSettings.didChangeNotification,
            object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func sidebarSurfaceColor() -> NSColor {
        let isDark = view.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        return isDark
            ? NSColor(srgbRed: 0.115, green: 0.122, blue: 0.140, alpha: 1.0)
            : NSColor(srgbRed: 0.962, green: 0.955, blue: 0.938, alpha: 1.0)
    }

    @objc private func applySurfaceAndTypography() {
        let bg = sidebarSurfaceColor()
        view.layer?.backgroundColor = bg.cgColor
        headerView.layer?.backgroundColor = bg.cgColor
        footerView.layer?.backgroundColor = bg.cgColor
        outlineView.backgroundColor = bg
        tocTable.backgroundColor = bg

        projectTitleLabel.font = TexTypography.editorialHeading(sizeDelta: 4.5, weight: .bold)
        let rowH = max(27, ceil(AppSettings.shared.uiFontSize * 2.05))
        outlineView.rowHeight = rowH
        tocTable.rowHeight = rowH
        modePill.needsDisplay = true
        outlineView.reloadData()
        tocTable.reloadData()
    }

    private func setupUI() {
        // 1. Editorial Masthead Header
        headerView.wantsLayer = true
        headerView.translatesAutoresizingMaskIntoConstraints = false

        eyebrowLabel.font = NSFont.systemFont(ofSize: 9.0, weight: .semibold)
        eyebrowLabel.textColor = .tertiaryLabelColor
        eyebrowLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        projectTitleLabel.font = TexTypography.editorialHeading(sizeDelta: 4.5, weight: .bold)
        projectTitleLabel.textColor = .labelColor
        projectTitleLabel.lineBreakMode = .byTruncatingMiddle
        projectTitleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        projectTitleLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let titleBlock = NSStackView(views: [eyebrowLabel, projectTitleLabel])
        titleBlock.orientation = .vertical
        titleBlock.alignment = .leading
        titleBlock.spacing = 1

        // Signature Nature crimson editorial hairline rule
        mastheadRule.wantsLayer = true
        mastheadRule.layer?.backgroundColor = NSColor(srgbRed: 0.74, green: 0.13, blue: 0.17, alpha: 0.90).cgColor
        mastheadRule.translatesAutoresizingMaskIntoConstraints = false
        mastheadRule.heightAnchor.constraint(equalToConstant: 1.75).isActive = true

        modePill.onSelectionChanged = { [weak self] idx in
            self?.switchMode(showFiles: idx == 0)
        }

        let headerStack = NSStackView(views: [titleBlock, mastheadRule, modePill])
        headerStack.orientation = .vertical
        headerStack.alignment = .leading
        headerStack.spacing = 10
        headerStack.translatesAutoresizingMaskIntoConstraints = false
        headerView.addSubview(headerStack)

        let headerSep = NSBox()
        headerSep.boxType = .separator
        headerSep.translatesAutoresizingMaskIntoConstraints = false
        headerView.addSubview(headerSep)

        NSLayoutConstraint.activate([
            headerStack.topAnchor.constraint(equalTo: headerView.topAnchor, constant: 12),
            headerStack.bottomAnchor.constraint(equalTo: headerView.bottomAnchor, constant: -10),
            headerStack.leadingAnchor.constraint(equalTo: headerView.leadingAnchor, constant: 14),
            headerStack.trailingAnchor.constraint(equalTo: headerView.trailingAnchor, constant: -14),

            titleBlock.widthAnchor.constraint(equalTo: headerStack.widthAnchor),
            mastheadRule.widthAnchor.constraint(equalTo: headerStack.widthAnchor),
            modePill.widthAnchor.constraint(equalTo: headerStack.widthAnchor),

            headerSep.leadingAnchor.constraint(equalTo: headerView.leadingAnchor),
            headerSep.trailingAnchor.constraint(equalTo: headerView.trailingAnchor),
            headerSep.bottomAnchor.constraint(equalTo: headerView.bottomAnchor)
        ])

        // 2. Project File Tree
        let fileCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("file"))
        fileCol.title = "Project Files"
        outlineView.addTableColumn(fileCol)
        outlineView.outlineTableColumn = fileCol
        outlineView.headerView = nil
        outlineView.rowHeight = 28
        outlineView.indentationPerLevel = 14
        outlineView.intercellSpacing = NSSize(width: 0, height: 1)
        outlineView.style = .plain
        outlineView.dataSource = self
        outlineView.delegate = self
        outlineView.target = self
        outlineView.action = #selector(handleOutlineClick)
        outlineView.doubleAction = #selector(handleOutlineClick)

        let ctxMenu = NSMenu()
        ctxMenu.addItem(withTitle: "Set as Main .tex File", action: #selector(ctxSetAsMain), keyEquivalent: "")
        ctxMenu.addItem(withTitle: "New File Here…", action: #selector(ctxNewFileHere), keyEquivalent: "")
        ctxMenu.addItem(NSMenuItem.separator())
        ctxMenu.addItem(withTitle: "Reveal in Finder", action: #selector(ctxRevealInFinder), keyEquivalent: "")
        outlineView.menu = ctxMenu

        fileScroll.documentView = outlineView
        fileScroll.hasVerticalScroller = true
        fileScroll.autohidesScrollers = true
        fileScroll.borderType = .noBorder
        fileScroll.drawsBackground = false
        fileScroll.contentInsets = NSEdgeInsets(top: 6, left: 0, bottom: 6, right: 0)
        fileScroll.automaticallyAdjustsContentInsets = false
        fileScroll.translatesAutoresizingMaskIntoConstraints = false

        // 3. Document Outline Table
        let tocCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("section"))
        tocCol.title = "Outline"
        tocTable.addTableColumn(tocCol)
        tocTable.headerView = nil
        tocTable.rowHeight = 28
        tocTable.intercellSpacing = NSSize(width: 0, height: 1)
        tocTable.style = .plain
        tocTable.dataSource = self
        tocTable.delegate = self
        tocTable.target = self
        tocTable.action = #selector(handleTOCClick)

        tocScroll.documentView = tocTable
        tocScroll.hasVerticalScroller = true
        tocScroll.autohidesScrollers = true
        tocScroll.borderType = .noBorder
        tocScroll.drawsBackground = false
        tocScroll.contentInsets = NSEdgeInsets(top: 6, left: 0, bottom: 6, right: 0)
        tocScroll.automaticallyAdjustsContentInsets = false
        tocScroll.translatesAutoresizingMaskIntoConstraints = false
        tocScroll.isHidden = true

        // 4. Clean Quiet Sidebar Footer Bar (Aux toggle + New File + Refresh)
        footerView.wantsLayer = true
        footerView.translatesAutoresizingMaskIntoConstraints = false

        let footerSep = NSBox()
        footerSep.boxType = .separator
        footerSep.translatesAutoresizingMaskIntoConstraints = false
        footerView.addSubview(footerSep)

        auxPill.isOn = AppSettings.shared.showAuxFiles
        auxPill.onPress = { [weak self] in self?.handleAuxToggle() }
        newFilePill.onPress = { [weak self] in self?.handleNewFile() }
        refreshPill.onPress = { [weak self] in self?.handleRefresh() }

        let footerRow = NSStackView(views: [auxPill, NSView(), newFilePill, refreshPill])
        footerRow.orientation = .horizontal
        footerRow.alignment = .centerY
        footerRow.spacing = 4
        footerRow.translatesAutoresizingMaskIntoConstraints = false
        footerView.addSubview(footerRow)

        NSLayoutConstraint.activate([
            footerView.heightAnchor.constraint(equalToConstant: 32),
            footerSep.topAnchor.constraint(equalTo: footerView.topAnchor),
            footerSep.leadingAnchor.constraint(equalTo: footerView.leadingAnchor),
            footerSep.trailingAnchor.constraint(equalTo: footerView.trailingAnchor),

            footerRow.leadingAnchor.constraint(equalTo: footerView.leadingAnchor, constant: 10),
            footerRow.trailingAnchor.constraint(equalTo: footerView.trailingAnchor, constant: -10),
            footerRow.centerYAnchor.constraint(equalTo: footerView.centerYAnchor)
        ])

        view.addSubview(headerView)
        view.addSubview(fileScroll)
        view.addSubview(tocScroll)
        view.addSubview(footerView)

        NSLayoutConstraint.activate([
            headerView.topAnchor.constraint(equalTo: view.topAnchor),
            headerView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            headerView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            fileScroll.topAnchor.constraint(equalTo: headerView.bottomAnchor),
            fileScroll.bottomAnchor.constraint(equalTo: footerView.topAnchor),
            fileScroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            fileScroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            tocScroll.topAnchor.constraint(equalTo: headerView.bottomAnchor),
            tocScroll.bottomAnchor.constraint(equalTo: footerView.topAnchor),
            tocScroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tocScroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            footerView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            footerView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            footerView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    public func updateProject(rootURL: URL?, nodes: [ProjectFileNode], mainTexURL: URL?) {
        let newRoot = rootURL?.standardizedFileURL
        if newRoot != self.projectRootURL {
            expandedFolderPaths.removeAll()
        }
        self.projectRootURL = newRoot
        self.rootNodes = nodes
        self.mainTexURL = mainTexURL?.standardizedFileURL
        projectTitleLabel.stringValue = newRoot?.lastPathComponent ?? "No Manuscript"
        projectTitleLabel.toolTip = newRoot?.path

        isRestoringExpansion = true
        outlineView.reloadData()
        restoreExpandedState(in: rootNodes)
        isRestoringExpansion = false
    }

    private func restoreExpandedState(in nodes: [ProjectFileNode]) {
        for node in nodes where node.isDirectory {
            let path = node.url.standardizedFileURL.path
            if expandedFolderPaths.contains(path) {
                outlineView.expandItem(node)
                restoreExpandedState(in: node.children)
            }
        }
    }

    public func outlineViewItemDidExpand(_ notification: Notification) {
        guard !isRestoringExpansion,
              let node = notification.userInfo?["NSObject"] as? ProjectFileNode,
              node.isDirectory else { return }
        expandedFolderPaths.insert(node.url.standardizedFileURL.path)
    }

    public func outlineViewItemDidCollapse(_ notification: Notification) {
        guard !isRestoringExpansion,
              let node = notification.userInfo?["NSObject"] as? ProjectFileNode,
              node.isDirectory else { return }
        expandedFolderPaths.remove(node.url.standardizedFileURL.path)
    }

    public func updateMainTex(_ url: URL?) {
        self.mainTexURL = url?.standardizedFileURL
        outlineView.reloadData()
    }

    public func updateOutline(_ items: [OutlineItem]) {
        self.outlineItems = items
        tocTable.reloadData()
    }

    private func switchMode(showFiles: Bool) {
        fileScroll.isHidden = !showFiles
        tocScroll.isHidden = showFiles
        eyebrowLabel.stringValue = showFiles ? "MANUSCRIPT" : "DOCUMENT OUTLINE"
    }

    private func handleAuxToggle() {
        let next = !AppSettings.shared.showAuxFiles
        AppSettings.shared.showAuxFiles = next
        auxPill.isOn = next
        delegate?.sidebarDidRequestRefresh(self)
    }

    private func handleRefresh() {
        delegate?.sidebarDidRequestRefresh(self)
    }

    private func handleNewFile() {
        guard let root = projectRootURL else {
            delegate?.sidebarDidRequestOpenFolder(self)
            return
        }
        delegate?.sidebar(self, didRequestNewFileIn: root)
    }

    @objc private func handleOutlineClick() {
        let row = outlineView.clickedRow >= 0 ? outlineView.clickedRow : outlineView.selectedRow
        guard row >= 0, let node = outlineView.item(atRow: row) as? ProjectFileNode else { return }
        if node.isDirectory {
            if outlineView.isItemExpanded(node) {
                outlineView.collapseItem(node)
            } else {
                outlineView.expandItem(node)
            }
        } else {
            delegate?.sidebar(self, didSelectFile: node.url)
        }
    }

    @objc private func handleTOCClick() {
        let row = tocTable.clickedRow >= 0 ? tocTable.clickedRow : tocTable.selectedRow
        guard outlineItems.indices.contains(row) else { return }
        delegate?.sidebar(self, didSelectOutlineItem: outlineItems[row])
    }

    // MARK: - Context Menu

    private func contextNode() -> ProjectFileNode? {
        let row = outlineView.clickedRow >= 0 ? outlineView.clickedRow : outlineView.selectedRow
        guard row >= 0 else { return nil }
        return outlineView.item(atRow: row) as? ProjectFileNode
    }

    @objc private func ctxSetAsMain() {
        guard let node = contextNode(), !node.isDirectory, node.url.pathExtension.lowercased() == "tex" else { return }
        delegate?.sidebar(self, didSetMainTex: node.url)
    }

    @objc private func ctxNewFileHere() {
        guard let root = projectRootURL else { return }
        let targetDir: URL
        if let node = contextNode() {
            targetDir = node.isDirectory ? node.url : node.url.deletingLastPathComponent()
        } else {
            targetDir = root
        }
        delegate?.sidebar(self, didRequestNewFileIn: targetDir)
    }

    @objc private func ctxRevealInFinder() {
        guard let node = contextNode() else { return }
        NSWorkspace.shared.activateFileViewerSelecting([node.url])
    }

    // MARK: - NSOutlineViewDataSource & Delegate

    public func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
        EditorialSidebarRowView()
    }

    public func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        if let node = item as? ProjectFileNode {
            return node.children.count
        }
        return rootNodes.count
    }

    public func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        if let node = item as? ProjectFileNode {
            return node.children[index]
        }
        return rootNodes[index]
    }

    public func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        (item as? ProjectFileNode)?.isDirectory ?? false
    }

    public func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let node = item as? ProjectFileNode else { return nil }

        let cellID = NSUserInterfaceItemIdentifier("EditorialFileCell")
        let cell: NSTableCellView
        let badgeContainer: NSView
        let badgeLabel: NSTextField

        if let reused = outlineView.makeView(withIdentifier: cellID, owner: self) as? NSTableCellView,
           let existingContainer = reused.viewWithTag(900),
           let existingBadge = existingContainer.viewWithTag(901) as? NSTextField {
            cell = reused
            badgeContainer = existingContainer
            badgeLabel = existingBadge
        } else {
            cell = NSTableCellView()
            cell.identifier = cellID

            let iv = NSImageView()
            iv.translatesAutoresizingMaskIntoConstraints = false

            let tf = NSTextField(labelWithString: "")
            tf.translatesAutoresizingMaskIntoConstraints = false
            tf.lineBreakMode = .byTruncatingMiddle
            tf.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

            let pillHost = TaggedBoxView(tagValue: 900)
            pillHost.wantsLayer = true
            pillHost.layer?.cornerRadius = 4.5
            pillHost.translatesAutoresizingMaskIntoConstraints = false
            badgeContainer = pillHost

            badgeLabel = NSTextField(labelWithString: "MAIN")
            badgeLabel.tag = 901
            badgeLabel.font = NSFont.systemFont(ofSize: 8.5, weight: .bold)
            badgeLabel.alignment = .center
            badgeLabel.translatesAutoresizingMaskIntoConstraints = false
            badgeContainer.addSubview(badgeLabel)

            cell.addSubview(iv)
            cell.addSubview(tf)
            cell.addSubview(badgeContainer)
            cell.imageView = iv
            cell.textField = tf

            NSLayoutConstraint.activate([
                iv.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 6),
                iv.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                iv.widthAnchor.constraint(equalToConstant: 15),
                iv.heightAnchor.constraint(equalToConstant: 15),

                tf.leadingAnchor.constraint(equalTo: iv.trailingAnchor, constant: 8),
                tf.trailingAnchor.constraint(lessThanOrEqualTo: badgeContainer.leadingAnchor, constant: -6),
                tf.centerYAnchor.constraint(equalTo: cell.centerYAnchor),

                badgeContainer.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -10),
                badgeContainer.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                badgeContainer.widthAnchor.constraint(equalToConstant: 36),
                badgeContainer.heightAnchor.constraint(equalToConstant: 16),

                badgeLabel.centerXAnchor.constraint(equalTo: badgeContainer.centerXAnchor),
                badgeLabel.centerYAnchor.constraint(equalTo: badgeContainer.centerYAnchor)
            ])
        }

        let isMain = (!node.isDirectory && node.url.standardizedFileURL == mainTexURL)
        let isShadowCacheFolder = (node.isDirectory && node.name == "src" && node.url.path.contains("/LumenTex/builds/"))
        let isDark = view.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua

        cell.textField?.stringValue = isShadowCacheFolder ? "Build Cache (aux/log)" : node.name
        cell.textField?.font = TexTypography.uiFont(sizeDelta: -0.5, weight: isMain ? .semibold : .regular)
        cell.textField?.textColor = (FileKind.isBuildArtifact(node.url) || isShadowCacheFolder)
            ? .secondaryLabelColor
            : (isMain ? .labelColor : NSColor.labelColor.withAlphaComponent(0.88))
        cell.toolTip = node.url.path

        badgeContainer.isHidden = !isMain
        if isMain {
            let crimson = NSColor(srgbRed: 0.78, green: 0.18, blue: 0.22, alpha: 1.0)
            badgeLabel.textColor = isDark ? NSColor(srgbRed: 0.96, green: 0.50, blue: 0.54, alpha: 1.0) : crimson
            badgeContainer.layer?.backgroundColor = crimson.withAlphaComponent(isDark ? 0.22 : 0.12).cgColor
        }

        let (symbol, tint) = editorialIconInfo(for: node, isMain: isMain, isDark: isDark)
        let cfg = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .medium)
            .applying(.init(paletteColors: [tint]))
        cell.imageView?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(cfg)

        return cell
    }

    /// Harmonized Nature + Apple scholarly color palette (refined muted jewel tones, zero jarring neon).
    private func editorialIconInfo(for node: ProjectFileNode, isMain: Bool, isDark: Bool) -> (String, NSColor) {
        if node.isDirectory {
            return ("folder.fill", isDark
                ? NSColor(srgbRed: 0.56, green: 0.67, blue: 0.80, alpha: 0.92)
                : NSColor(srgbRed: 0.36, green: 0.49, blue: 0.64, alpha: 0.92))
        }
        if isMain {
            return ("doc.text.fill", isDark
                ? NSColor(srgbRed: 0.90, green: 0.36, blue: 0.40, alpha: 1.0)
                : NSColor(srgbRed: 0.72, green: 0.13, blue: 0.17, alpha: 1.0))
        }
        switch node.kind {
        case .latex:
            return ("doc.text", isDark
                ? NSColor(srgbRed: 0.52, green: 0.68, blue: 0.86, alpha: 0.90)
                : NSColor(srgbRed: 0.22, green: 0.42, blue: 0.64, alpha: 0.90))
        case .bibtex:
            return ("books.vertical", isDark
                ? NSColor(srgbRed: 0.72, green: 0.60, blue: 0.84, alpha: 0.90)
                : NSColor(srgbRed: 0.48, green: 0.34, blue: 0.64, alpha: 0.90))
        case .pdf:
            return ("doc.richtext", isDark
                ? NSColor(srgbRed: 0.86, green: 0.52, blue: 0.46, alpha: 0.90)
                : NSColor(srgbRed: 0.72, green: 0.30, blue: 0.26, alpha: 0.90))
        case .image:
            return ("photo", isDark
                ? NSColor(srgbRed: 0.44, green: 0.74, blue: 0.66, alpha: 0.90)
                : NSColor(srgbRed: 0.18, green: 0.52, blue: 0.44, alpha: 0.90))
        case .texAuxOrLog:
            return ("gearshape", .tertiaryLabelColor)
        case .python, .shell:
            return ("terminal", isDark
                ? NSColor(srgbRed: 0.48, green: 0.72, blue: 0.76, alpha: 0.88)
                : NSColor(srgbRed: 0.20, green: 0.48, blue: 0.54, alpha: 0.88))
        case .markdown:
            return ("text.alignleft", isDark
                ? NSColor(srgbRed: 0.84, green: 0.68, blue: 0.46, alpha: 0.90)
                : NSColor(srgbRed: 0.64, green: 0.44, blue: 0.18, alpha: 0.90))
        default:
            return ("doc", .secondaryLabelColor)
        }
    }

    // MARK: - NSTableViewDataSource & Delegate (Document Outline)

    public func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        EditorialSidebarRowView()
    }

    public func numberOfRows(in tableView: NSTableView) -> Int {
        outlineItems.count
    }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard outlineItems.indices.contains(row) else { return nil }
        let item = outlineItems[row]

        let container = NSView()
        let isTop = item.level <= 1

        let dot = NSView()
        dot.wantsLayer = true
        dot.layer?.cornerRadius = isTop ? 2.5 : 2.0
        dot.layer?.backgroundColor = isTop
            ? NSColor(srgbRed: 0.76, green: 0.16, blue: 0.20, alpha: 0.90).cgColor
            : NSColor.tertiaryLabelColor.cgColor
        dot.translatesAutoresizingMaskIntoConstraints = false

        let label = NSTextField(labelWithString: item.title)
        label.font = TexTypography.uiFont(sizeDelta: isTop ? -0.5 : -1.0, weight: isTop ? .semibold : .regular)
        label.lineBreakMode = .byTruncatingTail
        label.textColor = isTop ? .labelColor : .secondaryLabelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let lineBadge = NSTextField(labelWithString: "L\(item.lineNumber)")
        lineBadge.font = NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .regular)
        lineBadge.textColor = .tertiaryLabelColor
        lineBadge.translatesAutoresizingMaskIntoConstraints = false
        lineBadge.setContentHuggingPriority(.required, for: .horizontal)

        container.addSubview(dot)
        container.addSubview(label)
        container.addSubview(lineBadge)
        container.toolTip = "\\\(item.command) (Line \(item.lineNumber))"

        let leftIndent = CGFloat(12 + max(0, item.level - 1) * 12)
        let dotSize: CGFloat = isTop ? 5 : 4

        NSLayoutConstraint.activate([
            dot.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: leftIndent),
            dot.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            dot.widthAnchor.constraint(equalToConstant: dotSize),
            dot.heightAnchor.constraint(equalToConstant: dotSize),

            label.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 8),
            label.trailingAnchor.constraint(lessThanOrEqualTo: lineBadge.leadingAnchor, constant: -6),
            label.centerYAnchor.constraint(equalTo: container.centerYAnchor),

            lineBadge.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -10),
            lineBadge.centerYAnchor.constraint(equalTo: container.centerYAnchor)
        ])

        return container
    }
}
