import AppKit
import SwiftUI
import PDFKit
import LumenTexCore

final class CodexSession: NSObject, ObservableObject, NSWindowDelegate {
    struct Exchange: Identifiable {
        let id = UUID()
        let request: String
        var answer: String
    }

    weak var owner: MainWindowController?
    let root: URL
    private var panel: NSPanel?
    private var previewWindow: NSWindow?
    private var request: CodexClient?
    private var listing: CodexClient?
    private var metadata: CodexClient?
    private var candidate: ShadowBuildEngine?
    private var previewID = UUID()
    private var sourceURL: URL?
    private var selection = NSRange(location:0,length:0)
    private var nextCursor: String?
    private var anchor: NSRect?
    private let cliKey = "LumenTex.codexCLIPath"
    @Published var choosing = false
    @Published var mode = CodexMode.resume
    @Published var remember = true
    @Published var binding: CodexBinding?
    @Published var conversation = ""
    @Published var search = ""
    @Published var threads = [CodexThread]()
    @Published var loading = false
    @Published var hasMore = false
    @Published var busy = false
    @Published var previewing = false
    @Published var draft: CodexDraft?
    @Published var scope = CodexScope.selection
    @Published var instruction = ""
    @Published private(set) var exchanges = [Exchange]()
    @Published private(set) var streaming: Exchange?
    @Published private(set) var writerConflict = false

