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

            if bounds.width < 128 {
                let icon = NSImage(systemSymbolName: i == 0 ? "folder" : "list.bullet.indent", accessibilityDescription: title)
                let cfg = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
                    .applying(.init(paletteColors: [isActive ? NSColor.labelColor : .secondaryLabelColor]))
                if let image = icon?.withSymbolConfiguration(cfg) {
                    image.draw(at: NSPoint(x: segRect.midX - image.size.width/2, y: segRect.midY - image.size.height/2),
                               from: .zero, operation: .sourceOver, fraction: 1)
                }
                continue
            }
            var font = TexTypography.uiFont(sizeDelta: -1.0, weight: isActive ? .semibold : .regular)
            let available = max(1, segRect.width - 8)
            let measured = (title as NSString).size(withAttributes: [.font: font]).width
            if measured > available { font = NSFontManager.shared.convert(font, toSize: floor(font.pointSize * available / measured)) }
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
    var compact = false {
        didSet { invalidateIntrinsicContentSize(); needsDisplay = true }
    }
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
        if let t = titleText, !compact {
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

        if let title = titleText, !compact {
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
        } else if let sym = compact ? "gearshape" : symbolName,
                  let base = NSImage(systemSymbolName: sym, accessibilityDescription: toolTip) {
            let color = isOn ? NSColor.white : (isHovered ? NSColor.labelColor : NSColor.secondaryLabelColor)
            let cfg = NSImage.SymbolConfiguration(pointSize: 11.5, weight: .medium)
                .applying(.init(paletteColors: [color]))
            let img = base.withSymbolConfiguration(cfg) ?? base
            let sz = img.size
            img.draw(in: NSRect(x: (bounds.width - sz.width) / 2.0, y: (bounds.height - sz.height) / 2.0, width: sz.width, height: sz.height))
        }
    }
}

// MARK: - Refined Inset Rounded Selection Row View

private final class SidebarSurface: NSView {
    var onAppearanceChange: (() -> Void)?
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        onAppearanceChange?()
    }
}

private final class ProjectOutlineView: NSOutlineView {
    var contextMenu: ((ProjectFileNode?) -> NSMenu)?
    override func menu(for event: NSEvent) -> NSMenu? {
        let index = row(at: convert(event.locationInWindow, from: nil))
        return contextMenu?(index >= 0 ? item(atRow: index) as? ProjectFileNode : nil)
    }
}

private final class FileRowCell: NSTableCellView {
    private let badge = NSTextField(labelWithString: "")
    private let pill = NSView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        clipsToBounds = true
        let icon = NSImageView()
        let name = NSTextField(labelWithString: "")
        name.lineBreakMode = .byTruncatingMiddle
        name.maximumNumberOfLines = 1
        badge.font = NSFont.systemFont(ofSize: 8.5, weight: .bold)
        badge.alignment = .center
        pill.wantsLayer = true
        pill.layer?.cornerRadius = 4.5
        addSubview(icon)
        addSubview(name)
        addSubview(pill)
        pill.addSubview(badge)
        textField = name
        imageView = icon
    }
    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func mark(_ role: ProjectMarker?, tint: NSColor) {
        badge.stringValue = role?.rawValue ?? ""
        badge.textColor = tint
        pill.layer?.backgroundColor = tint.withAlphaComponent(0.15).cgColor
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let width = bounds.width
        let stacked = bounds.height >= 40 && !badge.stringValue.isEmpty
        let showBadge = !badge.stringValue.isEmpty && (stacked || width >= 124)
        pill.isHidden = !showBadge
        pill.frame = NSRect(x: stacked ? 21 : width - 50, y: stacked ? (isFlipped ? bounds.height - 19 : 3) : floor(bounds.midY - 8), width: 36, height: 16)
        let badgeHeight = ceil(badge.intrinsicContentSize.height)
        badge.frame = NSRect(x: 0, y: floor((16 - badgeHeight) / 2), width: 36, height: badgeHeight)
        let center = bounds.midY + (stacked ? (isFlipped ? -8 : 8) : 0)
        let narrow = width < 130
        let start: CGFloat = narrow ? 20 : 28
        imageView?.frame = NSRect(x: narrow ? 1 : 5, y: floor(center - 8), width: 16, height: 16)
        if let name = textField {
            let h = ceil(name.intrinsicContentSize.height)
            name.frame = NSRect(x: start, y: floor(center - h / 2), width: max(0, width - start - (showBadge && !stacked ? 55 : 4)), height: h)
        }
    }
}

