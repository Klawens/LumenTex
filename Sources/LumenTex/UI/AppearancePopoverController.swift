import AppKit
import LumenTexCore

// MARK: - Live-Swatch Top-Right Toolbar Theme Capsule (Apple + Nature Style)

public final class ThemeCapsuleButton: NSControl {
    public var onPress: (() -> Void)?
    private var isHovered = false
    private var trackingArea: NSTrackingArea?

    public var activeThemeID: EditorThemeID = AppSettings.shared.editorThemeID {
        didSet {
            invalidateIntrinsicContentSize()
            needsDisplay = true
        }
    }

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    private func shortTitle(for id: EditorThemeID) -> String {
        switch id {
        case .autoSystem: return "Auto Theme"
        case .paperLight: return "Nature Light"
        case .githubLight: return "Apple White"
        case .solarizedLight: return "Solarized"
        case .catppuccinLatte: return "Latte"
        case .oneDarkPro: return "Nature Dark"
        case .tokyoNight: return "Tokyo Night"
        case .catppuccinMocha: return "Mocha"
        case .nordDark: return "Nord Polar"
        }
    }

    public override var intrinsicContentSize: NSSize {
        let title = shortTitle(for: activeThemeID) as NSString
        let font = NSFont.systemFont(ofSize: 12, weight: .medium)
        let w = title.size(withAttributes: [.font: font]).width
        return NSSize(width: ceil(w) + 46, height: 26)
    }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea { removeTrackingArea(existing) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    public override func mouseEntered(with event: NSEvent) {
        isHovered = true
        needsDisplay = true
    }

    public override func mouseExited(with event: NSEvent) {
        isHovered = false
        needsDisplay = true
    }

    public override func mouseDown(with event: NSEvent) {
        onPress?()
    }

    public override func draw(_ dirtyRect: NSRect) {
        let isDarkSys = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let resolved = EditorTheme.resolve(activeThemeID, systemIsDark: isDarkSys)

        let rect = bounds.insetBy(dx: 0.75, dy: 0.75)
        let pill = NSBezierPath(roundedRect: rect, xRadius: rect.height / 2.0, yRadius: rect.height / 2.0)

        let fill: NSColor
        if isHovered {
            fill = isDarkSys ? NSColor.white.withAlphaComponent(0.12) : NSColor.black.withAlphaComponent(0.07)
        } else {
            fill = isDarkSys ? NSColor.white.withAlphaComponent(0.07) : NSColor.black.withAlphaComponent(0.04)
        }
        fill.setFill()
        pill.fill()

        let stroke = isDarkSys ? NSColor.white.withAlphaComponent(0.18) : NSColor.black.withAlphaComponent(0.14)
        stroke.setStroke()
        pill.lineWidth = 0.8
        pill.stroke()

        // Dual-tone live theme preview orb (background + editorial crimson/section accent)
        let orbRect = NSRect(x: 8, y: (bounds.height - 13) / 2.0, width: 13, height: 13)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(ovalIn: orbRect).addClip()
        resolved.background.setFill()
        orbRect.fill()
        resolved.section.setFill()
        NSRect(x: orbRect.midX, y: orbRect.minY, width: orbRect.width / 2.0, height: orbRect.height).fill()
        NSGraphicsContext.restoreGraphicsState()

        let orbRing = NSBezierPath(ovalIn: orbRect)
        (isDarkSys ? NSColor.white.withAlphaComponent(0.35) : NSColor.black.withAlphaComponent(0.22)).setStroke()
        orbRing.lineWidth = 0.75
        orbRing.stroke()

        // Serif theme title
        let title = shortTitle(for: activeThemeID) as NSString
        let font = NSFont.systemFont(ofSize: 12, weight: .medium)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.labelColor
        ]
        let tSize = title.size(withAttributes: attrs)
        title.draw(at: NSPoint(x: 26, y: (bounds.height - tSize.height) / 2.0 + 0.5), withAttributes: attrs)

        // Subtle adaptive chevron on right
        let chevStr = "⌄" as NSString
        let chevAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: NSColor.secondaryLabelColor
        ]
        let cSz = chevStr.size(withAttributes: chevAttrs)
        chevStr.draw(at: NSPoint(x: bounds.width - cSz.width - 7, y: (bounds.height - cSz.height) / 2.0 + 2.5), withAttributes: chevAttrs)
    }
}

