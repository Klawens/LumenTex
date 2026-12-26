import AppKit
import SwiftUI
import PDFKit
import LumenTexCore

enum ManuscriptPage: String, CaseIterable {
    case review = "Review"
    case history = "History"
    case compare = "PDF comparison"
    case references = "References"
    case inspector = "Inspector"
}

private struct ManuscriptState {
    let versions: [ManuscriptVersion]
    let current: ManuscriptVersion
    let baseline: ManuscriptVersion
    let changes: [SourceChange]
    let inspector: ManuscriptInspector
}

final class ManuscriptSession: ObservableObject {
    private let queue = DispatchQueue(label: "com.lumentex.history", qos: .utility)
    let history: ManuscriptHistory
    weak var owner: MainWindowController?
    private var panel: NSWindow?
    private var pending: DispatchWorkItem?
    private var generation = 0
    private var pdfGeneration = 0
    @Published var page = ManuscriptPage.review
    @Published fileprivate var state: ManuscriptState?
    @Published var busy = false
    @Published var stale = false
    @Published var message = ""
    @Published var comparison: (PDFDocument, PDFDocument, [Int])?
    @Published var comparing = false
    @Published var pdfError = ""
    var versions: [ManuscriptVersion] { state?.versions ?? [] }
    var current: ManuscriptVersion? { state?.current }
    var changes: [SourceChange] { state?.changes ?? [] }
    var inspector: ManuscriptInspector? { state?.inspector }
    var project: String { history.root.lastPathComponent }

    init(root: URL, owner: MainWindowController) {
        history = ManuscriptHistory(root: root)
        self.owner = owner
    }

    func hidePanel() { panel?.orderOut(nil) }

    func close() {
        pending?.cancel()
        if history.enabled, let owner {
            let file = main, engine = owner.manuscriptEngine
            do {
                _ = try queue.sync { try history.capture("Project closed", main: file, engine: engine) }
            } catch { report(error) }
        }
        generation += 1
        pdfGeneration += 1
        panel?.close()
        panel = nil
        owner = nil
    }