private final class RailButton: NSButton {
    var onPress: ((NSButton) -> Void)?
    var onMenu: (() -> NSMenu?)?
    init(_ symbol: String, _ label: String, showBadge: Bool = false) {
        super.init(frame: .zero)
        title = showBadge ? label : ""
        isBordered = false
        imagePosition = .imageOnly
        bezelStyle = .accessoryBarAction
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        symbolConfiguration = .init(pointSize: 15, weight: .medium)
        contentTintColor = .secondaryLabelColor
        toolTip = label
        setAccessibilityLabel(label)
        target = self
        action = #selector(press)
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: showBadge ? 44 : 34).isActive = true
        heightAnchor.constraint(equalToConstant: showBadge ? 46 : 30).isActive = true
    }

    // Keep the icon and its badge inside one button, including right-click and keyboard actions.
    override func draw(_ dirtyRect: NSRect) {
        guard !title.isEmpty else { super.draw(dirtyRect); return }
        let color = contentTintColor ?? .secondaryLabelColor
        let badge = NSRect(x: bounds.midX - 18, y: bounds.midY + (isFlipped ? 2.5 : -18.5), width: 36, height: 16)
        color.withAlphaComponent(isHighlighted ? 0.30 : 0.15).setFill()
        NSBezierPath(roundedRect: badge, xRadius: 4.5, yRadius: 4.5).fill()
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 9, weight: .bold), .foregroundColor: color
        ]
        let label = title as NSString
        let size = label.size(withAttributes: attrs)
        label.draw(at: NSPoint(x: badge.midX - size.width / 2, y: badge.midY - size.height / 2), withAttributes: attrs)

        let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
            .applying(.init(paletteColors: [color]))
        if let icon = image?.withSymbolConfiguration(config) {
            let centerY = bounds.midY + (isFlipped ? -10.5 : 10.5)
            let target = NSRect(x: bounds.midX - icon.size.width / 2, y: centerY - icon.size.height / 2,
                                width: icon.size.width, height: icon.size.height)
            icon.draw(in: target, from: .zero, operation: .sourceOver, fraction: isHighlighted ? 0.65 : 1,
                      respectFlipped: true, hints: nil)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }
    @objc private func press() { onPress?(self) }
    override func menu(for event: NSEvent) -> NSMenu? { onMenu?() }
}

private final class SidebarAction: NSMenuItem {
    private let callback: () -> Void
    init(_ label: String, _ callback: @escaping () -> Void) {
        self.callback = callback
        super.init(title: label, action: #selector(run), keyEquivalent: "")
        target = self
    }
    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }
    @objc private func run() { callback() }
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
    private let eyebrowLabel = NSTextField(labelWithString: L("MANUSCRIPT"))
    private let projectTitleLabel = NSTextField(labelWithString: L("No Manuscript"))
    private let mastheadRule = NSView()
    private let modePill = EditorialSegmentedPill(titles: [L("Files"), L("Outline")])

    private let fileScroll = NSScrollView()
    private let outlineView = ProjectOutlineView()
    static let railWidth: CGFloat = 52
    private static let compactThreshold: CGFloat = 96
    private var slim = false
    private var dividers: [NSBox] = []
    private let fileHeading = NSButton(title: L("FILES"), target: nil, action: nil)
    private let outlineHeading = NSButton(title: L("OUTLINE"), target: nil, action: nil)
    private lazy var fileHeight = fileScroll.heightAnchor.constraint(equalToConstant: 0)
    private lazy var collapsedOutline = tocScroll.heightAnchor.constraint(equalToConstant: 0)
    private var layoutMode: SidebarLayout?
    private var combinedConstraints = [NSLayoutConstraint]()
    private var singleConstraints = [NSLayoutConstraint]()
    private var activeFile: URL?
    var openPage: ((ManuscriptPage) -> Void)?
    private let desk = NSStackView()

