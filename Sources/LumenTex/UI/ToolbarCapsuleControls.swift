import AppKit
import LumenTexCore

// MARK: - Unified Apple + Nature Glass Capsule Toolbar Controls

/// Sleek 26pt glass capsule icon/glyph button (used for Sidebar, Open Project, Clean Aux, Symbols ∑).
public final class EditorialIconCapsule: NSControl {
    public var onPress: (() -> Void)?
    private let symbolName: String?
    private let glyphText: String?
    private var isHovered = false
    private var isPressed = false
    private var trackingArea: NSTrackingArea?

    public init(symbolName: String? = nil, glyphText: String? = nil, tooltip: String) {
        self.symbolName = symbolName
        self.glyphText = glyphText
        super.init(frame: NSRect(x: 0, y: 0, width: 32, height: 26))
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        toolTip = tooltip
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    public override var intrinsicContentSize: NSSize {
        NSSize(width: 32, height: 26)
    }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea { removeTrackingArea(existing) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    public override func mouseEntered(with event: NSEvent) { isHovered = true; needsDisplay = true }
    public override func mouseExited(with event: NSEvent) { isHovered = false; isPressed = false; needsDisplay = true }
    public override func mouseDown(with event: NSEvent) { isPressed = true; needsDisplay = true }
    public override func mouseUp(with event: NSEvent) {
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        isPressed = false
        needsDisplay = true
        if inside { onPress?() }
    }

    public override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.75, dy: 0.75)
        let pill = NSBezierPath(roundedRect: rect, xRadius: 8.5, yRadius: 8.5)

        if isPressed || isHovered {
            NSColor.labelColor.withAlphaComponent(isPressed ? 0.13 : 0.065).setFill()
            pill.fill()
        }

        if let glyph = glyphText {
            let font = TexTypography.systemSerif(size: 13.5, weight: .semibold)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor.labelColor.withAlphaComponent(isHovered ? 1.0 : 0.88)
            ]
            let ns = glyph as NSString
            let sz = ns.size(withAttributes: attrs)
            ns.draw(at: NSPoint(x: (bounds.width - sz.width) / 2.0, y: (bounds.height - sz.height) / 2.0 + 0.5), withAttributes: attrs)
        } else if let name = symbolName,
                  let base = NSImage(systemSymbolName: name, accessibilityDescription: toolTip) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .medium)
                .applying(.init(paletteColors: [NSColor.labelColor.withAlphaComponent(isHovered ? 1.0 : 0.82)]))
            let img = base.withSymbolConfiguration(cfg) ?? base
            let sz = img.size
            let drawRect = NSRect(
                x: (bounds.width - sz.width) / 2.0,
                y: (bounds.height - sz.height) / 2.0,
                width: sz.width,
                height: sz.height
            )
            img.draw(in: drawRect)
        }
    }
}

/// Sleek 26pt glass dropdown capsule (replaces stock blue-arrow NSPopUpButton for Main .tex & Engine).
public final class EditorialDropdownCapsule: NSControl {
    public struct Option {
        public let title: String
        public let representedObject: Any?
        public init(title: String, representedObject: Any? = nil) {
            self.title = title
            self.representedObject = representedObject
        }
    }

    public var options: [Option] = [] {
        didSet {
            if selectedIndex >= options.count { selectedIndex = max(0, options.count - 1) }
            invalidateIntrinsicContentSize()
            needsDisplay = true
        }
    }
    public var selectedIndex: Int = 0 {
        didSet {
            invalidateIntrinsicContentSize()
            needsDisplay = true
        }
    }
    public var placeholder: String = "—"
    public var onSelect: ((Int, Option) -> Void)?

    private let symbolName: String
    private let maxWidth: CGFloat
    private var isHovered = false
    private var trackingArea: NSTrackingArea?

    public var selectedOption: Option? {
        options.indices.contains(selectedIndex) ? options[selectedIndex] : nil
    }

