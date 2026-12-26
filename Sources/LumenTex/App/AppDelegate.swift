import AppKit
import LumenTexCore

public final class AppDelegate: NSObject, NSApplicationDelegate {
    private var mainWindowController: MainWindowController!
    private var settingsWindowController: SettingsWindowController?
    private var recentProjectsMenu: NSMenu!
    private var themeSubmenu: NSMenu!

    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)

        mainWindowController = MainWindowController()
        mainWindowController.onOpenSettings = { [weak self] in
            self?.showSettings()
        }

        setupMainMenu()
        mainWindowController.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)

        // Open CLI argument folder/file if provided, else restore last recent project if still present
        let args = Array(CommandLine.arguments.dropFirst()).filter { !$0.hasPrefix("-") }
        if let firstPath = args.first {
            let url = URL(fileURLWithPath: (firstPath as NSString).expandingTildeInPath)
            mainWindowController.openProjectOrFile(at: url)
        } else if let last = AppSettings.shared.recentProjectPaths.first,
                  FileManager.default.fileExists(atPath: last) {
            mainWindowController.openProjectFolder(URL(fileURLWithPath: last))
        }
        rebuildRecentProjectsMenu()
    }

    public func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard mainWindowController?.confirmLeavingProject() != false else { return .terminateCancel }
        mainWindowController?.finishManuscriptHistory()
        return .terminateNow
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    public func application(_ application: NSApplication, open urls: [URL]) {
        if let first = urls.first {
            mainWindowController.openProjectOrFile(at: first)
            rebuildRecentProjectsMenu()
        }
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        // 1. App Menu
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "LumenTex")
        appMenu.addItem(withTitle: "About LumenTex", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "Settings...", action: #selector(showSettings), keyEquivalent: ",")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "Hide LumenTex", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "Quit LumenTex", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // 2. File Menu
        let fileMenuItem = NSMenuItem()
        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(withTitle: "New File...", action: #selector(newFile), keyEquivalent: "n")
        fileMenu.addItem(withTitle: "Open Project Folder or File...", action: #selector(openProject), keyEquivalent: "o")

        let recentItem = NSMenuItem(title: "Open Recent Project", action: nil, keyEquivalent: "")
        recentProjectsMenu = NSMenu(title: "Open Recent Project")
        recentItem.submenu = recentProjectsMenu
        fileMenu.addItem(recentItem)

        fileMenu.addItem(NSMenuItem.separator())
        fileMenu.addItem(withTitle: "Save", action: #selector(saveFile), keyEquivalent: "s")
        let saveAs = fileMenu.addItem(withTitle: "Save As...", action: #selector(saveFileAs), keyEquivalent: "S")
        saveAs.keyEquivalentModifierMask = [.command, .shift]
        let saveAll = fileMenu.addItem(withTitle: "Save All", action: #selector(saveAllFiles), keyEquivalent: "s")
        saveAll.keyEquivalentModifierMask = [.command, .option]
        fileMenu.addItem(NSMenuItem.separator())
        fileMenu.addItem(withTitle: "Close Tab", action: #selector(closeActiveTab), keyEquivalent: "w")
        fileMenuItem.submenu = fileMenu
        mainMenu.addItem(fileMenuItem)

        // 3. Edit Menu
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(withTitle: "Toggle Comment", action: #selector(toggleComment), keyEquivalent: "/")
        editMenu.addItem(withTitle: "Indent", action: #selector(indentLines), keyEquivalent: "]")
        editMenu.addItem(withTitle: "Outdent", action: #selector(outdentLines), keyEquivalent: "[")
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(withTitle: "Go to Line...", action: #selector(goToLine), keyEquivalent: "l")
        let acItem = editMenu.addItem(withTitle: "Show Autocomplete", action: #selector(triggerAutocomplete), keyEquivalent: " ")
        acItem.keyEquivalentModifierMask = [.control]
        editMenu.addItem(NSMenuItem.separator())
        let spellItem = editMenu.addItem(withTitle: "Toggle LaTeX-Aware Spell Check", action: #selector(toggleSpellCheck), keyEquivalent: "")
        spellItem.state = AppSettings.shared.spellCheckEnabled ? .on : .off
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        // 3b. Insert Menu (Symbols, Snippets, Equation Preview)
        let insertMenuItem = NSMenuItem()
        let insertMenu = NSMenu(title: "Insert")
        let symItem = insertMenu.addItem(withTitle: "Symbols & Snippets Picker...", action: #selector(toggleSymbolPicker), keyEquivalent: "i")
        symItem.keyEquivalentModifierMask = [.command, .option]
        let eqItem = insertMenu.addItem(withTitle: "Preview Equation at Cursor", action: #selector(previewEquationAtCaret), keyEquivalent: "p")
        eqItem.keyEquivalentModifierMask = [.command, .option]
        insertMenuItem.submenu = insertMenu
        mainMenu.addItem(insertMenuItem)

        // 4. Find Menu (Left Editor & Right PDF)
        let findMenuItem = NSMenuItem()
        let findMenu = NSMenu(title: "Find")
        findMenu.addItem(withTitle: "Find in Active Pane (Editor / PDF)", action: #selector(findInActivePane), keyEquivalent: "f")
        let findReplace = findMenu.addItem(withTitle: "Find & Replace in Source...", action: #selector(findAndReplace), keyEquivalent: "f")
        findReplace.keyEquivalentModifierMask = [.command, .option]
        let findPDF = findMenu.addItem(withTitle: "Find in PDF...", action: #selector(findInPDF), keyEquivalent: "F")
        findPDF.keyEquivalentModifierMask = [.command, .shift]
        findMenu.addItem(NSMenuItem.separator())
        findMenu.addItem(withTitle: "Find Next", action: #selector(findNext), keyEquivalent: "g")
        let findPrev = findMenu.addItem(withTitle: "Find Previous", action: #selector(findPrevious), keyEquivalent: "G")
        findPrev.keyEquivalentModifierMask = [.command, .shift]
        findMenuItem.submenu = findMenu
        mainMenu.addItem(findMenuItem)

        // 5. Build Menu
        let buildMenuItem = NSMenuItem()
        let buildMenu = NSMenu(title: "Build")
        buildMenu.addItem(withTitle: "Compile / Stop", action: #selector(compileOrStop), keyEquivalent: "b")
        buildMenu.addItem(withTitle: "Preview Failed Build PDF", action: #selector(previewFailure), keyEquivalent: "")
        let cleanRebuild = buildMenu.addItem(withTitle: "Clean & Recompile", action: #selector(cleanAndRecompile), keyEquivalent: "b")
        cleanRebuild.keyEquivalentModifierMask = [.command, .option]
        buildMenu.addItem(withTitle: "Jump to PDF (SyncTeX)", action: #selector(forwardSync), keyEquivalent: "j")
        buildMenu.addItem(NSMenuItem.separator())
        let logItem = buildMenu.addItem(withTitle: "Toggle Build Issues & Log", action: #selector(toggleLogDrawer), keyEquivalent: "Y")
        logItem.keyEquivalentModifierMask = [.command, .shift]
        let cleanItem = buildMenu.addItem(withTitle: "Clean Residual Build Files (.aux, .log, .latexmk...)", action: #selector(cleanBuildCache), keyEquivalent: "K")
        cleanItem.keyEquivalentModifierMask = [.command, .shift]
        buildMenuItem.submenu = buildMenu
        mainMenu.addItem(buildMenuItem)

        let manuscriptItem = NSMenuItem()
        let manuscript = NSMenu(title: "Manuscript")
        manuscript.addItem(withTitle: "Ask Codex…", action: #selector(askCodex), keyEquivalent: "k").target = self
        manuscript.addItem(withTitle: "Connect Codex Conversation…", action: #selector(connectCodex), keyEquivalent: "").target = self
        manuscript.addItem(.separator())
        for (index, page) in ManuscriptPage.allCases.enumerated() {
            let item = manuscript.addItem(withTitle: page.rawValue + "…", action: #selector(showManuscript(_:)), keyEquivalent: index == 0 ? "r" : "")
            if index == 0 { item.keyEquivalentModifierMask = [.command, .option] }
            item.tag = index
            item.target = self
        }
        manuscriptItem.submenu = manuscript
        mainMenu.addItem(manuscriptItem)

        // 6. View Menu
        let viewMenuItem = NSMenuItem()
        let viewMenu = NSMenu(title: "View")
        let sidebarItem = viewMenu.addItem(withTitle: "Toggle Sidebar", action: #selector(toggleSidebar), keyEquivalent: "L")
        sidebarItem.keyEquivalentModifierMask = [.command, .shift]
        viewMenu.addItem(withTitle: "Reset Left/Right Split (50/50)", action: #selector(resetSplit), keyEquivalent: "")
        viewMenu.addItem(NSMenuItem.separator())

        let themeMenuItem = NSMenuItem(title: "Editor Theme", action: nil, keyEquivalent: "")
        themeSubmenu = NSMenu(title: "Editor Theme")
        func addMenuTheme(_ id: EditorThemeID) {
            let item = NSMenuItem(title: id.displayName, action: #selector(selectTheme(_:)), keyEquivalent: "")
            item.representedObject = id
            themeSubmenu.addItem(item)
        }
        addMenuTheme(.autoSystem)
        themeSubmenu.addItem(NSMenuItem.separator())
        let lHdr = NSMenuItem(title: "Light Themes", action: nil, keyEquivalent: "")
        lHdr.isEnabled = false
        themeSubmenu.addItem(lHdr)
        for id in EditorThemeID.lightThemes { addMenuTheme(id) }
        themeSubmenu.addItem(NSMenuItem.separator())
        let dHdr = NSMenuItem(title: "Dark Themes", action: nil, keyEquivalent: "")
        dHdr.isEnabled = false
        themeSubmenu.addItem(dHdr)
        for id in EditorThemeID.darkThemes { addMenuTheme(id) }
        themeMenuItem.submenu = themeSubmenu
        viewMenu.addItem(themeMenuItem)
        syncThemeMenuCheckmarks()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(syncThemeMenuCheckmarks),
            name: AppSettings.didChangeNotification,
            object: nil
        )

        viewMenu.addItem(NSMenuItem.separator())
        let foldToggle = viewMenu.addItem(withTitle: "Toggle Fold at Cursor", action: #selector(toggleFoldAtLine), keyEquivalent: "[")
        foldToggle.keyEquivalentModifierMask = [.command, .option]
        viewMenu.addItem(withTitle: "Fold All Blocks", action: #selector(foldAllBlocks), keyEquivalent: "")
        viewMenu.addItem(withTitle: "Unfold All Blocks", action: #selector(unfoldAllBlocks), keyEquivalent: "")
        viewMenu.addItem(NSMenuItem.separator())
        viewMenu.addItem(withTitle: "Zoom In", action: #selector(zoomIn), keyEquivalent: "+")
        viewMenu.addItem(withTitle: "Zoom Out", action: #selector(zoomOut), keyEquivalent: "-")
        viewMenu.addItem(withTitle: "Reset Zoom / Fit Width", action: #selector(zoomReset), keyEquivalent: "0")
        viewMenuItem.submenu = viewMenu
        mainMenu.addItem(viewMenuItem)

        // 7. Window Menu
        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = windowMenu
    }

    private func rebuildRecentProjectsMenu() {
        recentProjectsMenu.removeAllItems()
        let recents = AppSettings.shared.recentProjectPaths
        if recents.isEmpty {
            let empty = NSMenuItem(title: "No Recent Projects", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            recentProjectsMenu.addItem(empty)
            return
        }
        for path in recents {
            let item = NSMenuItem(title: (path as NSString).abbreviatingWithTildeInPath, action: #selector(openRecentProject(_:)), keyEquivalent: "")
            item.representedObject = path
            recentProjectsMenu.addItem(item)
        }
    }

    @objc private func openRecentProject(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        mainWindowController.openProjectFolder(URL(fileURLWithPath: path))
        rebuildRecentProjectsMenu()
    }

    @objc private func askCodex() { mainWindowController.askCodex() }
    @objc private func connectCodex() { mainWindowController.askCodex(connect: true) }

    @objc private func showManuscript(_ item: NSMenuItem) {
        mainWindowController.showManuscript(ManuscriptPage.allCases[item.tag])
    }

    @objc private func showSettings() {
        if settingsWindowController == nil {
            settingsWindowController = SettingsWindowController()
        }
        settingsWindowController?.loadValues()
        settingsWindowController?.showWindow(nil)
        settingsWindowController?.window?.center()
        settingsWindowController?.window?.makeKeyAndOrderFront(nil)
    }

    @objc private func newFile() {
        guard let root = mainWindowController.projectRootURL else {
            mainWindowController.openProjectDialog()
            return
        }
        mainWindowController.editorVC.createNewUntitledFile(in: root)
    }

    @objc private func openProject() {
        mainWindowController.openProjectDialog()
    }

    @objc private func saveFile() {
        mainWindowController.editorVC.saveActiveDocument()
    }

    @objc private func saveFileAs() {
        mainWindowController.editorVC.saveActiveDocumentAs()
    }

    @objc private func saveAllFiles() {
        mainWindowController.editorVC.saveAllDirtyDocuments()
    }

    @objc private func closeActiveTab() {
        if let key = NSApp.keyWindow, key !== mainWindowController.window {
            key.performClose(nil)
            return
        }
        mainWindowController.editorVC.closeActiveTab()
    }

    @objc private func toggleComment() {
        mainWindowController.editorVC.textView.toggleCommentSelection()
    }

    @objc private func indentLines() {
        mainWindowController.editorVC.textView.indentSelectedLines()
    }

    @objc private func outdentLines() {
        mainWindowController.editorVC.textView.outdentSelectedLines()
    }

    @objc private func goToLine() {
        mainWindowController.editorVC.promptGoToLine()
    }

    @objc private func triggerAutocomplete() {
        mainWindowController.triggerAutocomplete()
    }

    @objc private func toggleSpellCheck(_ sender: NSMenuItem) {
        let next = !AppSettings.shared.spellCheckEnabled
        AppSettings.shared.spellCheckEnabled = next
        sender.state = next ? .on : .off
    }

    @objc private func toggleSymbolPicker() {
        mainWindowController.toggleSymbolPicker()
    }

    @objc private func previewEquationAtCaret() {
        mainWindowController.previewEquationAtCaret()
    }

    @objc private func toggleFoldAtLine() {
        mainWindowController.editorVC.toggleFoldAtCurrentLine()
    }

    @objc private func foldAllBlocks() {
        mainWindowController.editorVC.textView.foldAll()
    }

    @objc private func unfoldAllBlocks() {
        mainWindowController.editorVC.textView.unfoldAll()
    }

    @objc private func findInActivePane() {
        mainWindowController.performContextAwareFind()
    }

    @objc private func findAndReplace() {
        mainWindowController.performFindAndReplace()
    }

    @objc private func findInPDF() {
        mainWindowController.performFindInPDF()
    }

    @objc private func findNext() {
        mainWindowController.performContextAwareFindNext()
    }

    @objc private func findPrevious() {
        mainWindowController.performContextAwareFindPrevious()
    }

    @objc private func previewFailure() { mainWindowController.previewFailure() }

    @objc private func compileOrStop() {
        mainWindowController.compileOrStop()
    }

    @objc private func cleanAndRecompile() {
        mainWindowController.cleanAndRecompile()
    }

    @objc private func forwardSync() {
        mainWindowController.triggerForwardSync()
    }

    @objc private func selectTheme(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? EditorThemeID else { return }
        AppSettings.shared.editorThemeID = id
    }

    @objc private func syncThemeMenuCheckmarks() {
        let current = AppSettings.shared.editorThemeID
        for item in themeSubmenu?.items ?? [] {
            if let id = item.representedObject as? EditorThemeID {
                item.state = (id == current) ? .on : .off
            }
        }
    }

    @objc private func toggleLogDrawer() {
        mainWindowController.toggleLogDrawer()
    }

    @objc private func cleanBuildCache() {
        mainWindowController.cleanBuildCache()
    }

    @objc private func toggleSidebar() {
        mainWindowController.toggleSidebar()
    }

    @objc private func resetSplit() {
        mainWindowController.resetSplitRatio()
    }

    @objc private func zoomIn() {
        mainWindowController.zoomInActivePane()
    }

    @objc private func zoomOut() {
        mainWindowController.zoomOutActivePane()
    }

    @objc private func zoomReset() {
        mainWindowController.zoomResetActivePane()
    }
}
