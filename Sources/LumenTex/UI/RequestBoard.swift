import AppKit
import SwiftUI
import LumenTexCore

final class RequestBoardButton: NSButton {
    private var panel: NSWindow?
    private let board = RequestBoard()

    init() {
        super.init(frame: .zero)
        isBordered = false
        title = ""
        image = NSImage(systemSymbolName: "lightbulb", accessibilityDescription: nil)
        contentTintColor = .secondaryLabelColor
        target = self
        action = #selector(openBoard)
        refreshLanguage()
    }

    required init?(coder: NSCoder) { fatalError() }

    func refreshLanguage() {
        toolTip = L("Feature requests and bugs")
        setAccessibilityLabel(toolTip)
        panel?.title = L("Feature requests and bugs")
        board.objectWillChange.send()
    }

    @objc private func openBoard() {
        if panel == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 534, height: 510),
                                  styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.title = L("Feature requests and bugs")
            window.contentViewController = NSHostingController(rootView: BoardView(board: board))
            window.center()
            panel = window
        }
        panel?.makeKeyAndOrderFront(nil)
        board.load(history: board.history)
    }
}

@MainActor final class RequestBoard: ObservableObject {
    enum Platform: String, Decodable {
        case mac, windows
        var label: String { self == .mac ? "Mac" : "Windows" }
    }
    enum Kind: String, Decodable {
        case feature, bug
        var label: String { L(self == .bug ? "Bug report" : "Feature request") }
    }
    struct Proposal: Equatable {
        let message: String
        let platform: Platform
        let kind: Kind
        var summary: String { "\(platform.label) · \(kind.label)\n\(message)" }
    }
    struct Entry: Decodable, Identifiable {
        let id: Int
        let message: String
        let version: String?
        let platform: String?
        let kind: Kind?
        var label: String {
            let name = platform.flatMap(Platform.init(rawValue:))?.label ?? L("Unknown platform")
            return name + " · " + (kind ?? .feature).label
        }
    }
    struct Page: Decodable {
        let items: [Entry]
        let more: Bool
    }
    private struct Receipt: Decodable { let id: Int }
    private let session = PresenceTransport().makeSession()
    private let endpoint: URL
    private var pending: (proposal: Proposal, nonce: String)?
    @Published var platform: Platform?
    @Published var kind = Kind.feature
    @Published var draft = ""
    @Published var confirming = false
    var proposal: Proposal?
    @Published private(set) var busy = false
    @Published private(set) var history = false
    @Published private(set) var page = Page(items: [], more: false)
    @Published private(set) var cursors = [0]
    @Published private(set) var notice = ""
    @Published private(set) var error = ""

    init(path: String = "requests") {
        endpoint = PresenceTransport.endpoint.deletingLastPathComponent().appendingPathComponent(path)
    }

    deinit { session.invalidateAndCancel() }

    var message: String { draft.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping }
    var count: Int { message.unicodeScalars.count }
    var valid: Bool {
        platform != nil && (1...300).contains(count) && message.rangeOfCharacter(from: .newlines) == nil
    }

    private func fetch(_ completed: Bool, _ stack: [Int]) async throws {
        let url = endpoint.appendingPathComponent(completed ? "history" : "open")
            .appendingPathComponent(String(stack.last ?? 0))
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let result = try JSONDecoder().decode(Page.self, from: data)
        history = completed
        cursors = stack
        page = result
    }

    func load(history: Bool, stack: [Int] = [0]) {
        guard !busy else { return }
        busy = true
        notice = ""
        error = ""
        Task {
            defer { busy = false }
            do { try await fetch(history, stack) }
            catch { self.error = L("Could not load requests. Refresh to retry.") }
        }
    }

    // A retry after a lost response reuses the nonce. No user or session ID goes to the board.
    func submitConfirmed() {
        guard !busy, valid, let proposal, proposal.message == message,
              proposal.platform == platform, proposal.kind == kind else { return }
        busy = true
        notice = ""
        error = ""
        let nonce = pending?.proposal == proposal ? pending!.nonce : UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "")
        pending = (proposal, nonce)
        Task {
            defer { busy = false }
            var request = URLRequest(url: endpoint)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            do {
                request.httpBody = try JSONEncoder().encode([
                    "message": proposal.message, "nonce": nonce,
                    "platform": proposal.platform.rawValue, "kind": proposal.kind.rawValue
                ])
                let (data, response) = try await session.data(for: request)
                switch (response as? HTTPURLResponse)?.statusCode {
                case 429: error = L("Too many requests. Try later."); return
                case 400: error = L("Enter one line of up to 300 characters."); return
                case 200: break
                default: throw URLError(.badServerResponse)
                }
                let receipt = try JSONDecoder().decode(Receipt.self, from: data)
                pending = nil
                draft = ""
                notice = L("Submitted · #%@", String(receipt.id))
            } catch {
                self.error = L("Submission unconfirmed. Retry with the same message.")
                return
            }
            do { try await fetch(false, [0]) }
            catch { self.error = L("Could not load requests. Refresh to retry.") }
        }
    }
}

