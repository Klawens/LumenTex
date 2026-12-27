import AppKit
import LumenTexCore

public final class CodeTextView: NSTextView, NSLayoutManagerDelegate {
    public var fileKind: FileKind = .latex
    public var theme: EditorTheme = EditorTheme.theme(for: .paperLight) {
        didSet { applyThemeChrome() }
    }

    public var onRequestCodex: (() -> Void)?
    public var onRequestForwardSync: ((Int) -> Void)?
    public var onRequestAutocomplete: (() -> Void)?
    public var onDismissAutocomplete: (() -> Void)?
    public var onMoveAutocompleteSelection: ((Int) -> Bool)?
    public var onCommitAutocomplete: (() -> Bool)?
    public var onHoverMathSpan: ((MathSpan?, NSRect) -> Void)?
    public var onFoldStateChanged: (() -> Void)?
    public var onSpellWordChanged: (() -> Void)?

    // Code folding state (zero-mutation via NSLayoutManagerDelegate .null glyphs!)
    public private(set) var foldRegionsByStartLine: [Int: FoldRegion] = [:]
    public private(set) var foldedStartLines: Set<Int> = []
    private var foldedBadgeHitRects: [(startLine: Int, rect: NSRect)] = []

    // Bracket match temporary highlight ranges
    private var highlightedBracketRanges: [NSRange] = []

    // Spell-check misspelled ranges for context menu suggestions
    public var misspelledRanges: [NSRange] = []
    private var spellTag: Int = NSSpellChecker.uniqueSpellDocumentTag()

    // Hover math preview state
    private var trackingArea: NSTrackingArea?
    private var hoverTimer: Timer?
    private var dismissTimer: Timer?
    var isOverPreviewCard: ((NSPoint) -> Bool)?
    var isOverPreviewAnchor: ((NSPoint) -> Bool)?
    var onDismissPreview: (() -> Void)?
    private var lastHoveredMathSpan: MathSpan?
    private var lastReference: ReferenceHit?
    private var pendingReference: ReferenceHit?
    var onHoverReference: ((ReferenceHit, NSRect) -> Void)?

    public override init(frame frameRect: NSRect, textContainer container: NSTextContainer?) {
        super.init(frame: frameRect, textContainer: container)
        configureDefaults()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        configureDefaults()
    }

    deinit {
        hoverTimer?.invalidate()
        dismissTimer?.invalidate()
        NSSpellChecker.shared.closeSpellDocument(withTag: spellTag)
    }

    private func configureDefaults() {
        isRichText = false
        importsGraphics = false
        allowsUndo = true
        usesFindBar = false
        usesFindPanel = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false
        smartInsertDeleteEnabled = false
        textContainerInset = NSSize(width: 15, height: 15)
        layoutManager?.delegate = self
        applyThemeChrome()
    }

    public var spellDocumentTag: Int { spellTag }

    public func applyThemeChrome() {
        drawsBackground = true
        backgroundColor = theme.background
        textColor = theme.text
        insertionPointColor = theme.caret
        selectedTextAttributes = [
            .backgroundColor: theme.selection
        ]
        let para = NSMutableParagraphStyle()
        para.lineHeightMultiple = 1.24
        defaultParagraphStyle = para
        typingAttributes = [
            .font: font ?? TexTypography.editorFont(),
            .foregroundColor: theme.text,
            .paragraphStyle: para
        ]
        needsDisplay = true
    }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    // MARK: - Code Folding (NSLayoutManagerDelegate)

    public func updateFoldRegions(_ regions: [FoldRegion]) {
        var map: [Int: FoldRegion] = [:]
        for r in regions { map[r.startLine] = r }
        foldRegionsByStartLine = map
        // Drop any folded line that no longer has a valid region
        let validFolded = foldedStartLines.filter { map[$0] != nil }
        if validFolded != foldedStartLines {
            foldedStartLines = validFolded
            reapplyFoldLayout()
        }
    }

    public func toggleFold(atStartLine line: Int) {
        guard foldRegionsByStartLine[line] != nil else { return }
        if foldedStartLines.contains(line) {
            foldedStartLines.remove(line)
        } else {
            foldedStartLines.insert(line)
        }
        reapplyFoldLayout()
        onFoldStateChanged?()
    }

    public func foldAll() {
        foldedStartLines = Set(foldRegionsByStartLine.keys)
        reapplyFoldLayout()
        onFoldStateChanged?()
    }