    func markActiveFile(_ url: URL?) {
        guard url != activeFile else { return }
        activeFile = url
        let index = url.flatMap { projectNodes[$0.standardizedFileURL.path] }.map { outlineView.row(forItem: $0) } ?? -1
        if index >= 0 { outlineView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false) }
        else { outlineView.deselectAll(nil) }
    }

    func refreshLanguage() {
        modePill.titles = [L("Files"), L("Outline")]
        modePill.needsDisplay = true
        if projectRootURL == nil { projectTitleLabel.stringValue = L("No Manuscript") }
        fileHeading.title = "  " + L("FILES") + "    /    " + String(rootNodes.count)
        outlineHeading.title = "  " + L("OUTLINE") + "    /    " + String(outlineItems.count)
        eyebrowLabel.stringValue = layoutMode?.usesHeaders == true || layoutMode?.filesVisible == true ? L("MANUSCRIPT") : L("DOCUMENT OUTLINE")
        for case let button as NSButton in desk.arrangedSubviews {
            button.title = "  " + L(ManuscriptPage.allCases[button.tag].rawValue)
        }
        newFilePill.toolTip = L("New File in Project")
        refreshPill.toolTip = L("Refresh Project Tree")
        auxPill.toolTip = L("Show / Hide .aux, .log, and build files")
    }

    private func addDesk() {
        desk.orientation = .vertical
        desk.alignment = .leading
        desk.spacing = 7
        for (mode,icon) in [(ManuscriptPage.review,"text.badge.checkmark"),(.history,"clock.arrow.circlepath"),(.references,"books.vertical"),(.inspector,"checklist")] {
            let button = NSButton(title:"  " + L(mode.rawValue), target:self, action:#selector(openTool(_:)))
            button.tag = ManuscriptPage.allCases.firstIndex(of:mode)!
            button.isBordered = false
            button.font = .systemFont(ofSize:12,weight:.medium)
            button.image = NSImage(systemSymbolName:icon,accessibilityDescription:L(mode.rawValue))
            button.symbolConfiguration = .init(pointSize:13,weight:.regular)
            button.imagePosition = .imageLeading
            button.contentTintColor = .secondaryLabelColor
            desk.addArrangedSubview(button)
        }
    }
    @objc private func openTool(_ button: NSButton) {
        openPage?(ManuscriptPage.allCases[button.tag])
    }
    @objc private func chooseSection(_ sender: NSButton) {
        modePill.selectedIndex = sender == fileHeading ? 0 : 1
        updateNavigation()
        view.window?.makeFirstResponder(sender == fileHeading ? outlineView : tocTable)
    }

    private func updateNavigation() {
        let mode = SidebarLayout(width: view.bounds.width, height: view.bounds.height,
                                 files: outlineView.numberOfRows, headings: outlineItems.count,
                                 rowHeight: outlineView.rowHeight, preferFiles: modePill.selectedIndex == 0)
        guard mode != layoutMode else { return }
        fileHeight.isActive = false
        collapsedOutline.isActive = false
        let useHeaders = mode.usesHeaders
        if layoutMode?.usesHeaders != useHeaders {
            NSLayoutConstraint.deactivate(useHeaders ? singleConstraints : combinedConstraints)
            for element in [fileHeading, outlineHeading, desk] { element.isHidden = !useHeaders }
            for line in dividers { line.isHidden = !useHeaders }
            modePill.isHidden = useHeaders
            NSLayoutConstraint.activate(useHeaders ? combinedConstraints : singleConstraints)
        }
        layoutMode = mode
        fileScroll.isHidden = !mode.filesVisible
        tocScroll.isHidden = !mode.outlineVisible
        eyebrowLabel.stringValue = useHeaders || mode.filesVisible ? L("MANUSCRIPT") : L("DOCUMENT OUTLINE")
        if useHeaders {
            for (heading, visible) in [(fileHeading,mode.filesVisible), (outlineHeading,mode.outlineVisible)] {
                heading.image = NSImage(systemSymbolName: visible ? "chevron.down" : "chevron.right", accessibilityDescription: nil)
                heading.contentTintColor = visible ? .secondaryLabelColor : .labelColor
            }
            if mode.outlineVisible {
                fileHeight.constant = mode.splitHeight
                fileHeight.isActive = true
            } else {
                collapsedOutline.isActive = true
            }
        }
    }

    private let regular = NSView()
    private let rail = NSView()
    private var railButtons: [ProjectMarker:RailButton] = [:]
    private let railAux = RailButton("gearshape", L("Show / hide build files"))
    private var projectNodes: [String:ProjectFileNode] = [:]
    private var markers = ProjectMarkers()
    private var automatic = ProjectMarkers()

    private let tocScroll = NSScrollView()
    private let tocTable = NSTableView()

    private let footerView = NSView()
    private let auxPill = SidebarFooterPill(title: "Aux", tooltip: L("Show / Hide .aux, .log, and build files"))
    private let newFilePill = SidebarFooterPill(symbol: "doc.badge.plus", tooltip: L("New File in Project"))
    private let refreshPill = SidebarFooterPill(symbol: "arrow.clockwise", tooltip: L("Refresh Project Tree"))

    public override func loadView() {
        let surface = SidebarSurface(frame: NSRect(x: 0, y: 0, width: 240, height: 700))
        view = surface
        surface.onAppearanceChange = { [weak self] in
            DispatchQueue.main.async { self?.applySurfaceAndTypography() }
        }
        view.wantsLayer = true
        view.clipsToBounds = true
        regular.frame = view.bounds
        view.addSubview(regular)
        setupUI()
        setupRail()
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
            ? NSColor(srgbRed: 0.118, green: 0.121, blue: 0.134, alpha: 1.0)
            : NSColor(srgbRed: 0.956, green: 0.950, blue: 0.936, alpha: 1.0)
    }

    @objc private func applySurfaceAndTypography() {
        let bg = sidebarSurfaceColor()
        view.layer?.backgroundColor = bg.cgColor
        headerView.layer?.backgroundColor = bg.cgColor
        footerView.layer?.backgroundColor = bg.cgColor
        outlineView.backgroundColor = bg
        tocTable.backgroundColor = bg

        projectTitleLabel.font = TexTypography.editorialHeading(sizeDelta: 9, weight: .bold)
        auxPill.isOn = AppSettings.shared.showAuxFiles
        let rowH = max(30, ceil(AppSettings.shared.uiFontSize * 2.05))
        outlineView.rowHeight = rowH
        tocTable.rowHeight = rowH
        updateRail()
        modePill.needsDisplay = true
        outlineView.reloadData()
        tocTable.reloadData()
        view.needsLayout = true
    }

    private func setupUI() {
        // 1. Editorial Masthead Header
        headerView.wantsLayer = true
        headerView.translatesAutoresizingMaskIntoConstraints = false

        eyebrowLabel.lineBreakMode = .byTruncatingTail
        eyebrowLabel.font = NSFont.systemFont(ofSize: 9.0, weight: .semibold)
        eyebrowLabel.textColor = .secondaryLabelColor
        eyebrowLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        projectTitleLabel.font = TexTypography.editorialHeading(sizeDelta: 9, weight: .bold)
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
        headerSep.isHidden = true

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
        fileCol.minWidth = 0
        fileCol.resizingMask = .autoresizingMask
        fileCol.title = L("Project Files")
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

        outlineView.contextMenu = { [weak self] node in self?.menu(for: node) ?? NSMenu() }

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
        tocCol.minWidth = 0
        tocCol.resizingMask = .autoresizingMask
        tocCol.title = L("Outline")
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
        footerRow.spacing = 2
        footerRow.translatesAutoresizingMaskIntoConstraints = false
        footerView.addSubview(footerRow)

        NSLayoutConstraint.activate([
            footerView.heightAnchor.constraint(equalToConstant: 32),
            footerSep.topAnchor.constraint(equalTo: footerView.topAnchor),
            footerSep.leadingAnchor.constraint(equalTo: footerView.leadingAnchor),
            footerSep.trailingAnchor.constraint(equalTo: footerView.trailingAnchor),

            footerRow.leadingAnchor.constraint(equalTo: footerView.leadingAnchor, constant: 5),
            footerRow.trailingAnchor.constraint(equalTo: footerView.trailingAnchor, constant: -5),
            footerRow.centerYAnchor.constraint(equalTo: footerView.centerYAnchor)
        ])

        for label in [fileHeading,outlineHeading] {
            label.target = self
            label.action = #selector(chooseSection(_:))
            label.isBordered = false
            label.alignment = .left
            label.imagePosition = .imageLeading
            label.symbolConfiguration = .init(pointSize: 9, weight: .semibold)
            label.font = .systemFont(ofSize:10,weight:.semibold)
            label.contentTintColor = .secondaryLabelColor
            label.translatesAutoresizingMaskIntoConstraints = false
            regular.addSubview(label)
        }
        addDesk()
        desk.translatesAutoresizingMaskIntoConstraints = false
        regular.addSubview(desk)
        regular.addSubview(headerView)
        regular.addSubview(fileScroll)
        regular.addSubview(tocScroll)
        regular.addSubview(footerView)

        NSLayoutConstraint.activate([
            headerView.topAnchor.constraint(equalTo: regular.topAnchor),
            headerView.leadingAnchor.constraint(equalTo: regular.leadingAnchor),
            headerView.trailingAnchor.constraint(equalTo: regular.trailingAnchor),
            footerView.leadingAnchor.constraint(equalTo: regular.leadingAnchor),
            footerView.trailingAnchor.constraint(equalTo: regular.trailingAnchor),
            footerView.bottomAnchor.constraint(equalTo: regular.bottomAnchor)
        ])
        for pane in [fileScroll,tocScroll] {
            pane.leadingAnchor.constraint(equalTo: regular.leadingAnchor).isActive = true
            pane.trailingAnchor.constraint(equalTo: regular.trailingAnchor).isActive = true
            singleConstraints += [pane.topAnchor.constraint(equalTo: headerView.bottomAnchor),
                                  pane.bottomAnchor.constraint(equalTo: footerView.topAnchor)]
        }
        for anchor in [outlineHeading.topAnchor, desk.topAnchor] {
            let separator = NSBox()
            separator.boxType = .separator
            separator.translatesAutoresizingMaskIntoConstraints = false
            regular.addSubview(separator)
            separator.isHidden = true
            dividers.append(separator)
            combinedConstraints += [
                separator.leadingAnchor.constraint(equalTo: regular.leadingAnchor, constant: 16),
                separator.trailingAnchor.constraint(equalTo: regular.trailingAnchor, constant: -16),
                separator.bottomAnchor.constraint(equalTo: anchor, constant: -12)
            ]
        }
        combinedConstraints += [
            fileHeading.leadingAnchor.constraint(equalTo: regular.leadingAnchor, constant: 16),
            fileHeading.topAnchor.constraint(equalTo: headerView.bottomAnchor, constant: 8),
            fileScroll.topAnchor.constraint(equalTo: fileHeading.bottomAnchor, constant: 3),
            fileHeading.trailingAnchor.constraint(equalTo: regular.trailingAnchor, constant: -12),
            outlineHeading.trailingAnchor.constraint(equalTo: fileHeading.trailingAnchor),
            fileHeading.heightAnchor.constraint(equalToConstant: 19),
            outlineHeading.heightAnchor.constraint(equalToConstant: 19),
            outlineHeading.leadingAnchor.constraint(equalTo: fileHeading.leadingAnchor),
            outlineHeading.topAnchor.constraint(equalTo: fileScroll.bottomAnchor,constant: 22),
            tocScroll.topAnchor.constraint(equalTo: outlineHeading.bottomAnchor, constant: 4),
            tocScroll.bottomAnchor.constraint(equalTo: desk.topAnchor, constant: -20),
            desk.leadingAnchor.constraint(equalTo: fileHeading.leadingAnchor),
            desk.bottomAnchor.constraint(equalTo: footerView.topAnchor, constant: -15)
        ]
        updateNavigation()
    }

    public func updateProject(rootURL: URL?, nodes: [ProjectFileNode], mainTexURL: URL?) {
        let newRoot = rootURL?.standardizedFileURL
        if newRoot != self.projectRootURL {
            expandedFolderPaths.removeAll()
        }
        self.projectRootURL = newRoot
        self.rootNodes = nodes
        fileHeading.title =  "  " + L("FILES") + "    /    " + String(nodes.count)
        projectNodes.removeAll(keepingCapacity: true)
        func index(_ children: [ProjectFileNode]) {
            for child in children {
                projectNodes[child.url.standardizedFileURL.path] = child
                index(child.children)
            }
        }
        index(nodes)
        if self.mainTexURL != mainTexURL?.standardizedFileURL { automatic = ProjectMarkers() }
        self.mainTexURL = mainTexURL?.standardizedFileURL
        projectTitleLabel.stringValue = newRoot?.lastPathComponent ?? L("No Manuscript")
        projectTitleLabel.toolTip = newRoot?.path

        isRestoringExpansion = true
        updateMarkers(automatic, force: true)
        restoreExpandedState(in: rootNodes)
        isRestoringExpansion = false
        view.needsLayout = true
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
        view.needsLayout = true
    }

    public func outlineViewItemDidCollapse(_ notification: Notification) {
        guard !isRestoringExpansion,
              let node = notification.userInfo?["NSObject"] as? ProjectFileNode,
              node.isDirectory else { return }
        expandedFolderPaths.remove(node.url.standardizedFileURL.path)
        view.needsLayout = true
    }

    public func updateMainTex(_ url: URL?) {
        let changed = self.mainTexURL != url?.standardizedFileURL
        self.mainTexURL = url?.standardizedFileURL
        updateMarkers(changed ? ProjectMarkers() : automatic, force: true)
    }

    public func updateOutline(_ items: [OutlineItem]) {
        self.outlineItems = items
        outlineHeading.title =  "  " + L("OUTLINE") + "    /    " + String(items.count)
        tocTable.reloadData()
        view.needsLayout = true
    }

    private func switchMode(showFiles: Bool) {
        modePill.selectedIndex = showFiles ? 0 : 1
        updateNavigation()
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

    // MARK: - Project markers and narrow navigation

    private var preferences: MarkerPreferences? { projectRootURL.map { MarkerPreferences(root: $0) } }

    private func role(for node: ProjectFileNode) -> ProjectMarker? {
        let path = node.url.standardizedFileURL.path
        if mainTexURL?.path == path { return .main }
        if markers.figures.contains(where: { $0.path == path }) { return .figure }
        if markers.references.contains(where: { $0.path == path }) { return .reference }
        // A collapsed bibliography folder should still be recognizable.
        if node.isDirectory, path != mainTexURL?.deletingLastPathComponent().path,
           markers.references.contains(where: { $0.pathExtension.lowercased() == "bib" && $0.deletingLastPathComponent().path == path }) {
            return .reference
        }
        return nil
    }

    private func symbol(_ role: ProjectMarker) -> String {
        switch role {
        case .main: return "doc.text.fill"
        case .reference: return "books.vertical.fill"
        case .figure: return "photo.stack.fill"
        }
    }

    private func tint(_ role: ProjectMarker) -> NSColor {
        let dark = view.effectiveAppearance.bestMatch(from: [.darkAqua,.aqua]) == .darkAqua
        switch role {
        case .main: return dark ? NSColor(srgbRed: 0.96, green: 0.42, blue: 0.46, alpha: 1) : NSColor(srgbRed: 0.74, green: 0.13, blue: 0.17, alpha: 1)
        case .reference: return dark ? NSColor(srgbRed: 0.76, green: 0.64, blue: 0.93, alpha: 1) : NSColor(srgbRed: 0.46, green: 0.29, blue: 0.65, alpha: 1)
        case .figure: return dark ? NSColor(srgbRed: 0.40, green: 0.77, blue: 0.67, alpha: 1) : NSColor(srgbRed: 0.09, green: 0.47, blue: 0.39, alpha: 1)
        }
    }

    private func destinations(_ role: ProjectMarker) -> [ProjectFileNode] {
        let urls: [URL]
        switch role {
        case .main: urls = [mainTexURL].compactMap { $0 }
        case .reference: urls = Array(markers.references)
        case .figure: urls = Array(markers.figures)
        }
        return urls.sorted { $0.path < $1.path }.compactMap { projectNodes[$0.path] }
    }

    func treeNeedsRefresh(for inputs: Set<URL>) -> Bool {
        inputs.contains { (projectNodes[$0.path] != nil) != FileManager.default.fileExists(atPath: $0.path) }
    }

    func updateMarkers(_ detected: ProjectMarkers, force: Bool = false) {
        automatic = detected
        let resolved = preferences?.resolved(detected, main: mainTexURL) ?? detected
        guard force || resolved != markers else { return }
        markers = resolved
        updateRail()
        outlineView.reloadData()
        if let activeFile, let item = projectNodes[activeFile.standardizedFileURL.path] {
            let row = outlineView.row(forItem:item)
            if row >= 0 { outlineView.selectRowIndexes(IndexSet(integer:row), byExtendingSelection:false) }
        }
    }

    private func setMarker(_ role: ProjectMarker, _ url: URL?) {
        if role == .main {
            if let url { delegate?.sidebar(self, didSetMainTex: url) }
            return
        }
        preferences?.set(role, main: mainTexURL, to: url)
        updateMarkers(automatic)
    }

    private func choices(_ role: ProjectMarker) -> NSMenu {
        let menu = NSMenu()
        if role != .main {
            let reset = SidebarAction(L("Detect %@ from Main", role.rawValue)) { [weak self] in self?.setMarker(role, nil) }
            reset.state = preferences?.selected(role, main: mainTexURL) == nil ? .on : .off
            menu.addItem(reset)
            menu.addItem(.separator())
        }
        let prefix = (projectRootURL?.path ?? "") + "/"
        let selected = Set(destinations(role).map { $0.url.standardizedFileURL.path })
        for path in projectNodes.keys.sorted() where path.hasPrefix(prefix) {
            guard let node = projectNodes[path] else { continue }
            switch role {
            case .main: guard !node.isDirectory, node.url.pathExtension.lowercased() == "tex" else { continue }
            case .reference: guard node.isDirectory || node.url.pathExtension.lowercased() == "bib" else { continue }
            case .figure: guard node.isDirectory else { continue }
            }
            let item = SidebarAction(String(path.dropFirst(prefix.count)) + (node.isDirectory ? "/" : "")) { [weak self] in
                self?.setMarker(role, node.url)
            }
            item.state = selected.contains(path) ? .on : .off
            menu.addItem(item)
        }
        return menu
    }

    private func menu(for node: ProjectFileNode?) -> NSMenu {
        let menu = NSMenu()
        if let node, projectNodes[node.url.standardizedFileURL.path] != nil, let root = projectRootURL,
           node.url.standardizedFileURL.path.hasPrefix(root.path + "/") {
            if !node.isDirectory && node.url.pathExtension.lowercased() == "tex" {
                menu.addItem(SidebarAction(L("Set as Main .tex File")) { [weak self] in self?.setMarker(.main, node.url) })
            }
            if node.isDirectory || node.url.pathExtension.lowercased() == "bib" {
                menu.addItem(SidebarAction(L("Set as REF")) { [weak self] in self?.setMarker(.reference, node.url) })
            }
            if node.isDirectory {
                menu.addItem(SidebarAction(L("Set as FIG")) { [weak self] in self?.setMarker(.figure, node.url) })
            }
        }
        for role in [ProjectMarker.reference, .figure] {
            if preferences?.selected(role, main: mainTexURL) != nil {
                menu.addItem(SidebarAction(L("Reset %@ to Automatic", role.rawValue)) { [weak self] in self?.setMarker(role, nil) })
            }
        }
        if menu.items.count > 0 { menu.addItem(.separator()) }
        menu.addItem(SidebarAction(L("New File Here…")) { [weak self] in
            guard let self, let root = self.projectRootURL else { return }
            let folder = node.map { $0.isDirectory ? $0.url : $0.url.deletingLastPathComponent() } ?? root
            self.delegate?.sidebar(self, didRequestNewFileIn: folder)
        })
        if let node {
            menu.addItem(SidebarAction(L("Reveal in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([node.url]) })
        }
        return menu
    }

    private func fileMenu(_ nodes: [ProjectFileNode], parent: ProjectFileNode? = nil) -> NSMenu {
        let menu = NSMenu()
        if let parent {
            menu.addItem(SidebarAction("Reveal \(parent.name) in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([parent.url])
            })
            menu.addItem(.separator())
        }
        let dark = view.effectiveAppearance.bestMatch(from: [.darkAqua,.aqua]) == .darkAqua
        for node in nodes {
            let marker = role(for: node)
            let label = node.name + (marker.map { "   ·   " + $0.rawValue } ?? "")
            let item = SidebarAction(label) { [weak self] in
                guard let self else { return }
                self.delegate?.sidebar(self, didSelectFile: node.url)
            }
            let icon = marker.map(symbol) ?? editorialIconInfo(for: node, isDark: dark).0
            item.image = NSImage(systemSymbolName: icon, accessibilityDescription: node.name)
            if node.isDirectory { item.submenu = fileMenu(node.children, parent: node) }
            menu.addItem(item)
        }
        return menu
    }

    private func show(_ menu: NSMenu, beside button: NSButton) {
        menu.popUp(positioning: nil, at: NSPoint(x: button.bounds.maxX + 6, y: button.bounds.maxY), in: button)
    }

    private func jump(_ role: ProjectMarker, button: NSButton) {
        let nodes = destinations(role)
        guard !nodes.isEmpty else { show(choices(role), beside: button); return }
        if nodes.count == 1, let node = nodes.first {
            if node.isDirectory { show(fileMenu(node.children, parent: node), beside: button) }
            else { delegate?.sidebar(self, didSelectFile: node.url) }
        } else {
            let menu = fileMenu(nodes)
            for (item,node) in zip(menu.items,nodes) {
                item.title = String(node.url.standardizedFileURL.path.dropFirst((projectRootURL?.path.count ?? 0) + 1))
            }
            show(menu, beside: button)
        }
    }

    private func setupRail() {
        rail.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(rail)
        let files = RailButton("folder", L("Project files"))
        files.onPress = { [weak self] button in
            guard let self else { return }
            if self.projectRootURL == nil { self.delegate?.sidebarDidRequestOpenFolder(self) }
            else { self.show(self.fileMenu(self.rootNodes), beside: button) }
        }
        let outline = RailButton("list.bullet.indent", L("Document outline"))
        outline.onPress = { [weak self] button in
            guard let self else { return }
            let menu = NSMenu()
            for section in self.outlineItems {
                let item = SidebarAction("\(section.title)   ·   L\(section.lineNumber)") { [weak self] in
                    guard let self else { return }
                    self.delegate?.sidebar(self, didSelectOutlineItem: section)
                }
                item.indentationLevel = min(5, max(0, section.level - 1))
                menu.addItem(item)
            }
            if menu.items.isEmpty { menu.addItem(withTitle: L("No sections"), action: nil, keyEquivalent: "") }
            self.show(menu, beside: button)
        }
        let rule = NSBox()
        rule.boxType = .separator
        rule.widthAnchor.constraint(equalToConstant: 26).isActive = true
        let top = NSStackView(views: [files,outline,rule])
        for role in ProjectMarker.allCases {
            let button = RailButton(symbol(role), role.rawValue, showBadge: true)
            button.onPress = { [weak self] in self?.jump(role, button: $0) }
            button.onMenu = { [weak self] in self?.choices(role) }
            railButtons[role] = button
            top.addArrangedSubview(button)
        }
        let new = RailButton("doc.badge.plus", L("New file"))
        new.onPress = { [weak self] _ in self?.handleNewFile() }
        let reload = RailButton("arrow.clockwise", L("Refresh project"))
        reload.onPress = { [weak self] _ in self?.handleRefresh() }
        railAux.onPress = { [weak self] _ in self?.handleAuxToggle() }
        let bottom = NSStackView(views: [railAux,new,reload])
        for stack in [top,bottom] {
            stack.orientation = .vertical
            stack.alignment = .centerX
            stack.spacing = 5
            stack.translatesAutoresizingMaskIntoConstraints = false
            rail.addSubview(stack)
            stack.centerXAnchor.constraint(equalTo: rail.centerXAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            rail.topAnchor.constraint(equalTo: view.topAnchor),
            rail.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            rail.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            rail.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            top.topAnchor.constraint(equalTo: rail.topAnchor, constant: 9),
            bottom.bottomAnchor.constraint(equalTo: rail.bottomAnchor, constant: -8)
        ])
        updateRail()
    }

    private func updateRail() {
        for (role, button) in railButtons {
            let nodes = destinations(role)
            let paths = nodes.map { String($0.url.standardizedFileURL.path.dropFirst((projectRootURL?.path.count ?? 0) + 1)) }
            let description = role.rawValue + " · " + (paths.isEmpty ? L("Choose…") : paths.joined(separator: ", "))
            button.toolTip = description + "\n" + L("Right-click to edit")
            button.setAccessibilityLabel(description)
            button.contentTintColor = nodes.isEmpty ? .secondaryLabelColor : tint(role)
            button.needsDisplay = true
        }
        railAux.contentTintColor = AppSettings.shared.showAuxFiles ? tint(.main) : .secondaryLabelColor
    }

    public override func viewDidLayout() {
        super.viewDidLayout()
        updateNavigation()
        let compact = view.bounds.width < Self.compactThreshold
        if slim != (view.bounds.width < 156) {
            slim = view.bounds.width < 156
            eyebrowLabel.isHidden = slim
            auxPill.compact = slim
            modePill.toolTip = slim ? L("Files  /  Outline") : nil
            modePill.needsDisplay = true
            outlineView.indentationPerLevel = slim ? 8 : 14
            outlineView.reloadData()
            if let activeFile, let node = projectNodes[activeFile.standardizedFileURL.path], outlineView.row(forItem: node) >= 0 {
                outlineView.selectRowIndexes(IndexSet(integer: outlineView.row(forItem: node)), byExtendingSelection: false)
            }
            tocTable.reloadData()
        }
        if regular.isHidden != compact { regular.isHidden = compact }
        if rail.isHidden == compact { rail.isHidden = !compact }
        let frame = NSRect(x: 0, y: 0, width: max(Self.compactThreshold, view.bounds.width), height: view.bounds.height)
        if regular.frame != frame { regular.frame = frame }
    }


    // MARK: - NSOutlineViewDataSource & Delegate

    public func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat {
        if slim, let node = item as? ProjectFileNode, role(for: node) != nil { return 44 }
        return outlineView.rowHeight
    }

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
        let cell = outlineView.makeView(withIdentifier: cellID, owner: self) as? FileRowCell ?? FileRowCell(frame: .zero)
        cell.identifier = cellID
        let marker = role(for: node)
        let isShadowCacheFolder = (node.isDirectory && node.name == "src" && node.url.path.contains("/LumenTex/builds/"))
        let isDark = view.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua

        cell.textField?.stringValue = isShadowCacheFolder ? L("Build Cache (aux/log)") : node.name
        cell.textField?.font = TexTypography.uiFont(sizeDelta: slim ? min(-1, 12 - AppSettings.shared.uiFontSize) : -0.5, weight: marker == nil ? .regular : .semibold)
        cell.textField?.textColor = (FileKind.isBuildArtifact(node.url) || isShadowCacheFolder)
            ? .secondaryLabelColor : NSColor.labelColor.withAlphaComponent(marker == nil ? 0.88 : 1)
        cell.toolTip = (marker.map { $0.rawValue + " · " } ?? "") + node.url.path

        let (icon, color) = marker.map { (symbol($0), tint($0)) } ?? editorialIconInfo(for: node, isDark: isDark)
        cell.mark(marker, tint: color)
        let cfg = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .medium)
            .applying(.init(paletteColors: [color]))
        cell.imageView?.image = NSImage(systemSymbolName: icon, accessibilityDescription: marker?.rawValue)?.withSymbolConfiguration(cfg)

        return cell
    }

    /// Harmonized Nature + Apple scholarly color palette (refined muted jewel tones, zero jarring neon).
    private func editorialIconInfo(for node: ProjectFileNode, isDark: Bool) -> (String, NSColor) {
        if node.isDirectory {
            return ("folder.fill", isDark
                ? NSColor(srgbRed: 0.56, green: 0.67, blue: 0.80, alpha: 0.92)
                : NSColor(srgbRed: 0.36, green: 0.49, blue: 0.64, alpha: 0.92))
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

        let leftIndent: CGFloat = slim ? 6 : CGFloat(12 + max(0, item.level - 1) * 12)
        lineBadge.isHidden = slim
        if slim { lineBadge.stringValue = "" }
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
