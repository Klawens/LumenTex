import AppKit
import LumenTexCore

enum UpdateInstaller {
    // Extract only the signed bundle's four regular files. Never follow paths from the archive.
    static func prepare(_ data: Data, update: Distribution.Update, in directory: URL) throws -> URL {
        guard update.verify(data) else { throw URLError(.cannotDecodeContentData) }
        let zip = directory.appendingPathComponent("update.zip")
        try data.write(to: zip, options: .withoutOverwriting)
        let app = directory.appendingPathComponent("LumenTex.app")
        let fm = FileManager.default
        for file in ["Info.plist", "MacOS/LumenTex", "Resources/AppIcon.icns", "_CodeSignature/CodeResources"] {
            let path = "Contents/" + file
            let destination = app.appendingPathComponent(path)
            try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            guard fm.createFile(atPath: destination.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
            let handle = try FileHandle(forWritingTo: destination)
            defer { try? handle.close() }
            try run("/usr/bin/unzip", ["-p", zip.path, "LumenTex.app/" + path], output: handle)
            if file == "MacOS/LumenTex" { try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: destination.path) }
        }
        let plist = try Data(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        guard let info = try PropertyListSerialization.propertyList(from: plist, format: nil) as? [String:Any],
              info["CFBundleIdentifier"] as? String == "com.lumentex.macos",
              info["CFBundleShortVersionString"] as? String == update.version,
              info["CFBundleExecutable"] as? String == "LumenTex" else { throw CocoaError(.fileReadCorruptFile) }
        try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path])
        try run("/usr/bin/lipo", ["-verify_arch", "arm64", app.appendingPathComponent("Contents/MacOS/LumenTex").path])
        return app
    }

    private static func run(_ tool: String, _ args: [String], output: FileHandle = .nullDevice) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = args
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw CocoaError(.fileReadCorruptFile) }
    }

    static func swap(_ a: URL, _ b: URL) throws {
        guard renamex_np(a.path, b.path, UInt32(RENAME_SWAP)) == 0 else { throw CocoaError(.fileWriteNoPermission) }
    }
}

final class UpdateController {
    private weak var owner: MainWindowController?
    private var timer: Timer?
    private var busy = false
    private var manual = false
    private var offered = ""
    private var pending: Distribution.Update?
    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 120
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        return URLSession(configuration: config)
    }()

    func start(owner: MainWindowController) {
        self.owner = owner
        NotificationCenter.default.addObserver(self, selector: #selector(offerPending),
                                               name: NSWindow.didBecomeKeyNotification, object: owner.window)
        timer = Timer.scheduledTimer(withTimeInterval: Distribution.interval, repeats: true) { [weak self] _ in
            self?.check(manual: false)
        }
        check(manual: false)
    }

    deinit {
        timer?.invalidate()
        session.invalidateAndCancel()
    }

    func check(manual: Bool) {
        if busy {
            if manual { self.manual = true }
            return
        }
        self.manual = manual
        busy = true
        var request = URLRequest(url: Distribution.metadata, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("LumenTex/" + Distribution.version, forHTTPHeaderField: "User-Agent")
        session.dataTask(with: request) { [weak self] data, response, error in
            let result = Result<Distribution.Update?, Error> {
                guard error == nil, let data, (response as? HTTPURLResponse)?.statusCode == 200,
                      response?.url == Distribution.metadata else { throw URLError(.badServerResponse) }
                return try Distribution.check(data)
            }
            DispatchQueue.main.async { self?.checked(result) }
        }.resume()
    }

    private func checked(_ result: Result<Distribution.Update?, Error>) {
        busy = false
        switch result {
        case .failure:
            if manual { alert(L("Could not check for updates.")) }
        case .success(nil):
            pending = nil
            if manual { alert(L("LumenTex %@ is up to date.", Distribution.version)) }
        case .success(let update?):
            guard manual || offered != update.version else { return }
            pending = update
            offerPending()
        }
    }

    @objc private func offerPending() {
        guard !busy, let item = pending, manual || owner?.window?.isKeyWindow == true else { return }
        pending = nil
        offered = item.version
        guard alert(L("LumenTex %@ is available", item.version),
                    L("Current version %@", Distribution.version),
                    item.download == nil ? L("View release") : L("Download update")) else { return }
        guard let url = item.download else { NSWorkspace.shared.open(Distribution.releases); return }
        busy = true
        session.dataTask(with: url) { [weak self] data, response, error in
            let result = Result<URL, Error> {
                guard error == nil, let data, (response as? HTTPURLResponse)?.statusCode == 200,
                      response?.url?.scheme == "https" else { throw URLError(.badServerResponse) }
                let folder = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                                         appropriateFor: Bundle.main.bundleURL, create: true)
                do { return try UpdateInstaller.prepare(data, update: item, in: folder) }
                catch { try? FileManager.default.removeItem(at: folder); throw error }
            }
            DispatchQueue.main.async { self?.finish(result, version: item.version) }
        }.resume()
    }

    private func finish(_ result: Result<URL, Error>, version: String) {
        busy = false
        guard case .success(let candidate) = result else { fallback(); return }
        let folder = candidate.deletingLastPathComponent()
        let current = Bundle.main.bundleURL
        func cleanup() { try? FileManager.default.removeItem(at: folder) }
        guard let owner, !owner.busyForUpdate, !owner.editorVC.hasUnsavedChanges else {
            cleanup()
            alert(L("Save changes and finish active tasks before updating."))
            return
        }
        guard alert(L("Install LumenTex %@?", version), L("Verified GitHub download. The app will restart."),
                    L("Install and restart")) else { cleanup(); return }
        guard current.pathExtension == "app", Bundle.main.bundleIdentifier == "com.lumentex.macos",
              !current.path.contains("/AppTranslocation/"), !owner.editorVC.hasUnsavedChanges, !owner.busyForUpdate,
              (try? UpdateInstaller.swap(current, candidate)) != nil else { cleanup(); fallback(); return }
        busy = true
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: current, configuration: config) { app, _ in
            DispatchQueue.main.async {
                self.busy = false
                if app == nil {
                    if (try? UpdateInstaller.swap(current, candidate)) != nil { cleanup() }
                    else { NSWorkspace.shared.activateFileViewerSelecting([candidate]) }
                    self.fallback()
                } else {
                    cleanup()
                    NSApp.terminate(nil)
                }
            }
        }
    }

    private func fallback() {
        if alert(L("Automatic update unavailable."), L("Download the release manually from GitHub."), L("View release")) {
            NSWorkspace.shared.open(Distribution.releases)
        }
    }

    @discardableResult
    private func alert(_ message: String, _ detail: String = "", _ action: String? = nil) -> Bool {
        let panel = NSAlert()
        panel.messageText = message
        panel.informativeText = detail
        panel.addButton(withTitle: action ?? L("OK"))
        if action != nil { panel.addButton(withTitle: L("Later")).keyEquivalent = "\u{1b}" }
        return panel.runModal() == .alertFirstButtonReturn
    }
}