// MARK: - Miniature Live LaTeX Theme Preview Card (Nature + Apple Gallery Card)

private final class ThemePreviewCardView: NSControl {
    let themeID: EditorThemeID
    var isSelectedCard: Bool = false {
        didSet { needsDisplay = true }
    }
    var onSelect: ((EditorThemeID) -> Void)?

    private var isHovered = false
    private var trackingArea: NSTrackingArea?

    override var isFlipped: Bool { true }

    init(themeID: EditorThemeID) {
        self.themeID = themeID
        super.init(frame: NSRect(x: 0, y: 0, width: 176, height: 76))
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: 76).isActive = true
        toolTip = themeID.displayName
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea { removeTrackingArea(existing) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        onSelect?(themeID)
    }

    private var shortCardTitle: String {
        switch themeID {
        case .paperLight: return "Nature Editorial"
        case .githubLight: return "Apple Crisp White"
        case .solarizedLight: return "Solarized Ivory"
        case .catppuccinLatte: return "Catppuccin Latte"
        case .oneDarkPro: return "Nature Observatory"
        case .tokyoNight: return "Tokyo Night"
        case .catppuccinMocha: return "Catppuccin Mocha"
        case .nordDark: return "Nord Polar"
        case .autoSystem: return "Auto"
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let t = EditorTheme.theme(for: themeID)
        let cardRect = bounds.insetBy(dx: 1.5, dy: 1.5)
        let radius: CGFloat = 9.0
        let cardPath = NSBezierPath(roundedRect: cardRect, xRadius: radius, yRadius: radius)

        // Card fill
        NSGraphicsContext.saveGraphicsState()
        cardPath.addClip()

        // 1. Paper canvas background
        t.background.setFill()
        cardRect.fill()

        // 2. Signature 3px Nature-journal editorial top masthead strip
        let topStrip = NSRect(x: cardRect.minX, y: cardRect.minY, width: cardRect.width, height: 3.0)
        t.section.setFill()
        topStrip.fill()

        // 3. Miniature gutter column (lines 1-3)
        let codeTop = cardRect.minY + 3.0
        let captionH: CGFloat = 22.0
        let codeH = cardRect.height - 3.0 - captionH
        let gutterW: CGFloat = 19.0
        let gutterRect = NSRect(x: cardRect.minX, y: codeTop, width: gutterW, height: codeH)
        t.gutterBackground.setFill()
        gutterRect.fill()

        // Gutter hairline
        t.gutterBorder.setStroke()
        let gLine = NSBezierPath()
        gLine.move(to: NSPoint(x: gutterRect.maxX - 0.5, y: codeTop))
        gLine.line(to: NSPoint(x: gutterRect.maxX - 0.5, y: codeTop + codeH))
        gLine.lineWidth = 0.6
        gLine.stroke()

        // Active-line subtle band on line 1
        t.activeLine.setFill()
        NSRect(x: gutterRect.maxX, y: codeTop + 4, width: cardRect.width - gutterW, height: 14).fill()

        // Miniature line numbers
        let numFont = NSFont.monospacedDigitSystemFont(ofSize: 7.5, weight: .regular)
        let numAttrs: [NSAttributedString.Key: Any] = [.font: numFont, .foregroundColor: t.gutterText]
        for (i, n) in ["1", "2", "3"].enumerated() {
            let y = codeTop + 6 + CGFloat(i) * 14
            (n as NSString).draw(at: NSPoint(x: cardRect.minX + 7, y: y), withAttributes: numAttrs)
        }

        // Miniature live LaTeX syntax preview (3 crisp lines!)
        let codeFont = TexTypography.systemSerif(size: 8.8, weight: .regular)
        let boldCode = TexTypography.systemSerif(size: 8.8, weight: .bold)
        let italicCode = NSFontManager.shared.convert(codeFont, toHaveTrait: .italicFontMask)
        let x0 = gutterRect.maxX + 6

        // Line 1: \section{Optics}
        let l1 = NSMutableAttributedString(string: "\\section{Optics}", attributes: [.font: boldCode, .foregroundColor: t.section])
        l1.draw(at: NSPoint(x: x0, y: codeTop + 5.5))

        // Line 2: Let $E = h\nu$
        let l2 = NSMutableAttributedString()
        l2.append(NSAttributedString(string: "Let ", attributes: [.font: codeFont, .foregroundColor: t.text]))
        l2.append(NSAttributedString(string: "$E = h\\nu$", attributes: [.font: codeFont, .foregroundColor: t.math]))
        l2.append(NSAttributedString(string: " in ", attributes: [.font: codeFont, .foregroundColor: t.text]))
        l2.append(NSAttributedString(string: "\\mathbb{R}", attributes: [.font: codeFont, .foregroundColor: t.keyword]))
        l2.draw(at: NSPoint(x: x0, y: codeTop + 19.5))

        // Line 3: \cite{planck} % note
        let l3 = NSMutableAttributedString()
        l3.append(NSAttributedString(string: "\\cite{planck}", attributes: [.font: codeFont, .foregroundColor: t.reference]))
        l3.append(NSAttributedString(string: " % ref", attributes: [.font: italicCode, .foregroundColor: t.comment]))
        l3.draw(at: NSPoint(x: x0, y: codeTop + 33.5))

        // 4. Editorial bottom caption bar
        let capRect = NSRect(x: cardRect.minX, y: cardRect.maxY - captionH, width: cardRect.width, height: captionH)
        t.gutterBackground.setFill()
        capRect.fill()

        t.gutterBorder.setStroke()
        let capSep = NSBezierPath()
        capSep.move(to: NSPoint(x: capRect.minX, y: capRect.minY + 0.5))
        capSep.line(to: NSPoint(x: capRect.maxX, y: capRect.minY + 0.5))
        capSep.lineWidth = 0.6
        capSep.stroke()

        let titleFont = TexTypography.systemSerif(size: 10.5, weight: isSelectedCard ? .bold : .medium)
        let titleAttrs: [NSAttributedString.Key: Any] = [.font: titleFont, .foregroundColor: t.text]
        let titleStr = shortCardTitle as NSString
        let tSz = titleStr.size(withAttributes: titleAttrs)
        titleStr.draw(at: NSPoint(x: capRect.minX + 8, y: capRect.minY + (captionH - tSz.height) / 2.0), withAttributes: titleAttrs)

        // Selected checkmark badge
        if isSelectedCard {
            let badgeRect = NSRect(x: capRect.maxX - 18, y: capRect.minY + (captionH - 13) / 2.0, width: 13, height: 13)
            t.section.setFill()
            NSBezierPath(ovalIn: badgeRect).fill()
            let check = "✓" as NSString
            let cAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 8.5, weight: .bold),
                .foregroundColor: NSColor.white
            ]
            let cSz = check.size(withAttributes: cAttrs)
            check.draw(
                at: NSPoint(x: badgeRect.midX - cSz.width / 2.0, y: badgeRect.midY - cSz.height / 2.0),
                withAttributes: cAttrs
            )
        }