    var visibleExchanges: [Exchange] { streaming.map { exchanges + [$0] } ?? exchanges }
    var canSend: Bool {
        !busy && !previewing && !choosing && draft != nil &&
            !instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    @Published var proposal: Proposal?
    @Published var index = 0
    @Published var notice = ""
    @Published var focus = UUID()
    @Published var sourcePreview = false

    var remaining: [ProposedEdit] { proposal?.remaining ?? [] }
    var selected: ProposedEdit? { remaining.indices.contains(index) ? remaining[index] : nil }
    var hasSelection: Bool { selection.length > 0 }
    var cli: URL? {
        if let path = UserDefaults.standard.string(forKey:cliKey), FileManager.default.isExecutableFile(atPath:path) {
            return URL(fileURLWithPath:path)
        }
        return CodexClient.installedCLI()
    }
    init(owner:MainWindowController,root:URL) {
        self.root = root
        self.owner = owner
        let stored = CodexBinding.load(root:root)
        self.binding = stored
        super.init()
        if let stored {
            mode = stored.mode
            conversation = String(stored.destination.prefix(8))
            let client = CodexClient(executable:cli)
            metadata = client
            DispatchQueue.global(qos:.utility).async { [weak self] in
                let name = try? client.lookup(id: stored.destination).title
                DispatchQueue.main.async {
                    guard let self, self.metadata === client, self.binding == stored else { return }
                    self.metadata = nil
                    if let name { self.conversation = name }
                }
            }
        }
    }

    func present(connect: Bool = false) {
        guard let owner else { return }
        if panel == nil {
            let window = NSPanel(contentRect:NSRect(x:0,y:0,width:468,height:235),
                                 styleMask:[.titled,.closable,.utilityWindow,.resizable], backing:.buffered,defer:false)
            window.title = "Codex  ·  " + root.lastPathComponent
            window.isReleasedWhenClosed = false
            window.isFloatingPanel = true
            window.hidesOnDeactivate = true
            window.delegate = self
            let controller = NSHostingController(rootView:CodexPanelView(model:self))
            controller.sizingOptions = []
            window.contentViewController = controller
            window.minSize = NSSize(width:440,height:240)
            panel = window
        }
        let tv = owner.editorVC.textView!
        var actual = NSRange()
        anchor = tv.firstRect(forCharacterRange:NSRange(location:tv.selectedRange().location,length:0),actualRange:&actual)
        if !busy && !previewing {
            if remaining.isEmpty { captureSelection() }
            if connect || (binding == nil && conversation.isEmpty) { choose() }
            else if !choosing { focus = UUID() }
        }
        resize(reposition:true)
        panel?.makeKeyAndOrderFront(nil)
    }

    private func resize(reposition: Bool = false) {
        guard let panel, let screen = owner?.window?.screen ?? NSScreen.main else { return }
        let area = screen.visibleFrame.insetBy(dx:12,dy:12)
        let width = min(area.width,max(468,panel.frame.width))
        let latest = streaming ?? exchanges.last
        let count = (latest?.answer.count ?? 0) + (latest?.request.count ?? 0)
        let rows = exchanges.count + (streaming == nil ? 0 : 1)
        let extra = rows > 0 ? min(224, 80 + (count / 48) * 19 + (rows-1)*56) : (busy ? 64 : 0)
        let passageHeight = selected.map { 192 + min(165, ($0.before.count + $0.after.count) / 40 * 19) } ?? 0
        let desired = choosing ? 548 : 250 + extra + passageHeight + (writerConflict ? 55 : (notice.isEmpty ? 0 : 30))
        let height = min(area.height,CGFloat(desired))
        var x = panel.frame.minX, top = panel.frame.maxY
        if reposition, let a = anchor, area.intersects(a) {
            x = a.minX
            top = a.minY - 10
            if top - height < area.minY && a.maxY + height + 10 < area.maxY { top = a.maxY + height + 10 }
            if let editor = owner?.editorVC.view, let window = editor.window {
                let right = window.convertToScreen(editor.convert(editor.bounds,to:nil)).maxX
                if area.maxX - right >= width + 6 { x = right + 6 }
            }
        } else if reposition { x = area.midX-width/2; top = area.midY+height/2 }
        let frame = NSRect(x:min(area.maxX-width,max(area.minX,x)), y:min(area.maxY-height,max(area.minY,top-height)),width:width,height:height)
        if frame != panel.frame { panel.setFrame(frame,display:true,animate:false) }
    }

    func windowWillClose(_ notification: Notification) {
        stop()
        listing?.cancel()
        listing = nil
        loading = false
        previewWindow?.close()
    }

    func hidePanel() { panel?.orderOut(nil); previewWindow?.orderOut(nil) }

    func shutdown() {
        stop()
        listing?.cancel()
        listing = nil
        metadata?.cancel()
        metadata = nil
        owner = nil
        previewWindow?.close()
        panel?.close()
        panel?.contentViewController = nil
        panel = nil
    }

    private func canDiscard() -> Bool {
        if remaining.isEmpty { return true }
        let alert = NSAlert()
        alert.messageText = L("Discard the pending suggestions?")
        alert.informativeText = L("Accepted changes stay in the editor.")
        alert.addButton(withTitle:L("Keep reviewing"))
        alert.addButton(withTitle:L("Discard"))
        return alert.runModal() == .alertSecondButtonReturn
    }

    func captureSelection() {
        guard !busy, !previewing, let editor = owner?.editorVC, canDiscard() else { return }
        proposal = nil
        previewWindow?.close()
        sourceURL = editor.activeTab?.url
        selection = editor.textView.selectedRange()
        setScope(selection.length > 0 ? .selection : .paragraph)
    }

    func setScope(_ value: CodexScope) {
        guard !busy, !previewing, canDiscard(), let owner else { return }
        writerConflict = false
        scope = value
        proposal = nil
        draft = nil
        notice = ""
        do {
            guard let url = sourceURL ?? owner.mainTexURL else { throw ManuscriptError(L("Open a TeX source first.")) }
            draft = try CodexDraft(root:root,main:owner.mainTexURL,active:url,selection:selection,
                                   scope:value,buffers:owner.editorVC.openUnsavedBuffers())
        } catch { notice = error.localizedDescription }
        resize()
    }

    func choose() {
        guard !busy, !previewing else { return }
        writerConflict = false
        mode = binding?.mode ?? .resume
        choosing = true
        search = ""
        resize()
        list()
    }

    func unlink() {
        guard !busy, !previewing, canDiscard() else { return }
        CodexBinding.store(nil,root:root)
        binding = nil
        mode = .resume
        proposal = nil
        exchanges.removeAll()
        conversation = ""
    }

    func selectCLI() {
        let picker = NSOpenPanel()
        picker.title = "Choose the official Codex CLI executable"
        picker.canChooseDirectories = false
        picker.canChooseFiles = true
        picker.showsHiddenFiles = true
        if picker.runModal() == .OK, let url = picker.url, FileManager.default.isExecutableFile(atPath:url.path) {
            UserDefaults.standard.set(url.path, forKey:cliKey)
            list()
        }
    }

    func list(more: Bool = false) {
        listing?.cancel()
        if !more { threads = []; nextCursor = nil; hasMore = false }
        let client = CodexClient(executable:cli)
        listing = client
        loading = true
        notice = ""
        let term = search.trimmingCharacters(in:.whitespacesAndNewlines)
        let cursor = more ? nextCursor : nil
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            let result = Result { () throws -> ([CodexThread],String?) in
                if UUID(uuidString:term) != nil { return ([try client.lookup(id:term)],nil) }
                return try client.list(search:term,cursor:cursor)
            }
            DispatchQueue.main.async {
                guard let self, self.listing === client else { return }
                self.loading = false
                self.listing = nil
                switch result {
                case .success(let (rows,next)):
                    let existing = Set(self.threads.map(\.id))
                    let fresh = rows.filter { !existing.contains($0.id) }
                    self.threads += fresh.filter { $0.folder == self.root.path } + fresh.filter { $0.folder != self.root.path }
                    self.nextCursor = next
                    self.hasMore = next != nil
                case .failure(let error): self.notice = error.localizedDescription
                }
            }
        }
    }