    public func unfoldAll() {
        guard !foldedStartLines.isEmpty else { return }
        foldedStartLines.removeAll()
        reapplyFoldLayout()
        onFoldStateChanged?()
    }

    public func unfoldIfNeeded(containingLine line: Int) {
        var changed = false
        for start in Array(foldedStartLines) {
            if let reg = foldRegionsByStartLine[start], line >= reg.startLine && line <= reg.endLine {
                foldedStartLines.remove(start)
                changed = true
            }
        }
        if changed {
            reapplyFoldLayout()
            onFoldStateChanged?()
        }
    }

    private func reapplyFoldLayout() {
        guard let lm = layoutManager, let storage = textStorage else { return }
        let full = NSRange(location: 0, length: storage.length)
        guard full.length > 0 else { return }
        lm.invalidateGlyphs(forCharacterRange: full, changeInLength: 0, actualCharacterRange: nil)
        lm.invalidateLayout(forCharacterRange: full, actualCharacterRange: nil)
        needsDisplay = true
    }

    public func layoutManager(
        _ layoutManager: NSLayoutManager,
        shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>,
        properties props: UnsafePointer<NSLayoutManager.GlyphProperty>,
        characterIndexes charIndexes: UnsafePointer<Int>,
        font aFont: NSFont,
        forGlyphRange glyphRange: NSRange
    ) -> Int {
        guard !foldedStartLines.isEmpty else { return 0 }

        var activeRanges: [NSRange] = []
        for start in foldedStartLines {
            if let reg = foldRegionsByStartLine[start] {
                activeRanges.append(reg.hiddenCharRange)
            }
        }
        guard !activeRanges.isEmpty else { return 0 }

        let count = glyphRange.length
        var modified = false
        var mutableProps = Array(UnsafeBufferPointer(start: props, count: count))

        for i in 0..<count {
            let charIdx = charIndexes[i]
            for r in activeRanges {
                if charIdx >= r.location && charIdx < NSMaxRange(r) {
                    mutableProps[i] = .null
                    modified = true
                    break
                }
            }
        }

        if modified {
            mutableProps.withUnsafeBufferPointer { buf in
                layoutManager.setGlyphs(glyphs, properties: buf.baseAddress!, characterIndexes: charIndexes, font: aFont, forGlyphRange: glyphRange)
            }
            return count
        }
        return 0
    }

    // MARK: - Background, Active Line, Fold Badges