        NSGraphicsContext.restoreGraphicsState()

        // Crisp outer selection / hover ring
        if isSelectedCard {
            t.section.setStroke()
            cardPath.lineWidth = 2.0
            cardPath.stroke()
        } else if isHovered {
            NSColor.labelColor.withAlphaComponent(0.35).setStroke()
            cardPath.lineWidth = 1.2
            cardPath.stroke()
        } else {
            t.gutterBorder.setStroke()
            cardPath.lineWidth = 0.9
            cardPath.stroke()
        }
    }
}

// MARK: - Editorial Studio Popover (Nature + Apple Theme & Typography Studio)

public final class AppearancePopoverController: NSViewController {
    public var onJumpToPDF: (() -> Void)?
    public var onToggleBuildLog: (() -> Void)?
    public var onOpenSettings: (() -> Void)?

    private let autoButton = NSButton()
    private let editorFontPopup = NSPopUpButton()
    private let editorSizeLabel = NSTextField(labelWithString: "")
    private let uiStyleControl = NSSegmentedControl(labels: [L("Editorial Serif"), L("Apple Sans")], trackingMode: .selectOne, target: nil, action: nil)
    private let uiSizeLabel = NSTextField(labelWithString: "")
    private var cards: [ThemePreviewCardView] = []

    public override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 404, height: 590))
        view.wantsLayer = true
        setupUI()
        refreshState()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(refreshState),
            name: AppSettings.didChangeNotification,
            object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func setupUI() {
        let root = NSStackView()
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 12
        root.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(root)

        NSLayoutConstraint.activate([
            root.topAnchor.constraint(equalTo: view.topAnchor, constant: 16),
            root.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -14),
            root.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 18),
            root.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -18)
        ])

        // 1. Nature + Apple Editorial Masthead
        let title = NSTextField(labelWithString: L("Editorial Studio"))
        title.font = TexTypography.systemSerif(size: 17, weight: .bold)
        title.textColor = .labelColor

        let subtitle = NSTextField(labelWithString: L("THEMES & TYPOGRAPHY"))
        subtitle.font = NSFont.systemFont(ofSize: 9.5, weight: .semibold)
        subtitle.textColor = .tertiaryLabelColor

        let titleCol = NSStackView(views: [title, subtitle])
        titleCol.orientation = .vertical
        titleCol.alignment = .leading
        titleCol.spacing = 1

        autoButton.title = L("Auto (macOS)")
        autoButton.setButtonType(.pushOnPushOff)
        autoButton.bezelStyle = .rounded
        autoButton.controlSize = .small
        autoButton.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        autoButton.target = self
        autoButton.action = #selector(toggleAutoTheme)

        let mastheadRow = NSStackView(views: [titleCol, NSView(), autoButton])
        mastheadRow.orientation = .horizontal
        mastheadRow.alignment = .centerY
        root.addArrangedSubview(mastheadRow)
        mastheadRow.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true

        // Signature Nature crimson masthead rule
        let crimsonRule = NSView()
        crimsonRule.wantsLayer = true
        crimsonRule.layer?.backgroundColor = NSColor(srgbRed: 0.72, green: 0.11, blue: 0.14, alpha: 0.90).cgColor
        crimsonRule.translatesAutoresizingMaskIntoConstraints = false
        crimsonRule.heightAnchor.constraint(equalToConstant: 2.0).isActive = true
        root.addArrangedSubview(crimsonRule)
        crimsonRule.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true

        // 2. Light Editions Gallery (2x2)
        root.addArrangedSubview(sectionLabel(L("LIGHT EDITIONS")))
        let lightGrid = makeCardGrid(EditorThemeID.lightThemes)
        root.addArrangedSubview(lightGrid)
        lightGrid.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true

        // 3. Dark Editions Gallery (2x2)
        root.addArrangedSubview(sectionLabel(L("DARK EDITIONS")))
        let darkGrid = makeCardGrid(EditorThemeID.darkThemes)
        root.addArrangedSubview(darkGrid)
        darkGrid.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true

        // 4. Apple-Style Grouped Typography Surface
        let typoCard = NSView()
        typoCard.wantsLayer = true
        typoCard.layer?.cornerRadius = 10
        typoCard.layer?.backgroundColor = NSColor.controlBackgroundColor.withAlphaComponent(0.6).cgColor
        typoCard.layer?.borderWidth = 0.75
        typoCard.layer?.borderColor = NSColor.separatorColor.cgColor
        typoCard.translatesAutoresizingMaskIntoConstraints = false

        let typoStack = NSStackView()
        typoStack.orientation = .vertical
        typoStack.alignment = .leading
        typoStack.spacing = 8
        typoStack.translatesAutoresizingMaskIntoConstraints = false
        typoCard.addSubview(typoStack)

        NSLayoutConstraint.activate([
            typoStack.topAnchor.constraint(equalTo: typoCard.topAnchor, constant: 10),
            typoStack.bottomAnchor.constraint(equalTo: typoCard.bottomAnchor, constant: -10),
            typoStack.leadingAnchor.constraint(equalTo: typoCard.leadingAnchor, constant: 12),
            typoStack.trailingAnchor.constraint(equalTo: typoCard.trailingAnchor, constant: -12)
        ])

        // Manuscript font row
        let edLabel = NSTextField(labelWithString: L("Manuscript"))
        edLabel.font = TexTypography.systemSerif(size: 12, weight: .semibold)
        edLabel.widthAnchor.constraint(equalToConstant: 74).isActive = true

        editorFontPopup.controlSize = .small
        for fam in EditorFontFamily.allCases {
            editorFontPopup.addItem(withTitle: fam.displayName)
            editorFontPopup.lastItem?.representedObject = fam
        }
        editorFontPopup.target = self
        editorFontPopup.action = #selector(editorFontChanged)

        let edSizePill = makeCompactSizeControl(valueLabel: editorSizeLabel, dec: #selector(decEditorSize), inc: #selector(incEditorSize))
        let edRow = NSStackView(views: [edLabel, editorFontPopup, edSizePill])
        edRow.orientation = .horizontal
        edRow.alignment = .centerY
        edRow.spacing = 6
        typoStack.addArrangedSubview(edRow)
        edRow.widthAnchor.constraint(equalTo: typoStack.widthAnchor).isActive = true

        let innerSep = NSBox()
        innerSep.boxType = .separator
        typoStack.addArrangedSubview(innerSep)
        innerSep.widthAnchor.constraint(equalTo: typoStack.widthAnchor).isActive = true

        // Interface font row
        let uiLabel = NSTextField(labelWithString: L("Interface"))
        uiLabel.font = TexTypography.systemSerif(size: 12, weight: .semibold)
        uiLabel.widthAnchor.constraint(equalToConstant: 74).isActive = true

        uiStyleControl.segmentStyle = .rounded
        uiStyleControl.controlSize = .small
        uiStyleControl.target = self
        uiStyleControl.action = #selector(uiStyleChanged)

        let uiSizePill = makeCompactSizeControl(valueLabel: uiSizeLabel, dec: #selector(decUISize), inc: #selector(incUISize))
        let uiRow = NSStackView(views: [uiLabel, uiStyleControl, uiSizePill])
        uiRow.orientation = .horizontal
        uiRow.alignment = .centerY
        uiRow.spacing = 6
        typoStack.addArrangedSubview(uiRow)
        uiRow.widthAnchor.constraint(equalTo: typoStack.widthAnchor).isActive = true

        root.addArrangedSubview(typoCard)
        typoCard.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true

        // 5. Clean Utility Footer
        let syncBtn = makeFooterButton(L("Sync PDF"), symbol: "arrow.right.doc.on.clipboard", action: #selector(handleJumpToPDF))
        let logBtn = makeFooterButton(L("Build Log"), symbol: "exclamationmark.bubble", action: #selector(handleToggleLog))
        let prefsBtn = makeFooterButton(L("Settings…"), symbol: "gearshape", action: #selector(handleOpenSettings))

        let footer = NSStackView(views: [syncBtn, logBtn, prefsBtn])
        footer.orientation = .horizontal
        footer.distribution = .fillEqually
        footer.spacing = 8
        root.addArrangedSubview(footer)
        footer.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
    }

    private func sectionLabel(_ text: String) -> NSTextField {
        let lbl = NSTextField(labelWithString: text)
        lbl.font = NSFont.systemFont(ofSize: 9.5, weight: .semibold)
        lbl.textColor = .secondaryLabelColor
        return lbl
    }

    private func makeCardGrid(_ ids: [EditorThemeID]) -> NSStackView {
        let vstack = NSStackView()
        vstack.orientation = .vertical
        vstack.spacing = 8

        var idx = 0
        while idx < ids.count {
            let row = NSStackView()
            row.orientation = .horizontal
            row.distribution = .fillEqually
            row.spacing = 8
            for offset in 0..<2 where idx + offset < ids.count {
                let card = ThemePreviewCardView(themeID: ids[idx + offset])
                card.onSelect = { id in
                    AppSettings.shared.editorThemeID = id
                }
                cards.append(card)
                row.addArrangedSubview(card)
            }
            vstack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: vstack.widthAnchor).isActive = true
            idx += 2
        }
        return vstack
    }

    private func makeCompactSizeControl(valueLabel: NSTextField, dec: Selector, inc: Selector) -> NSStackView {
        let decBtn = NSButton(title: "−", target: self, action: dec)
        decBtn.bezelStyle = .rounded
        decBtn.controlSize = .small

        valueLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        valueLabel.alignment = .center
        valueLabel.widthAnchor.constraint(equalToConstant: 36).isActive = true

        let incBtn = NSButton(title: "+", target: self, action: inc)
        incBtn.bezelStyle = .rounded
        incBtn.controlSize = .small

        let stack = NSStackView(views: [decBtn, valueLabel, incBtn])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 3
        return stack
    }

    private func makeFooterButton(_ title: String, symbol: String, action: Selector) -> NSButton {
        let btn = NSButton(title: title, target: self, action: action)
        btn.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        btn.imagePosition = .imageLeading
        btn.bezelStyle = .rounded
        btn.controlSize = .small
        btn.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        return btn
    }

    @objc public func refreshState() {
        let s = AppSettings.shared
        autoButton.state = (s.editorThemeID == .autoSystem) ? .on : .off
        autoButton.contentTintColor = (s.editorThemeID == .autoSystem)
            ? NSColor(srgbRed: 0.72, green: 0.11, blue: 0.14, alpha: 1.0)
            : nil

        let sysDark = view.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let effectiveID = EditorTheme.resolve(s.editorThemeID, systemIsDark: sysDark).id

        for card in cards {
            card.isSelectedCard = (s.editorThemeID == card.themeID) || (s.editorThemeID == .autoSystem && card.themeID == effectiveID)
        }

        if let idx = EditorFontFamily.allCases.firstIndex(of: s.editorFontFamily) {
            editorFontPopup.selectItem(at: idx)
        }
        editorSizeLabel.stringValue = String(format: "%.1f", Double(s.editorFontSize))
        uiStyleControl.selectedSegment = (s.uiFontStyle == .claudeEditorial) ? 0 : 1
        uiSizeLabel.stringValue = String(format: "%.1f", Double(s.uiFontSize))
    }

    @objc private func toggleAutoTheme() {
        AppSettings.shared.editorThemeID = .autoSystem
    }

    @objc private func editorFontChanged() {
        if let fam = editorFontPopup.selectedItem?.representedObject as? EditorFontFamily {
            AppSettings.shared.editorFontFamily = fam
        }
    }

    @objc private func decEditorSize() { AppSettings.shared.editorFontSize -= 0.5 }
    @objc private func incEditorSize() { AppSettings.shared.editorFontSize += 0.5 }

    @objc private func uiStyleChanged() {
        AppSettings.shared.uiFontStyle = (uiStyleControl.selectedSegment == 0) ? .claudeEditorial : .appleClean
    }

    @objc private func decUISize() { AppSettings.shared.uiFontSize -= 0.5 }
    @objc private func incUISize() { AppSettings.shared.uiFontSize += 0.5 }

    @objc private func handleJumpToPDF() { onJumpToPDF?() }
    @objc private func handleToggleLog() { onToggleBuildLog?() }
    @objc private func handleOpenSettings() { onOpenSettings?() }
}