    func back() {
        mode = binding?.mode ?? .resume
        listing?.cancel()
        listing = nil
        loading = false
        choosing = false
        focus = UUID()
        notice = ""
        resize()
    }

    func bind(_ thread: CodexThread?) {
        guard !busy, !previewing, canDiscard() else { return }
        if let thread {
            let sameBranch = binding?.mode == .fork && mode == .fork && binding?.threadID == thread.id
            binding = CodexBinding(threadID:thread.id,mode:mode,branchID:sameBranch ? binding?.branchID : nil)
            conversation = thread.title
        } else {
            binding = nil
            mode = .resume
            conversation = L("New conversation")
        }
        CodexBinding.store(remember ? binding : nil,root:root)
        proposal = nil
        exchanges.removeAll()
        back()
        captureSelection()
    }

    private func confirmWhole(_ draft: CodexDraft) -> Bool {
        let alert = NSAlert()
        alert.messageText = L("Send %@ TeX source(s) to Codex?", String(draft.documents.count))
        alert.informativeText = L("%@ characters including edits. Only the main file and directly resolved TeX inputs are included.", String(draft.characters)) + "\n\n" + draft.documents.prefix(10).map(\.path).joined(separator:"\n") + (draft.documents.count > 10 ? "\n…" : "")
        alert.addButton(withTitle:L("Cancel"))
        alert.addButton(withTitle:L("Send whole paper"))
        return alert.runModal() == .alertSecondButtonReturn
    }