    public init(symbolName: String, maxWidth: CGFloat = 155, tooltip: String) {
        self.symbolName = symbolName
        self.maxWidth = maxWidth
        super.init(frame: NSRect(x: 0, y: 0, width: 110, height: 26))
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        toolTip = tooltip
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    private var currentTitle: String {
        selectedOption?.title ?? placeholder
    }

    public override var intrinsicContentSize: NSSize {
        let font = NSFont.systemFont(ofSize: 12.0, weight: .medium)
        let w = (currentTitle as NSString).size(withAttributes: [.font: font]).width
        return NSSize(width: min(maxWidth, max(78, ceil(w) + 44)), height: 26)
    }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea { removeTrackingArea(existing) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    public override func mouseEntered(with event: NSEvent) { isHovered = true; needsDisplay = true }
    public override func mouseExited(with event: NSEvent) { isHovered = false; needsDisplay = true }

    public override func mouseDown(with event: NSEvent) {
        guard !options.isEmpty else { return }
        let menu = NSMenu()
        for (i, opt) in options.enumerated() {
            let item = NSMenuItem(title: opt.title, action: #selector(handlePick(_:)), keyEquivalent: "")
            item.target = self
            item.tag = i
            item.state = (i == selectedIndex) ? .on : .off
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -4), in: self)
    }

    @objc private func handlePick(_ sender: NSMenuItem) {
        let idx = sender.tag
        guard options.indices.contains(idx) else { return }
        selectedIndex = idx
        onSelect?(idx, options[idx])
    }

    public override func draw(_ dirtyRect: NSRect) {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let rect = bounds.insetBy(dx: 0.75, dy: 0.75)
        let pill = NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8)

        let fill: NSColor
        if isHovered {
            fill = isDark ? NSColor.white.withAlphaComponent(0.11) : NSColor.black.withAlphaComponent(0.065)
        } else {
            fill = isDark ? NSColor.white.withAlphaComponent(0.06) : NSColor.black.withAlphaComponent(0.035)
        }
        fill.setFill()
        pill.fill()

        let stroke = isDark ? NSColor.white.withAlphaComponent(isHovered ? 0.25 : 0.15) : NSColor.black.withAlphaComponent(isHovered ? 0.19 : 0.11)
        stroke.setStroke()
        pill.lineWidth = 0.75
        pill.stroke()

        // Leading icon
        if let base = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 11.0, weight: .medium)
                .applying(.init(paletteColors: [NSColor.secondaryLabelColor]))
            let img = base.withSymbolConfiguration(cfg) ?? base
            let sz = img.size
            img.draw(in: NSRect(x: 9, y: (bounds.height - sz.height) / 2.0, width: sz.width, height: sz.height))
        }

        // Editorial serif title (truncated cleanly if long)
        let font = NSFont.systemFont(ofSize: 12.0, weight: .medium)
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byTruncatingMiddle
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: options.isEmpty ? NSColor.tertiaryLabelColor : NSColor.labelColor,
            .paragraphStyle: para
        ]
        let tH = (currentTitle as NSString).size(withAttributes: attrs).height
        let textRect = NSRect(x: 25, y: (bounds.height - tH) / 2.0 + 0.5, width: max(20, bounds.width - 42), height: tH + 1)
        (currentTitle as NSString).draw(in: textRect, withAttributes: attrs)

        // Subtle chevron on right
        let chevStr = "⌄" as NSString
        let chevAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11.5, weight: .semibold),
            .foregroundColor: NSColor.secondaryLabelColor
        ]
        let cSz = chevStr.size(withAttributes: chevAttrs)
        chevStr.draw(at: NSPoint(x: bounds.width - cSz.width - 8, y: (bounds.height - cSz.height) / 2.0 + 2.5), withAttributes: chevAttrs)
    }
}

/// Signature Nature-crimson + Apple commercial primary Compile / Stop pill button.
public final class EditorialCompileCapsule: NSControl {
    public var onPress: (() -> Void)?
    public var isCompiling: Bool = false {
        didSet {
            invalidateIntrinsicContentSize()
            needsDisplay = true
        }
    }

    private var isHovered = false
    private var isPressed = false
    private var trackingArea: NSTrackingArea?

