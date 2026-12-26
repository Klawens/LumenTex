import AppKit
import LumenTexCore

public final class SettingsWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    private let texPathField = NSTextField()
    private let enginePopup = NSPopUpButton()
    private let themePopup = NSPopUpButton()
    private let editorFontPopup = NSPopUpButton()
    private let fontSizeStepper = NSStepper()
    private let fontSizeLabel = NSTextField(labelWithString: "")
    private let uiStylePopup = NSPopUpButton()
    private let uiSizeStepper = NSStepper()
    private let uiSizeLabel = NSTextField(labelWithString: "")
    private let softWrapCheck = NSButton(checkboxWithTitle: L("Soft wrap long lines"), target: nil, action: nil)
    private let compileOnSaveCheck = NSButton(checkboxWithTitle: L("Auto-compile on save and external changes"), target: nil, action: nil)
    private let spellCheckBox = NSButton(checkboxWithTitle: L("LaTeX-aware spell check (ignores commands, math & citations)"), target: nil, action: nil)
    private let quitCheck = NSButton(checkboxWithTitle: L("Quit when closing the main window"), target: nil, action: nil)
    private let toolsTable = NSTableView()
    private var toolStatuses: [TeXToolStatus] = []

    public init() {
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 610, height: 648),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        win.title = L("LumenTex Settings")
        win.isReleasedWhenClosed = false
        super.init(window: win)
        setupUI()
        loadValues()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    private func setupUI() {
        guard let contentView = window?.contentView else { return }

        // TeX Binary Path
        let pathTitle = NSTextField(labelWithString: L("Custom TeX Binary Directory (optional):"))
        pathTitle.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)

        texPathField.placeholderString = "/Library/TeX/texbin or /opt/homebrew/bin (auto-detected if empty)"
        texPathField.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        texPathField.target = self
        texPathField.action = #selector(savePathAndRescan)

        let browseBtn = NSButton(title: L("Browse..."), target: self, action: #selector(browseTeXDir))
        let rescanBtn = NSButton(title: L("Rescan"), target: self, action: #selector(savePathAndRescan))

        let pathRow = NSStackView(views: [texPathField, browseBtn, rescanBtn])
        pathRow.orientation = .horizontal
        pathRow.spacing = 6

        // Detected Toolchain table
        let statusTitle = NSTextField(labelWithString: L("Detected TeX Toolchain:"))
        statusTitle.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)

        let toolCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("tool"))
        toolCol.title = L("Tool")
        toolCol.width = 95
        let stateCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("status"))
        stateCol.title = L("Status")
        stateCol.width = 80
        let locCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("path"))
        locCol.title = L("Resolved Path")
        locCol.width = 330

        toolsTable.addTableColumn(toolCol)
        toolsTable.addTableColumn(stateCol)
        toolsTable.addTableColumn(locCol)
        toolsTable.rowHeight = 20
        toolsTable.usesAlternatingRowBackgroundColors = true
        toolsTable.dataSource = self
        toolsTable.delegate = self

        let tableScroll = NSScrollView()
        tableScroll.documentView = toolsTable
        tableScroll.hasVerticalScroller = true
        tableScroll.borderType = .bezelBorder
        tableScroll.heightAnchor.constraint(equalToConstant: 175).isActive = true

        // Default engine
        let engineLabel = NSTextField(labelWithString: L("Default Compiler Engine:"))
        engineLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
        for engine in TeXEngine.allCases {
            enginePopup.addItem(withTitle: engine.displayName)
            enginePopup.lastItem?.representedObject = engine
        }
        enginePopup.target = self
        enginePopup.action = #selector(engineChanged)

        let engineRow = NSStackView(views: [engineLabel, enginePopup])
        engineRow.orientation = .horizontal
        engineRow.spacing = 10

        // Editor Theme
        let themeLabel = NSTextField(labelWithString: L("Editor Theme:"))
        themeLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
        themePopup.removeAllItems()
        for id in EditorThemeID.allCases {
            let prefix = id == .autoSystem ? "" : "[\(id.categoryLabel)] "
            themePopup.addItem(withTitle: "\(prefix)\(id.displayName)")
            themePopup.lastItem?.representedObject = id
        }
        themePopup.target = self
        themePopup.action = #selector(themeChanged)

        let themeRow = NSStackView(views: [themeLabel, themePopup])
        themeRow.orientation = .horizontal
        themeRow.spacing = 10

        // Editor Font Family & Size
        let fontLabel = NSTextField(labelWithString: L("Editor Font:"))
        fontLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
        editorFontPopup.removeAllItems()
        for fam in EditorFontFamily.allCases {
            editorFontPopup.addItem(withTitle: fam.displayName)
            editorFontPopup.lastItem?.representedObject = fam
        }
        editorFontPopup.target = self
        editorFontPopup.action = #selector(editorFontChanged)

        fontSizeStepper.minValue = 10
        fontSizeStepper.maxValue = 32
        fontSizeStepper.increment = 0.5
        fontSizeStepper.target = self
        fontSizeStepper.action = #selector(fontSizeChanged)

        let fontRow = NSStackView(views: [fontLabel, editorFontPopup, fontSizeLabel, fontSizeStepper])
        fontRow.orientation = .horizontal
        fontRow.spacing = 8

        // UI Font Style & Size
        let uiFontLabel = NSTextField(labelWithString: L("Interface Font:"))
        uiFontLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
        uiStylePopup.removeAllItems()
        for st in UIFontStyle.allCases {
            uiStylePopup.addItem(withTitle: st.displayName)
            uiStylePopup.lastItem?.representedObject = st
        }
        uiStylePopup.target = self
        uiStylePopup.action = #selector(uiStyleChanged)

        uiSizeStepper.minValue = 10.5
        uiSizeStepper.maxValue = 18
        uiSizeStepper.increment = 0.5
        uiSizeStepper.target = self
        uiSizeStepper.action = #selector(uiSizeChanged)

        let uiFontRow = NSStackView(views: [uiFontLabel, uiStylePopup, uiSizeLabel, uiSizeStepper])
        uiFontRow.orientation = .horizontal
        uiFontRow.spacing = 8

        quitCheck.target = self
        quitCheck.action = #selector(quitChanged)
        softWrapCheck.target = self
        softWrapCheck.action = #selector(softWrapChanged)

        compileOnSaveCheck.target = self
        compileOnSaveCheck.action = #selector(compileOnSaveChanged)

        spellCheckBox.target = self
        spellCheckBox.action = #selector(spellCheckChanged)

        let shadowNote = NSTextField(wrappingLabelWithString: L("Shadow Build Mode is always active: projects in iCloud Drive (com~apple~CloudDocs) and Google Drive are compiled cleanly in a local ASCII cache folder, copying only the resulting PDF back to your project folder."))
        shadowNote.font = NSFont.systemFont(ofSize: 11.5)
        shadowNote.textColor = .secondaryLabelColor

        let stack = NSStackView(views: [
            pathTitle,
            pathRow,
            statusTitle,
            tableScroll,
            engineRow,
            themeRow,
            fontRow,
            uiFontRow,
            softWrapCheck,
            compileOnSaveCheck,
            spellCheckBox,
            quitCheck,
            shadowNote
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 18),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -16),
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            pathRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            tableScroll.widthAnchor.constraint(equalTo: stack.widthAnchor),
            shadowNote.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
    }

    public func loadValues() {
        let s = AppSettings.shared
        texPathField.stringValue = s.customTeXBinPath
        if let idx = TeXEngine.allCases.firstIndex(of: s.defaultEngine) {
            enginePopup.selectItem(at: idx)
        }
        if let idx = EditorThemeID.allCases.firstIndex(of: s.editorThemeID) {
            themePopup.selectItem(at: idx)
        }
        if let idx = EditorFontFamily.allCases.firstIndex(of: s.editorFontFamily) {
            editorFontPopup.selectItem(at: idx)
        }
        fontSizeStepper.doubleValue = Double(s.editorFontSize)
        fontSizeLabel.stringValue = String(format: "%.1f pt", Double(s.editorFontSize))
        if let idx = UIFontStyle.allCases.firstIndex(of: s.uiFontStyle) {
            uiStylePopup.selectItem(at: idx)
        }
        uiSizeStepper.doubleValue = Double(s.uiFontSize)
        uiSizeLabel.stringValue = String(format: "%.1f pt", Double(s.uiFontSize))
        quitCheck.state = UserDefaults.standard.bool(forKey: "quitOnClose") ? .on : .off
        softWrapCheck.state = s.softWrap ? .on : .off
        compileOnSaveCheck.state = s.compileOnSave ? .on : .off
        spellCheckBox.state = s.spellCheckEnabled ? .on : .off
        rescanToolchain()
    }

    private func rescanToolchain() {
        toolStatuses = TeXEnvironment.shared.inspectToolchain(customPath: texPathField.stringValue)
        toolsTable.reloadData()
    }

    @objc private func browseTeXDir() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.prompt = L("Select TeX Bin Directory")
        if panel.runModal() == .OK, let url = panel.url {
            texPathField.stringValue = url.path
            savePathAndRescan()
        }
    }

    @objc private func savePathAndRescan() {
        AppSettings.shared.customTeXBinPath = texPathField.stringValue
        rescanToolchain()
    }

    @objc private func engineChanged() {
        if let engine = enginePopup.selectedItem?.representedObject as? TeXEngine {
            AppSettings.shared.defaultEngine = engine
        }
    }

    @objc private func themeChanged() {
        if let id = themePopup.selectedItem?.representedObject as? EditorThemeID {
            AppSettings.shared.editorThemeID = id
        }
    }

    @objc private func editorFontChanged() {
        if let fam = editorFontPopup.selectedItem?.representedObject as? EditorFontFamily {
            AppSettings.shared.editorFontFamily = fam
        }
    }

    @objc private func fontSizeChanged() {
        let sz = CGFloat(fontSizeStepper.doubleValue)
        AppSettings.shared.editorFontSize = sz
        fontSizeLabel.stringValue = String(format: "%.1f pt", Double(sz))
    }

    @objc private func uiStyleChanged() {
        if let st = uiStylePopup.selectedItem?.representedObject as? UIFontStyle {
            AppSettings.shared.uiFontStyle = st
        }
    }

    @objc private func uiSizeChanged() {
        let sz = CGFloat(uiSizeStepper.doubleValue)
        AppSettings.shared.uiFontSize = sz
        uiSizeLabel.stringValue = String(format: "%.1f pt", Double(sz))
    }

    @objc private func quitChanged() {
        UserDefaults.standard.set(quitCheck.state == .on, forKey: "quitOnClose")
    }

    @objc private func softWrapChanged() {
        AppSettings.shared.softWrap = (softWrapCheck.state == .on)
    }

    @objc private func compileOnSaveChanged() {
        AppSettings.shared.compileOnSave = (compileOnSaveCheck.state == .on)
    }

    @objc private func spellCheckChanged() {
        AppSettings.shared.spellCheckEnabled = (spellCheckBox.state == .on)
    }

    // MARK: - NSTableViewDataSource & Delegate

    public func numberOfRows(in tableView: NSTableView) -> Int {
        toolStatuses.count
    }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let item = toolStatuses[row]
        let id = tableColumn?.identifier.rawValue ?? ""
        let label = NSTextField(labelWithString: "")
        label.lineBreakMode = .byTruncatingMiddle

        switch id {
        case "tool":
            label.stringValue = item.name
            label.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold)
        case "status":
            if item.isAvailable {
                label.stringValue = L("● Found")
                label.textColor = .systemGreen
            } else if item.name == "synctex" {
                label.stringValue = L("● Built-in")
                label.textColor = .systemBlue
            } else if item.name == "tectonic" {
                label.stringValue = L("○ Optional")
                label.textColor = .secondaryLabelColor
            } else {
                label.stringValue = L("○ Missing")
                label.textColor = .secondaryLabelColor
            }
            label.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        default:
            if let p = item.path {
                label.stringValue = p
                label.textColor = .labelColor
            } else if item.name == "synctex" {
                label.stringValue = L("Using LumenTex built-in SyncTeX (optional CLI: tlmgr install synctex)")
                label.textColor = .secondaryLabelColor
            } else if item.name == "tectonic" {
                label.stringValue = L("Optional alternative engine (not needed with TeX Live)")
                label.textColor = .tertiaryLabelColor
            } else {
                label.stringValue = L("Not found in search paths")
                label.textColor = .tertiaryLabelColor
            }
            label.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        }
        return label
    }
}