    func send(inNewBranch: Bool = false) {
        guard canSend, let draft, let owner else { return }
        if inNewBranch && (!writerConflict || binding == nil) { return }
        let target = inNewBranch ? binding?.branchFromCurrent() : binding
        let question = instruction.trimmingCharacters(in:.whitespacesAndNewlines)
        let prompt: String, submitted: CodexDraft
        do {
            let buffers = owner.editorVC.openUnsavedBuffers()
            let previous = try proposal ?? Proposal(draft:draft,changes:[])
            try previous.validate(files:Set(draft.documents.indices),buffers:buffers)
            submitted = draft
            if scope == .paper && !confirmWhole(submitted) { return }
            let followUp = remaining.isEmpty ? "" : "Revise the previous suggestions against the supplied source. Pending edits have not been applied."
            prompt = try submitted.prompt(instruction:question,previous:followUp)
        } catch {
            writerConflict = false
            notice = error.localizedDescription
            resize()
            return
        }
        let client = CodexClient(executable:cli)
        previewWindow?.close()
        let project = root
        request = client
        busy = true
        writerConflict = false
        notice = ""
        // Leave the draft in place until Codex acknowledges turn/start.
        resize()
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            let result = Result {
                try client.send(prompt,binding:target,root:project,onThread: { linked in
                    DispatchQueue.main.async {
                        guard let self, self.request === client else { return }
                        self.streaming = Exchange(request:question, answer:"")
                        self.instruction = ""
                        self.binding = linked
                        self.mode = linked.mode
                        if self.remember { CodexBinding.store(linked,root:project) }
                        if target == nil { self.conversation = String(question.prefix(60)) }
                        self.resize()
                    }
                },onText: { answer in
                    DispatchQueue.main.async {
                        guard let self, self.request === client else { return }
                        self.streaming?.answer = answer
                        self.resize()
                    }
                })
            }
            DispatchQueue.main.async {
                guard let self, self.request === client else { return }
                self.request = nil
                self.busy = false
                var exchange = self.streaming ?? Exchange(request:question, answer:"")
                self.streaming = nil
                switch result {
                case .success(let answer):
                    exchange.answer = answer.reply
                    self.exchanges.append(exchange)
                    if !answer.edits.isEmpty {
                        do {
                            let next = try Proposal(draft:submitted,changes:answer.edits)
                            self.draft = submitted
                            self.proposal = next
                            self.index = 0
                            self.locate()
                        } catch { self.notice = error.localizedDescription }
                    }
                case .failure(let error):
                    self.writerConflict = error is CodexThreadConflict && target?.needsFork == false
                    self.notice = error.localizedDescription
                    if self.instruction.isEmpty { self.instruction = question }
                }
                self.resize()
                self.focus = UUID()
            }
        }
    }

    func stop() {
        if busy || previewing { notice = L("Stopped. No new changes applied.") }
        if busy, instruction.isEmpty { instruction = streaming?.request ?? "" }
        streaming = nil
        request?.cancel()
        request = nil
        busy = false
        candidate?.cancelCurrentBuild()
        candidate = nil
        previewID = UUID()
        previewing = false
        resize()
    }

    func locate() {
        guard let item = selected, let proposal else { return }
        do { try owner?.editorVC.locateCodex(item,in:proposal) }
        catch { notice = error.localizedDescription }
        panel?.makeKeyAndOrderFront(nil)
    }

    func decide(accept: Bool, all: Bool) {
        guard !busy, !previewing, let owner, var next = proposal, let item = selected else { return }
        let ids = all ? Set(next.remaining.map(\.id)) : [item.id]
        do {
            if accept {
                guard owner.allowsProposal else { throw ManuscriptError(L("Finish compiling and resolve open dialogs first.")) }
                try next.acknowledgeSaves()
                try owner.editorVC.applyCodex(next,ids:ids)
                next.accept(ids)
            } else { next.reject(ids) }
            previewWindow?.close()
            index = 0
            proposal = next
            notice = accept ? L("Applied in the editor. Save All (⌥⌘S) writes changes to disk.") : L("Rejected. The source is unchanged.")
            if next.remaining.isEmpty {
                if !next.accepted.isEmpty {
                    draft = try next.draft.rebased(on:next)
                    if let doc = draft?.documents.first, scope != .paper { selection = doc.range }
                }
                proposal = nil
            } else {
                draft = try next.draft.rebased(on:next)
                locate()
            }
            panel?.makeKeyAndOrderFront(nil)
            resize()
        } catch { notice = error.localizedDescription }
    }

    func preview() {
        guard !busy, !previewing, let proposal, let owner, let main = proposal.draft.main else {
            notice = L("Select a main TeX file to preview.")
            return
        }
        var buffers = owner.editorVC.openUnsavedBuffers().filter { ["tex","ltx"].contains($0.key.pathExtension.lowercased()) }
        let ids = Set(proposal.remaining.map(\.id))
        do {
            try proposal.validate(files:Set(proposal.draft.documents.indices),buffers:buffers)
        } catch { notice = error.localizedDescription; return }
        for (i, doc) in proposal.draft.documents.enumerated() {
            buffers[doc.url] = proposal.text(file:i,including:ids)
        }
        let token = UUID(), project = root, engine = owner.manuscriptEngine, path = AppSettings.shared.customTeXBinPath
        let sources = buffers
        previewID = token
        previewing = true
        notice = ""
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            let result = Result {
                try ShadowBuildEngine.preview(root:project,main:main,buffers:sources,
                    engine:TeXEngine(rawValue:engine) ?? .pdflatex,customPath:path) { compiler in
                    DispatchQueue.main.async {
                        if self?.previewID == token { self?.candidate = compiler }
                        else { compiler.cancelCurrentBuild() }
                    }
                }
            }
            DispatchQueue.main.async {
                guard let self, self.previewID == token else { return }
                self.previewing = false
                self.candidate = nil
                do {
                    guard let doc = PDFDocument(data:try result.get()) else { throw ManuscriptError("Unreadable candidate PDF.") }
                    let pdf = PDFView()
                    pdf.document = doc
                    pdf.autoScales = true
                    pdf.displayMode = .singlePageContinuous
                    let win = self.previewWindow ?? NSWindow(contentRect:NSRect(x:0,y:0,width:640,height:730),
                        styleMask:[.titled,.closable,.resizable],backing:.buffered,defer:false)
                    win.isReleasedWhenClosed = false
                    win.title = L("Candidate PDF · Pending edits")
                    win.contentView = pdf
                    win.center()
                    win.makeKeyAndOrderFront(nil)
                    self.previewWindow = win
                } catch { self.notice = error.localizedDescription }
            }
        }
    }
}