private struct BoardView: View {
    @ObservedObject var board: RequestBoard

    private func confirm() {
        guard board.valid, !board.busy, !board.confirming, let platform = board.platform else { return }
        board.proposal = .init(message: board.message, platform: platform, kind: board.kind)
        board.confirming = true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Picker("", selection: Binding(get: { board.history }, set: { board.load(history: $0) })) {
                    Text(L("Pending")).tag(false)
                    Text(L("Completed requests")).tag(true)
                }.labelsHidden().pickerStyle(.segmented)
                if board.busy { ProgressView().controlSize(.small) }
                Button { board.load(history: board.history) } label: { Image(systemName: "arrow.clockwise") }
                    .help(L("Refresh"))
            }.disabled(board.busy)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if board.page.items.isEmpty && !board.busy && board.error.isEmpty {
                        Text(L(board.history ? "No completed requests yet" : "No pending requests"))
                            .foregroundStyle(.secondary).padding(.vertical, 28).frame(maxWidth: .infinity)
                    }
                    ForEach(board.page.items) { row in
                        HStack(alignment: .firstTextBaseline, spacing: 9) {
                            Circle().fill(row.version == nil ? Color.gray : .green).frame(width: 8, height: 8)
                            Text("#\(row.id)").monospacedDigit().foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(verbatim: row.label).font(.caption).foregroundStyle(.secondary)
                                Text(verbatim: row.message).textSelection(.enabled)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                            if let version = row.version { Text(verbatim: version).foregroundStyle(.green) }
                        }
                        Divider()
                    }
                }.padding(10)
            }.background(.background, in: RoundedRectangle(cornerRadius: 8))
             .id((board.history ? "h" : "o") + String(board.cursors.last ?? 0))
            if board.cursors.count > 1 || board.page.more {
                HStack {
                    Button(L("Newer requests")) {
                        board.load(history: board.history, stack: Array(board.cursors.dropLast()))
                    }.disabled(board.cursors.count == 1)
                    Spacer()
                    Button(L("Older requests")) {
                        if let id = board.page.items.last?.id { board.load(history: board.history, stack: board.cursors + [id]) }
                    }.disabled(!board.page.more)
                }.disabled(board.busy)
            }
            if !board.notice.isEmpty { Text(board.notice).foregroundStyle(.secondary) }
            if !board.error.isEmpty { Text(board.error).foregroundStyle(.orange) }
            HStack {
                Picker(L("Feedback type"), selection: $board.kind) {
                    Text(L("Submit a feature request")).tag(RequestBoard.Kind.feature)
                    Text(L("Report a bug")).tag(RequestBoard.Kind.bug)
                }.pickerStyle(.segmented).labelsHidden()
                Picker(L("Platform"), selection: $board.platform) {
                    Text(L("Choose platform")).tag(nil as RequestBoard.Platform?)
                    Text("Mac").tag(RequestBoard.Platform.mac as RequestBoard.Platform?)
                    Text("Windows").tag(RequestBoard.Platform.windows as RequestBoard.Platform?)
                }.labelsHidden().fixedSize()
            }.disabled(board.busy)
            HStack {
                TextField(L(board.kind == .bug ? "What happened? How can we reproduce it?" :
                            "What would you like LumenTex to do?"), text: $board.draft)
                    .textFieldStyle(.roundedBorder).onSubmit(confirm).disabled(board.busy)
                Button(L("Submit"), action: confirm).disabled(!board.valid || board.busy)
            }
            HStack {
                Text(L("One request per message. Do not include personal information."))
                Spacer()
                Text("\(board.count)/300").monospacedDigit().foregroundColor(board.count > 300 ? .red : .secondary)
            }.font(.caption).foregroundStyle(.secondary)
        }
        .padding(18).frame(minWidth: 460, idealWidth: 534, minHeight: 360, idealHeight: 510)
        .alert(L("Submit publicly?"), isPresented: $board.confirming) {
            Button(L("Cancel"), role: .cancel) {}
            Button(L("Submit"), role: .destructive) { board.submitConfirmed() }
        } message: {
            Text(verbatim: L("Everyone can read this message. You cannot edit or withdraw it.") + "\n\n" + (board.proposal?.summary ?? ""))
        }
    }
}