    func show(_ selection: ManuscriptPage) {
        guard let owner else { return }
        if !history.enabled {
            let alert = NSAlert()
            alert.messageText = "Start local history for \(project)?"
            alert.informativeText = L("The first saved version becomes your review baseline. LumenTex keeps project sources, figures, data and PDFs in Application Support on this Mac. Save any unsaved edits first. Use a dedicated paper folder.")
            alert.addButton(withTitle: L("Start History"))
            alert.addButton(withTitle: L("Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            guard !owner.editorVC.hasUnsavedChanges else {
                let warning = NSAlert()
                warning.messageText = L("Save your edits before starting history.")
                warning.runModal()
                return
            }
        }
        page = selection
        if panel == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 680),
                                  styleMask: [.titled,.closable,.resizable,.miniaturizable], backing: .buffered, defer: false)
            window.title = L("Manuscript") + " — \(project)"
            window.isReleasedWhenClosed = false
            window.contentViewController = NSHostingController(rootView: ManuscriptView(model: self))
            window.setContentSize(NSSize(width: 1040, height: 680))
            window.minSize = NSSize(width: 810, height: 500)
            window.center()
            panel = window
        }
        panel?.makeKeyAndOrderFront(nil)
        refresh()
    }

    private var main: String? {
        guard let url = owner?.mainTexURL else { return nil }
        let prefix = history.root.path + "/"
        guard url.path.hasPrefix(prefix) else { return nil }
        return String(url.path.dropFirst(prefix.count))
    }

    func record(_ title: String, debounce: Bool = true) {
        guard history.enabled, let owner else { return }
        pending?.cancel()
        let main = main, engine = owner.manuscriptEngine
        let job = DispatchWorkItem { [weak self, history] in
            do {
                let captured = try history.capture(title, main: main, engine: engine)
                DispatchQueue.main.async {
                    guard let self, self.panel?.isVisible == true, self.current?.files != captured.files else { return }
                    if self.page == .review, !self.busy, self.panel?.attachedSheet == nil, NSApp.modalWindow == nil {
                        self.refresh()
                    } else { self.stale = true }
                }
            } catch {
                DispatchQueue.main.async { self?.report(error) }
            }
        }
        if debounce {
            pending = job
            queue.asyncAfter(deadline: .now() + 0.65, execute: job)
        } else {
            queue.async(execute: job)
        }
    }

    // Archive the actual staged inputs before another build can recycle them.
    func recordBuild(_ result: BuildResult) {
        guard result.success, history.enabled else { return }
        do {
            _ = try queue.sync {
                try history.capture("Successful build", main: result.stagingMainTexRelativePath,
                                    engine: result.engine.rawValue, staging: result.stagingDirectory, refresh: true)
            }
            DispatchQueue.main.async { self.stale = true }
        } catch { DispatchQueue.main.async { self.report(error) } }
    }

    private func report(_ error: Error) {
        message = error.localizedDescription
        owner?.historyWarning(message)
    }

    func refresh(milestone: String? = nil) {
        guard let owner else { return }
        generation += 1
        let ticket = generation, main = main, engine = owner.manuscriptEngine
        let log = owner.manuscriptLog
        busy = true
        message = ""
        stale = false
        queue.async { [weak self, history] in
            let result = Result { () throws -> ManuscriptState in
                let snapshot = try history.capture(milestone ?? (history.enabled ? "Disk changes" : "Original"),
                    main: main, engine: engine, milestone: milestone != nil || !history.enabled, refresh: true)
                let versions = try history.versions()
                let baseline = try history.baseline() ?? snapshot
                let changes = try SourceChange.compare(baseline, snapshot, history: history)
                let texts = try history.texts(snapshot)
                let audit = ManuscriptInspector(texts: texts, paths: Set(snapshot.files.keys), main: main, log: log)
                return ManuscriptState(versions: versions, current: snapshot, baseline: baseline, changes: changes, inspector: audit)
            }
            DispatchQueue.main.async {
                guard let self, self.generation == ticket else { return }
                self.busy = false
                switch result {
                case .success(let next): self.state = next
                case .failure(let error): self.stale = true; self.report(error)
                }
            }
        }
    }

    func locate(_ path: String, _ line: Int, sync: Bool = false) {
        guard let owner, let current, current.files[path] != nil else { return }
        owner.locateManuscriptFile(history.root.appendingPathComponent(path), line: line, sync: sync)
    }

    func prompt(_ title: String, initial: String = "", action: String) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        let field = NSTextField(string: initial)
        field.frame = NSRect(x: 0, y: 0, width: 340, height: 26)
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: action)
        alert.addButton(withTitle: L("Cancel"))
        let result = alert.runModal()
        let value = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return result == .alertFirstButtonReturn && !value.isEmpty ? value : nil
    }

    func milestone() {
        guard owner?.editorVC.hasUnsavedChanges == false else { message = L("Save all edits before creating a milestone."); return }
        if let name = prompt(L("Name this milestone"), action: L("Save Milestone")) { refresh(milestone: name) }
    }

    private func change(_ title: String?, detail: String = "", writes: Bool = true,
                        _ body: (ManuscriptState) throws -> Void) {
        guard let snapshot = state, !busy, let owner else { return }
        if let title {
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = detail + (writes ? "\nA local milestone will be saved before changing files." : "")
            alert.addButton(withTitle: L("Cancel"))
            alert.addButton(withTitle: L("Continue"))
            guard alert.runModal() == .alertSecondButtonReturn else { return }
        }
        guard self.owner === owner, owner.canEditHistory, !busy, state?.current == snapshot.current else {
            message = L("Finish the build, resolve conflicts and save all edits before continuing.")
            return
        }
        do {
            try queue.sync { try body(snapshot) }
            if writes { owner.didEditManuscript() }
            refresh()
        } catch { stale = true; report(error) }
    }

    func accept(_ item: SourceChange?) {
        change(item == nil ? L("Accept all saved changes?") : nil, detail: L("The saved project becomes the new review baseline."), writes: false) {
            try history.accept(item, from: $0.baseline, current: $0.current)
        }
    }

    func reject(_ item: SourceChange, historical: Bool = false) {
        change(item.oldHash == nil ? L("Move this added file to Trash?") : (historical ? L("Restore these lines from history?") : L("Reject this change?")),
               detail: "\(item.path) · Line \(item.line)") {
            try history.reject(item, current: $0.current)
        }
    }

    func restore(_ revision: ManuscriptVersion, paths: [String]) {
        guard let current else { return }
        let changed = paths.filter { revision.files[$0] != current.files[$0] }
        guard !changed.isEmpty else { message = L("These files already match."); return }
        change(L("Restore %@ files from “%@”?", String(changed.count), revision.title),
               detail: changed.prefix(8).joined(separator: "\n") + "\n" + L("Keep newer files without a previous copy. Recompile to refresh PDF.")) {
            try history.restore(revision, paths: changed, expected: $0.current)
        }
    }

    func rename(_ ref: PaperReference) {
        guard let new = prompt(L("Rename citation key"), initial: ref.key, action: L("Review")), new != ref.key else { return }
        change(L("Rename %@ to %@?", ref.key, new), detail: L("Update one definition and %@ citations.", String(ref.uses.count))) {
            let edits = try $0.inspector.renamed(ref.key, to: new)
            try history.verify($0.current, paths: $0.current.files.keys.filter { ManuscriptHistory.isText($0) })
            try history.replace(edits, expected: $0.current, reason: "citation rename")
        }
    }

    func compare(_ first: String?, _ last: String?) {
        pdfGeneration += 1
        let ticket = pdfGeneration
        comparison = nil
        pdfError = ""
        comparing = false
        guard let first, let last else { return }
        comparing = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self, history] in
            let result = Result { () throws -> (Data,Data,[Int]) in
                let a = try history.data(first), b = try history.data(last)
                return (a,b,try PDFComparison.changedPages(a,b))
            }
            DispatchQueue.main.async {
                guard let self, self.pdfGeneration == ticket else { return }
                self.comparing = false
                switch result {
                case .success(let (a,b,changes)):
                    if let older = PDFDocument(data: a), let newer = PDFDocument(data: b) {
                        self.comparison = (older,newer,changes)
                    } else { self.pdfError = "Unable to display this PDF." }
                case .failure(let error): self.pdfError = error.localizedDescription
                }
            }
        }
    }
}

extension ManuscriptSession {
    func addEntry(_ entry: String, to path: String) throws {
        guard let state, !busy, owner?.canEditHistory == true, path.lowercased().hasSuffix(".bib"),
              let hash = state.current.files[path] else { throw ManuscriptError(L("Save all edits and select a bibliography first.")) }
        let text = entry.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsed = ManuscriptInspector(texts: [path:text], paths: [path]).references
        guard text.hasPrefix("@"), text.hasSuffix("}") || text.hasSuffix(")"),
              parsed.count == 1, let ref = parsed.first, ref.definitions.count == 1,
              !state.inspector.references.contains(where: { $0.key == ref.key && !$0.definitions.isEmpty }) else {
            throw ManuscriptError(L("Enter one complete BibTeX entry with a unique key."))
        }
        try queue.sync {
            let old = try history.data(hash)
            guard String(data: old, encoding: .utf8) != nil else { throw ManuscriptError(L("Only UTF-8 bibliographies can be edited.")) }
            try history.replace([path:old + Data(("\n\n" + text + "\n").utf8)], expected: state.current, reason: "reference import")
        }
        owner?.didEditManuscript()
        refresh()
    }
}