    public override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)

        guard let lm = layoutManager else { return }
        let sel = selectedRange()
        if sel.length == 0 {
            let ns = string as NSString
            let loc = min(sel.location, ns.length)
            var lineRect: NSRect
            if ns.length == 0 || (loc == ns.length && ns.length > 0 && ns.character(at: ns.length - 1) == 10) {
                lineRect = lm.extraLineFragmentRect
            } else {
                let safeLoc = min(loc, max(0, ns.length - 1))
                let glyphIdx = lm.glyphIndexForCharacter(at: safeLoc)
                if glyphIdx < lm.numberOfGlyphs {
                    lineRect = lm.lineFragmentRect(forGlyphAt: glyphIdx, effectiveRange: nil)
                } else {
                    lineRect = .zero
                }
            }
            if lineRect.height > 0 {
                let origin = textContainerOrigin
                let highlight = NSRect(
                    x: 0,
                    y: lineRect.origin.y + origin.y,
                    width: bounds.width,
                    height: lineRect.height
                )
                theme.activeLine.setFill()
                highlight.fill()
            }
        }
    }

    public override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        drawFoldedBadges(in: dirtyRect)
    }

    private func drawFoldedBadges(in dirtyRect: NSRect) {
        foldedBadgeHitRects.removeAll()
        guard !foldedStartLines.isEmpty,
              let lm = layoutManager,
              let tc = textContainer else { return }

        let origin = textContainerOrigin
        let ns = string as NSString
        let badgeFont = NSFont.systemFont(ofSize: max(10, (font?.pointSize ?? 13) - 2.5), weight: .medium)

        for startLine in foldedStartLines.sorted() {
            guard let reg = foldRegionsByStartLine[startLine] else { continue }
            let anchorChar = max(0, min(reg.hiddenCharRange.location - 1, ns.length - 1))
            let glyphIdx = lm.glyphIndexForCharacter(at: anchorChar)
            guard glyphIdx < lm.numberOfGlyphs else { continue }

            let usedRect = lm.lineFragmentUsedRect(forGlyphAt: glyphIdx, effectiveRange: nil)
            let badgeText = " ⋯ \(reg.foldedLineCount) lines " as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: badgeFont,
                .foregroundColor: theme.keyword
            ]
            let textSize = badgeText.size(withAttributes: attrs)
            let badgeRect = NSRect(
                x: usedRect.maxX + origin.x + 8,
                y: usedRect.minY + origin.y + (usedRect.height - textSize.height) / 2.0 - 1,
                width: textSize.width + 6,
                height: textSize.height + 2
            )
            guard badgeRect.intersects(dirtyRect) else { continue }

            let pill = NSBezierPath(roundedRect: badgeRect, xRadius: 4, yRadius: 4)
            theme.keyword.withAlphaComponent(0.14).setFill()
            pill.fill()
            theme.keyword.withAlphaComponent(0.35).setStroke()
            pill.lineWidth = 0.75
            pill.stroke()

            badgeText.draw(at: NSPoint(x: badgeRect.minX + 3, y: badgeRect.minY + 1), withAttributes: attrs)
            foldedBadgeHitRects.append((startLine, badgeRect))
            _ = tc
        }
    }

    // MARK: - Selection & Bracket/Environment Highlighting

    public override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting stillSelectingFlag: Bool) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelectingFlag)
        updateBracketMatchHighlights()
        needsDisplay = true
    }

    public func updateBracketMatchHighlights() {
        guard let lm = layoutManager else { return }
        let len = (string as NSString).length

        for r in highlightedBracketRanges {
            if NSMaxRange(r) <= len {
                lm.removeTemporaryAttribute(.backgroundColor, forCharacterRange: r)
            }
        }
        highlightedBracketRanges.removeAll()

        guard fileKind == .latex || fileKind == .bibtex else { return }
        let sel = selectedRange()
        guard sel.length == 0 else { return }

        if let match = LaTeXIntelligence.shared.findMatchingBracketOrEnvironment(in: string, at: sel.location) {
            let color = theme.keyword.withAlphaComponent(theme.isDark ? 0.28 : 0.20)
            for r in [match.openRange, match.closeRange] where NSMaxRange(r) <= len {
                lm.addTemporaryAttribute(.backgroundColor, value: color, forCharacterRange: r)
                highlightedBracketRanges.append(r)
            }
        }
    }

    // MARK: - Auto-Closing Brackets, Smart Enter (\begin -> \end), Autocomplete Navigation

    public override func insertText(_ insertString: Any, replacementRange: NSRange) {
        let str: String
        if let s = insertString as? String { str = s }
        else if let a = insertString as? NSAttributedString { str = a.string }
        else {
            super.insertText(insertString, replacementRange: replacementRange)
            return
        }

        if fileKind == .latex, str.count == 1, selectedRange().length == 0, !hasMarkedText(),
           replacementRange.location == NSNotFound || replacementRange == selectedRange() {
            let sel = selectedRange()
            let ns = string as NSString
            let nextChar: String? = sel.location < ns.length
                ? ns.substring(with: NSRange(location: sel.location, length: 1))
                : nil

            // Skip over already-present closing delimiter
            if (str == "}" || str == "]" || str == ")" || str == "$"), nextChar == str {
                setSelectedRange(NSRange(location: sel.location + 1, length: 0))
                onDismissAutocomplete?()
                return
            }

            // Auto-close opening delimiter (avoid if escaped like \{)
            let isEscaped = sel.location > 0 && ns.character(at: sel.location - 1) == 92
            if !isEscaped {
                let closingMap: [String: String] = ["{": "}", "[": "]", "(": ")", "$": "$"]
                if let closing = closingMap[str] {
                    // For `$`, don't auto-close if immediately preceded by `$` (let user type `$$`)
                    let prevIsDollar = (str == "$" && sel.location > 0 && ns.character(at: sel.location - 1) == 36)
                    if !prevIsDollar {
                        let pair = str + closing
                        if shouldChangeText(in: sel, replacementString: pair) {
                            replaceCharacters(in: sel, with: pair)
                            didChangeText()
                            setSelectedRange(NSRange(location: sel.location + 1, length: 0))
                            if str == "{" {
                                onRequestAutocomplete?()
                            }
                            return
                        }
                    }
                }
            }
        }

        super.insertText(insertString, replacementRange: replacementRange)

        // Trigger context-aware autocomplete while typing LaTeX commands/keys
        if fileKind == .latex {
            let triggers = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "\\_-:/.*"))
            if str.rangeOfCharacter(from: triggers) != nil {
                onRequestAutocomplete?()
            } else {
                onDismissAutocomplete?()
            }
        }
    }

    public override func deleteBackward(_ sender: Any?) {
        // Delete empty auto-closed pair cleanly: {} [] () $$
        let sel = selectedRange()
        let ns = string as NSString
        if fileKind == .latex && sel.length == 0 && sel.location > 0 && sel.location < ns.length {
            let pair = ns.substring(with: NSRange(location: sel.location - 1, length: 2))
            if pair == "{}" || pair == "[]" || pair == "()" || pair == "$$" {
                let range = NSRange(location: sel.location - 1, length: 2)
                if shouldChangeText(in: range, replacementString: "") {
                    replaceCharacters(in: range, with: "")
                    didChangeText()
                    onDismissAutocomplete?()
                    return
                }
            }
        }
        super.deleteBackward(sender)
        if fileKind == .latex {
            onRequestAutocomplete?()
        }
    }

    public override func insertNewline(_ sender: Any?) {
        // If autocomplete popover is open, Enter commits the selected suggestion!
        if onCommitAutocomplete?() == true {
            return
        }

        let ns = string as NSString
        let sel = selectedRange()
        let lineRange = ns.lineRange(for: NSRange(location: sel.location, length: 0))
        let lineText = ns.substring(with: lineRange)
        let indent = String(lineText.prefix { $0 == " " || $0 == "\t" })

        // Auto-insert \end{env} when pressing Enter right after \begin{env} (if unclosed)
        if fileKind == .latex && sel.length == 0 {
            let beforeCaret = ns.substring(with: NSRange(location: lineRange.location, length: sel.location - lineRange.location))
                .trimmingCharacters(in: .whitespaces)
            if let regex = try? NSRegularExpression(pattern: #"\\begin\{([a-zA-Z0-9_\*]+)\}(?:\[[^\]]*\])?$"#),
               let m = regex.firstMatch(in: beforeCaret, range: NSRange(location: 0, length: (beforeCaret as NSString).length)) {
                let envName = (beforeCaret as NSString).substring(with: m.range(at: 1))
                if envName != "document" && needsClosingEnd(for: envName, in: string) {
                    let bodyIndent = indent + "  "
                    let snippet = "\n\(bodyIndent)\n\(indent)\\end{\(envName)}"
                    if shouldChangeText(in: sel, replacementString: snippet) {
                        replaceCharacters(in: sel, with: snippet)
                        didChangeText()
                        setSelectedRange(NSRange(location: sel.location + 1 + (bodyIndent as NSString).length, length: 0))
                        return
                    }
                }
            }
        }

        let insertion = "\n" + indent
        if shouldChangeText(in: sel, replacementString: insertion) {
            replaceCharacters(in: sel, with: insertion)
            didChangeText()
        }
    }

    private func needsClosingEnd(for envName: String, in source: String) -> Bool {
        let escaped = NSRegularExpression.escapedPattern(for: envName)
        let opens = (try? NSRegularExpression(pattern: #"\\begin\{\#(escaped)\}"#))?
            .numberOfMatches(in: source, range: NSRange(location: 0, length: (source as NSString).length)) ?? 0
        let closes = (try? NSRegularExpression(pattern: #"\\end\{\#(escaped)\}"#))?
            .numberOfMatches(in: source, range: NSRange(location: 0, length: (source as NSString).length)) ?? 0
        return opens > closes
    }

    public override func insertTab(_ sender: Any?) {
        if onCommitAutocomplete?() == true {
            return
        }
        let sel = selectedRange()
        if sel.length > 0 && (string as NSString).substring(with: sel).contains("\n") {
            indentSelectedLines()
        } else {
            let spaces = "  "
            if shouldChangeText(in: sel, replacementString: spaces) {
                replaceCharacters(in: sel, with: spaces)
                didChangeText()
            }
        }
    }

    public override func insertBacktab(_ sender: Any?) {
        outdentSelectedLines()
    }

    public override func moveUp(_ sender: Any?) {
        if onMoveAutocompleteSelection?(-1) == true { return }
        super.moveUp(sender)
    }

    public override func moveDown(_ sender: Any?) {
        if onMoveAutocompleteSelection?(1) == true { return }
        super.moveDown(sender)
    }

    public override func cancelOperation(_ sender: Any?) {
        onDismissAutocomplete?()
        resetEquationHover()
        onHoverMathSpan?(nil, .zero)
    }

    // MARK: - Hover Equation Preview

    func resetEquationHover() {
        hoverTimer?.invalidate()
        hoverTimer = nil
        cancelDismissal()
        lastReference = nil
        pendingReference = nil
        lastHoveredMathSpan = nil
    }

    public override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        guard fileKind == .latex else { return }

        let pt = convert(event.locationInWindow, from: nil)
        if isOverPreviewCard?(pt) == true {
            hoverTimer?.invalidate()
            cancelDismissal()
            return
        }
        let charIdx = characterIndexForInsertion(at: pt)
        let hit = ReferencePreview.hit(in: string, at: charIdx)
        // Small movements over one reference must not restart the dwell timer.
        if let hit, pendingReference == hit, hoverTimer?.isValid == true { return }
        pendingReference = nil
        hoverTimer?.invalidate()
        if let hit {
            if lastReference == hit { cancelDismissal(); return }
            dismissHover()
            pendingReference = hit
            hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
                guard let self, self.pendingReference == hit else { return }
                self.pendingReference = nil
                self.lastReference = hit
                self.onHoverReference?(hit, self.boundingRect(for: hit.range))
            }
            return
        }
        if isOverPreviewAnchor?(pt) == true ||
            lastHoveredMathSpan.map({ NSLocationInRange(charIdx, $0.range) }) == true {
            cancelDismissal()
            return
        }
        scheduleDismissal()
        // Avoid running whole-document math regexes on every mouse event.
        hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
            guard let self, let span = LaTeXIntelligence.shared.findMathSpan(in:self.string,at:charIdx) else { return }
            self.lastHoveredMathSpan = span
            self.onHoverMathSpan?(span,self.boundingRect(for:span.range))
        }
    }

    private func cancelDismissal() {
        dismissTimer?.invalidate()
        dismissTimer = nil
    }

    private func scheduleDismissal() {
        guard dismissTimer == nil, lastReference != nil || lastHoveredMathSpan != nil else { return }
        // Bridge small pointer movements between the source line and the preview.
        dismissTimer = Timer.scheduledTimer(withTimeInterval: 0.22, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.dismissTimer = nil
            self.lastReference = nil
            self.lastHoveredMathSpan = nil
            self.onHoverMathSpan?(nil, .zero)
        }
    }

    private func dismissHover() {
        let visible = lastReference != nil || lastHoveredMathSpan != nil
        resetEquationHover()
        if visible { onHoverMathSpan?(nil, .zero) }
    }

    public override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        let pt = convert(event.locationInWindow, from: nil)
        if isOverPreviewAnchor?(pt) == true || isOverPreviewCard?(pt) == true {
            cancelDismissal()
            return
        }
        hoverTimer?.invalidate()
        hoverTimer = nil
        scheduleDismissal()
    }

    public func boundingRect(for charRange: NSRange) -> NSRect {
        guard let lm = layoutManager, let tc = textContainer else {
            return NSRect(x: 20, y: 20, width: 40, height: 18)
        }
        let glyphRange = lm.glyphRange(forCharacterRange: charRange, actualCharacterRange: nil)
        var r = lm.boundingRect(forGlyphRange: glyphRange, in: tc)
        r.origin.x += textContainerOrigin.x
        r.origin.y += textContainerOrigin.y
        return r
    }

    // MARK: - Context Menu (Spell Check Suggestions!)

    public override func menu(for event: NSEvent) -> NSMenu? {
        let baseMenu = super.menu(for: event) ?? NSMenu()
        guard fileKind == .latex else { return baseMenu }

        let pt = convert(event.locationInWindow, from: nil)
        let charIdx = characterIndexForInsertion(at: pt)

        if let misspelled = misspelledRanges.first(where: { charIdx >= $0.location && charIdx <= NSMaxRange($0) }) {
            let guesses = NSSpellChecker.shared.guesses(
                forWordRange: misspelled,
                in: string,
                language: nil,
                inSpellDocumentWithTag: spellTag
            ) ?? []

            var insertAt = 0
            if guesses.isEmpty {
                let none = NSMenuItem(title: L("No Spelling Suggestions"), action: nil, keyEquivalent: "")
                none.isEnabled = false
                baseMenu.insertItem(none, at: insertAt)
                insertAt += 1
            } else {
                for guess in guesses.prefix(6) {
                    let item = NSMenuItem(title: guess, action: #selector(applySpellSuggestion(_:)), keyEquivalent: "")
                    item.target = self
                    item.representedObject = (misspelled, guess)
                    baseMenu.insertItem(item, at: insertAt)
                    insertAt += 1
                }
            }

            let word = (string as NSString).substring(with: misspelled)
            let ignoreItem = NSMenuItem(title: "Ignore \"\(word)\"", action: #selector(ignoreMisspelledWord(_:)), keyEquivalent: "")
            ignoreItem.target = self
            ignoreItem.representedObject = word
            baseMenu.insertItem(ignoreItem, at: insertAt)
            insertAt += 1

            let learnItem = NSMenuItem(title: "Learn \"\(word)\"", action: #selector(learnMisspelledWord(_:)), keyEquivalent: "")
            learnItem.target = self
            learnItem.representedObject = word
            baseMenu.insertItem(learnItem, at: insertAt)
            insertAt += 1

            baseMenu.insertItem(NSMenuItem.separator(), at: insertAt)
        }

        let codex = NSMenuItem(title: L("Ask Codex…"), action: #selector(requestCodex), keyEquivalent: "k")
        codex.target = self
        baseMenu.insertItem(.separator(), at: 0)
        baseMenu.insertItem(codex, at: 0)
        return baseMenu
    }

    @objc private func requestCodex() { onRequestCodex?() }

    @objc private func applySpellSuggestion(_ sender: NSMenuItem) {
        guard let pair = sender.representedObject as? (NSRange, String) else { return }
        if shouldChangeText(in: pair.0, replacementString: pair.1) {
            replaceCharacters(in: pair.0, with: pair.1)
            didChangeText()
            onSpellWordChanged?()
        }
    }

    @objc private func ignoreMisspelledWord(_ sender: NSMenuItem) {
        guard let word = sender.representedObject as? String else { return }
        NSSpellChecker.shared.ignoreWord(word, inSpellDocumentWithTag: spellTag)
        onSpellWordChanged?()
    }

    @objc private func learnMisspelledWord(_ sender: NSMenuItem) {
        guard let word = sender.representedObject as? String else { return }
        NSSpellChecker.shared.learnWord(word)
        onSpellWordChanged?()
    }

    // MARK: - Editing Utilities

    weak var lineGutter: LineNumberGutterView?

    public func currentLineNumber() -> Int {
        let index = lineGutter?.lines ?? SourceLineIndex(string)
        return index.row(at: selectedRange().location) + 1
    }

    public func insertSnippet(_ text: String, cursorBackOffset: Int = 0) {
        let sel = selectedRange()
        if shouldChangeText(in: sel, replacementString: text) {
            replaceCharacters(in: sel, with: text)
            didChangeText()
            let endPos = sel.location + (text as NSString).length
            setSelectedRange(NSRange(location: max(sel.location, endPos - cursorBackOffset), length: 0))
        }
    }

    public func toggleCommentSelection() {
        let commentPrefix: String
        switch fileKind {
        case .latex, .bibtex: commentPrefix = "% "
        case .python, .shell, .yaml: commentPrefix = "# "
        default: commentPrefix = "% "
        }

        let ns = string as NSString
        let sel = selectedRange()
        let fullLineRange = ns.lineRange(for: sel)
        let block = ns.substring(with: fullLineRange)
        let hasTrailingNewline = block.hasSuffix("\n")
        var lines = block.components(separatedBy: "\n")
        if hasTrailingNewline { lines.removeLast() }

        let nonEmpty = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let trimmedPrefix = commentPrefix.trimmingCharacters(in: .whitespaces)
        let allCommented = !nonEmpty.isEmpty && nonEmpty.allSatisfy {
            $0.trimmingCharacters(in: .whitespaces).hasPrefix(trimmedPrefix)
        }

        let updated = lines.map { line -> String in
            if line.trimmingCharacters(in: .whitespaces).isEmpty { return line }
            if allCommented {
                if let range = line.range(of: commentPrefix) {
                    var copy = line
                    copy.removeSubrange(range)
                    return copy
                } else if let range = line.range(of: trimmedPrefix) {
                    var copy = line
                    copy.removeSubrange(range)
                    return copy
                }
                return line
            } else {
                return commentPrefix + line
            }
        }

        let replacement = updated.joined(separator: "\n") + (hasTrailingNewline ? "\n" : "")
        if shouldChangeText(in: fullLineRange, replacementString: replacement) {
            replaceCharacters(in: fullLineRange, with: replacement)
            didChangeText()
            setSelectedRange(NSRange(location: fullLineRange.location, length: (replacement as NSString).length))
        }
    }

    public func indentSelectedLines() {
        let ns = string as NSString
        let sel = selectedRange()
        let fullLineRange = ns.lineRange(for: sel)
        let block = ns.substring(with: fullLineRange)
        let hasTrailingNewline = block.hasSuffix("\n")
        var lines = block.components(separatedBy: "\n")
        if hasTrailingNewline { lines.removeLast() }

        let updated = lines.map { "  " + $0 }
        let replacement = updated.joined(separator: "\n") + (hasTrailingNewline ? "\n" : "")
        if shouldChangeText(in: fullLineRange, replacementString: replacement) {
            replaceCharacters(in: fullLineRange, with: replacement)
            didChangeText()
            setSelectedRange(NSRange(location: fullLineRange.location, length: (replacement as NSString).length))
        }
    }

    public func outdentSelectedLines() {
        let ns = string as NSString
        let sel = selectedRange()
        let fullLineRange = ns.lineRange(for: sel)
        let block = ns.substring(with: fullLineRange)
        let hasTrailingNewline = block.hasSuffix("\n")
        var lines = block.components(separatedBy: "\n")
        if hasTrailingNewline { lines.removeLast() }

        let updated = lines.map { line -> String in
            if line.hasPrefix("  ") { return String(line.dropFirst(2)) }
            if line.hasPrefix("\t") || line.hasPrefix(" ") { return String(line.dropFirst(1)) }
            return line
        }
        let replacement = updated.joined(separator: "\n") + (hasTrailingNewline ? "\n" : "")
        if shouldChangeText(in: fullLineRange, replacementString: replacement) {
            replaceCharacters(in: fullLineRange, with: replacement)
            didChangeText()
            setSelectedRange(NSRange(location: fullLineRange.location, length: (replacement as NSString).length))
        }
    }

    public func scrollToLine(_ targetLine: Int, flash: Bool = true) {
        unfoldIfNeeded(containingLine: targetLine)
        let index = lineGutter?.lines ?? SourceLineIndex(string)
        let targetRange = index.range(row: min(max(1,targetLine),index.starts.count)-1)!
        setSelectedRange(NSRange(location: targetRange.location, length: 0))
        scrollRangeToVisible(targetRange)

        if flash, let lm = layoutManager, targetRange.length > 0 {
            let flashColor = NSColor.systemYellow.withAlphaComponent(0.45)
            lm.addTemporaryAttribute(.backgroundColor, value: flashColor, forCharacterRange: targetRange)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak lm] in
                lm?.removeTemporaryAttribute(.backgroundColor, forCharacterRange: targetRange)
            }
        }
    }

    public override func mouseDown(with event: NSEvent) {
        onDismissPreview?()
        onDismissAutocomplete?()
        let pt = convert(event.locationInWindow, from: nil)
        // Clicking an inline folded badge unfolds it
        for entry in foldedBadgeHitRects where entry.rect.contains(pt) {
            toggleFold(atStartLine: entry.startLine)
            return
        }
        if event.modifierFlags.contains(.command) {
            super.mouseDown(with: event)
            onRequestForwardSync?(currentLineNumber())
            return
        }
        super.mouseDown(with: event)
    }

    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == .command {
            if event.charactersIgnoringModifiers == "/" {
                toggleCommentSelection()
                return true
            }
            if event.charactersIgnoringModifiers == "]" {
                indentSelectedLines()
                return true
            }
            if event.charactersIgnoringModifiers == "[" {
                outdentSelectedLines()
                return true
            }
        }
        return super.performKeyEquivalent(with: event)
    }
}