    public override init(frame frameRect: NSRect) {
        super.init(frame: NSRect(x: 0, y: 0, width: 92, height: 26))
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        toolTip = L("Compile Manuscript (⌘B)")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    public override var intrinsicContentSize: NSSize {
        NSSize(width: isCompiling ? 89 : 102, height: 30)
    }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea { removeTrackingArea(existing) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    public override func mouseEntered(with event: NSEvent) { isHovered = true; needsDisplay = true }
    public override func mouseExited(with event: NSEvent) { isHovered = false; isPressed = false; needsDisplay = true }
    public override func mouseDown(with event: NSEvent) { isPressed = true; needsDisplay = true }
    public override func mouseUp(with event: NSEvent) {
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        isPressed = false
        needsDisplay = true
        if inside { onPress?() }
    }

    public override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.75, dy: 0.75)
        let pill = NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8)

        NSGraphicsContext.saveGraphicsState()
        pill.addClip()

        // Signature Nature crimson luxury vertical gradient (or deep slate-red when Stop)
        let topColor: NSColor
        let botColor: NSColor
        if isCompiling {
            topColor = NSColor(srgbRed: 0.42, green: 0.16, blue: 0.19, alpha: 1.0)
            botColor = NSColor(srgbRed: 0.30, green: 0.11, blue: 0.14, alpha: 1.0)
        } else if isPressed {
            topColor = NSColor(srgbRed: 0.62, green: 0.09, blue: 0.12, alpha: 1.0)
            botColor = NSColor(srgbRed: 0.52, green: 0.07, blue: 0.10, alpha: 1.0)
        } else if isHovered {
            topColor = NSColor(srgbRed: 0.80, green: 0.14, blue: 0.18, alpha: 1.0)
            botColor = NSColor(srgbRed: 0.66, green: 0.10, blue: 0.14, alpha: 1.0)
        } else {
            topColor = NSColor(srgbRed: 0.75, green: 0.12, blue: 0.16, alpha: 1.0)
            botColor = NSColor(srgbRed: 0.60, green: 0.09, blue: 0.12, alpha: 1.0)
        }

        if let grad = NSGradient(starting: topColor, ending: botColor) {
            grad.draw(in: rect, angle: -90)
        }

        // Subtle Apple top specular glass rim
        NSColor.white.withAlphaComponent(0.22).setStroke()
        pill.lineWidth = 1.0
        pill.stroke()
        NSGraphicsContext.restoreGraphicsState()

        // Crisp icon + editorial serif label
        let symbol = isCompiling ? "stop.fill" : "play.fill"
        let title = (isCompiling ? L("Stop") : L("Compile")) as NSString
        let font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.white
        ]
        let tSz = title.size(withAttributes: attrs)
        let iconW: CGFloat = 9.5
        let gap: CGFloat = 5.5
        let totalW = iconW + gap + tSz.width
        let startX = (bounds.width - totalW) / 2.0

        if let base = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 9.5, weight: .bold)
                .applying(.init(paletteColors: [NSColor.white]))
            let img = base.withSymbolConfiguration(cfg) ?? base
            let sz = img.size
            img.draw(in: NSRect(x: startX, y: (bounds.height - sz.height) / 2.0, width: sz.width, height: sz.height))
        }

        title.draw(at: NSPoint(x: startX + iconW + gap, y: (bounds.height - tSz.height) / 2.0 + 0.5), withAttributes: attrs)
    }
}

final class EditorialWordmark: NSView {
    override var intrinsicContentSize: NSSize { NSSize(width: 116, height: 30) }
    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let title = "LumenTex" as NSString
        let attrs: [NSAttributedString.Key:Any] = [.font:TexTypography.systemSerif(size:18,weight:.bold),
            .foregroundColor: dark ? NSColor.white : NSColor.black, .kern: -0.45]
        let size = title.size(withAttributes: attrs)
        title.draw(at: NSPoint(x:9,y:(bounds.height-size.height)/2),withAttributes:attrs)
        NSColor(srgbRed:0.82,green:0.18,blue:0.23,alpha:1).setFill()
        NSBezierPath(ovalIn:NSRect(x:11+size.width,y:8,width:4,height:4)).fill()
    }
}
