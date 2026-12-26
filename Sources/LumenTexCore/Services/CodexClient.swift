import Foundation
import Darwin

public struct CodexThread: Codable, Identifiable, Equatable {
    public let id: String
    public let title: String
    public let folder: String
    public let busy: Bool
    let savedModel: String?

    public init(id: String, title: String, folder: String = "", busy: Bool = false, savedModel: String? = nil) {
        self.id = id
        self.title = title
        self.folder = folder
        self.busy = busy
        self.savedModel = savedModel
    }

    init?(_ values: [String: Any]) {
        guard let id = values["id"] as? String, !id.isEmpty else { return nil }
        let name = (values["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let preview = (values["preview"] as? String)?.split(whereSeparator: \.isNewline).first.map(String.init)
        let active = (values["status"] as? [String:Any])?["type"] as? String == "active"
        self.init(id: id, title: name.isEmpty ? String((preview ?? id).prefix(85)) : name,
                  folder: values["cwd"] as? String ?? "", busy: active, savedModel: values["model"] as? String)
    }
}

public enum CodexMode: String, CaseIterable, Codable {
    case resume = "Continue", fork = "Branch"
}

/// The thread was unavailable before any turn was submitted.
public enum CodexThreadConflict: LocalizedError {
    case activeWriter
    case busy

    public var errorDescription: String? {
        L("This conversation is in use. Nothing was sent. Retry when it is free or send in a new branch with the same context.")
    }
}

public struct CodexBinding: Codable, Equatable {
    public var threadID: String
    public var mode: CodexMode
    public var branchID: String?
    public var destination: String { mode == .fork ? (branchID ?? threadID) : threadID }
    public var needsFork: Bool { mode == .fork && branchID == nil }
    public func branchFromCurrent() -> Self { Self(threadID: destination, mode: .fork) }

    public init(threadID: String, mode: CodexMode = .resume, branchID: String? = nil) {
        self.threadID = threadID
        self.mode = mode
        self.branchID = branchID
    }

    private static func key(_ root: URL) -> String {
        "LumenTex.codex." + ManuscriptHistory.digest(Data(root.standardizedFileURL.path.utf8))
    }
    public static func load(root: URL, defaults: UserDefaults = .standard) -> Self? {
        guard let data = defaults.data(forKey: key(root)) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }
    public static func store(_ binding: Self?, root: URL, defaults: UserDefaults = .standard) {
        if let binding { defaults.set(try? JSONEncoder().encode(binding), forKey: key(root)) }
        else { defaults.removeObject(forKey: key(root)) }
    }
}

public struct CodexReply: Codable {
    public struct Edit: Codable, Equatable {
        public let file: Int
        public let before: String
        public let after: String
        public init(file: Int, before: String, after: String) {
            self.file = file; self.before = before; self.after = after
        }
    }
    public let reply: String
    public let edits: [Edit]

    static var schema: [String:Any] {
        let string = ["type":"string"]
        let edit: [String:Any] = ["type":"object", "additionalProperties":false,
            "required":["file","before","after"],
            "properties":["file":["type":"integer"],"before":string,"after":string]]
        return ["type":"object","additionalProperties":false,"required":["reply","edits"],
                "properties":["reply":string, "edits":["type":"array","items":edit] as [String:Any]]]
    }

    /// Decode only the visible answer. Never show raw structured edits as chat text.
    static func streamingText(_ raw: String) -> String? {
        guard let key = raw.range(of: #"^\s*\{\s*"reply"\s*:\s*""#, options: .regularExpression) else { return nil }
        let body = raw[key.upperBound...]
        var end = body.endIndex, escaped = false
        for i in body.indices {
            if escaped { escaped = false; continue }
            if body[i] == "\\" { escaped = true }
            else if body[i] == "\"" { end = i; break }
        }
        let fragment = String(body[..<end])
        return try? JSONDecoder().decode(String.self, from: Data(("\"" + fragment + "\"").utf8))
    }
}

/// One local app-server per operation. Only cancel() may be called from another queue.
public final class CodexClient {
    typealias Object = [String:Any]
    private let lock = NSLock()
    private var stopped = false
    private var process: Process?
    private var input: FileHandle?
    private var output: FileHandle?
    private var bytes = Data()
    private var nextID = 0
    private var pending = [Object]()
    private let executable: URL?
    private let extraArguments: [String]
    private let workingDirectory: URL
    private let timeout: TimeInterval

    public static func installedCLI() -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let known = [home.appendingPathComponent(".local/bin/codex").path,
                     "/opt/homebrew/bin/codex", "/usr/local/bin/codex",
                     "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex",
                     "/Applications/Codex.app/Contents/Resources/codex"]
        let path = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":")
            .filter { $0.hasPrefix("/") }.map { String($0) + "/codex" }
        return (known + path).first(where: FileManager.default.isExecutableFile(atPath:)).map { URL(fileURLWithPath: $0) }
    }

    public init(executable: URL? = CodexClient.installedCLI(), workingDirectory: URL = FileManager.default.temporaryDirectory,
                extraArguments: [String] = [], timeout: TimeInterval = 300) {
        self.executable = executable
        self.workingDirectory = workingDirectory
        self.extraArguments = extraArguments
        self.timeout = timeout
    }

    public func cancel() {
        lock.lock()
        stopped = true
        lock.unlock()
    }

    private var cancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopped
    }

    private func connect() throws {
        guard !cancelled else { throw CancellationError() }
        guard let executable else { throw ManuscriptError("Codex CLI not found. Install Codex and sign in on this Mac.") }
        let task = Process(), stdin = Pipe(), stdout = Pipe()
        task.executableURL = executable
        task.currentDirectoryURL = workingDirectory
        task.arguments = extraArguments + ["app-server","--listen","stdio://",
            "--disable","shell_tool","--disable","apps","--disable","multi_agent",
            "-c","web_search=\"disabled\"","-c","mcp_servers={}"]
        task.standardInput = stdin
        task.standardOutput = stdout
        task.standardError = FileHandle.nullDevice
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = [executable.deletingLastPathComponent().path, "/opt/homebrew/bin", "/usr/local/bin", env["PATH"] ?? "/usr/bin:/bin"].joined(separator: ":")
        task.environment = env
        try task.run()
        process = task
        input = stdin.fileHandleForWriting
        output = stdout.fileHandleForReading
        _ = fcntl(stdin.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        let _: Object = try rpc("initialize", ["clientInfo":["name":"lumentex","title":"LumenTex","version":Distribution.version]])
        try write(["method":"initialized","params":Object()])
    }

    private func close() {
        try? input?.close()
        input = nil
        try? output?.close()
        output = nil
        if let task = process, task.isRunning {
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
                if task.isRunning { task.terminate() }
            }
        }
        process = nil
        pending.removeAll()
        bytes.removeAll()
    }

    private func write(_ object: Object) throws {
        guard let input, process?.isRunning == true else { throw ManuscriptError("Codex disconnected.") }
        var payload = try JSONSerialization.data(withJSONObject: object)
        payload.append(10)
        try input.write(contentsOf: payload)
    }

    private func next(deadline: Date) throws -> Object {
        guard let output else { throw ManuscriptError("Codex is unavailable.") }
        var scanned = 0
        while !cancelled {
            guard Date() < deadline else { throw ManuscriptError("Codex timed out. No edits were applied.") }
            if let end = bytes.dropFirst(scanned).firstIndex(of: 10) {
                scanned = 0
                let line = bytes[..<end]
                bytes.removeSubrange(...end)
                guard !line.isEmpty, let obj = try JSONSerialization.jsonObject(with: line) as? Object else { continue }
                if let id = obj["id"], obj["method"] != nil {
                    // The editing workflow never approves a tool call, login request or file write.
                    try write(["id":id,"error":["code":-32601,"message":"Tool requests are not available in LumenTex."] as Object])
                    continue
                }
                return obj
            }
            scanned = bytes.count
            var fd = pollfd(fd: output.fileDescriptor, events: Int16(POLLIN), revents: 0)
            let count = poll(&fd, 1, 150)
            if count < 0 && errno != EINTR { throw ManuscriptError("Could not read the Codex stream.") }
            if count <= 0 { continue }
            let chunk = output.availableData
            guard !chunk.isEmpty else { throw ManuscriptError("Codex closed the connection. Check the CLI version and sign-in.") }
            bytes.append(chunk)
            if bytes.count > 32_000_000 { throw ManuscriptError("Codex response exceeded the local message limit.") }
        }
        throw CancellationError()
    }

    private func rpc(_ method: String, _ params: Object) throws -> Object {
        nextID += 1
        try write(["method":method,"id":nextID,"params":params])
        let deadline = Date().addingTimeInterval(min(60,timeout))
        while true {
            let obj = try next(deadline: deadline)
            if obj["id"] as? Int != nextID {
                if method == "turn/start", obj["method"] != nil { pending.append(obj) }
                continue
            }
            if let error = obj["error"] as? Object {
                let detail = error["message"] as? String ?? "Request failed"
                if method == "thread/resume", detail.localizedCaseInsensitiveContains("active writer") {
                    throw CodexThreadConflict.activeWriter
                }
                throw ManuscriptError("Codex \(method) · " + String(detail.prefix(350)))
            }
            return obj["result"] as? Object ?? [:]
        }
    }

    // A previous local app-server can briefly retain its writer while shutting down.
    // Retry only a rejected resume, never a fork or a turn carrying manuscript text.
    private func resume(_ options: Object) throws -> Object {
        let start = ProcessInfo.processInfo.systemUptime
        for delay in [0.0, 0.35, 2.1] {
            guard delay < timeout else { break }
            while ProcessInfo.processInfo.systemUptime - start < delay {
                if cancelled { throw CancellationError() }
                Thread.sleep(forTimeInterval: 0.05)
            }
            guard !cancelled else { throw CancellationError() }
            do { return try rpc("thread/resume", options) }
            catch CodexThreadConflict.activeWriter { continue }
        }
        throw CodexThreadConflict.activeWriter
    }

    public func list(search: String = "", cursor: String? = nil) throws -> ([CodexThread],String?) {
        defer { close() }
        try connect()
        var options: Object = ["limit":50, "useStateDbOnly":true, "modelProviders":[String]()]
        if !search.isEmpty { options["searchTerm"] = search }
        if let cursor { options["cursor"] = cursor }
        let response = try rpc("thread/list", options)
        let rows = response["data"] as? [Object] ?? []
        return (rows.compactMap(CodexThread.init),response["nextCursor"] as? String)
    }

    public func lookup(id: String) throws -> CodexThread {
        defer { close() }
        try connect()
        return try readThread(id)
    }

    private func readThread(_ id: String) throws -> CodexThread {
        let read = try rpc("thread/read", ["threadId":id, "includeTurns":false])
        guard let values = read["thread"] as? Object, let thread = CodexThread(values), thread.id == id else {
            throw ManuscriptError("The linked conversation could not be verified. Choose it again.")
        }
        return thread
    }

    public func send(_ prompt: String, binding: CodexBinding?, root: URL,
                     onThread: (CodexBinding) -> Void, onText: (String) -> Void) throws -> CodexReply {
        defer { close() }
        try connect()
        let branch = binding?.needsFork == true
        var options: Object = ["sandbox":"read-only","approvalPolicy":"never"]
        // The locally configured desktop model may be unavailable on this CLI account.
        let models = try rpc("model/list", ["limit":100])["data"] as? [Object] ?? []
        let preferred = models.first(where: { $0["isDefault"] as? Bool == true })?["model"] as? String
        if let preferred { options["model"] = preferred }
        if let binding {
            let prior = try readThread(binding.destination)
            if let saved = prior.savedModel, models.contains(where: { $0["model"] as? String == saved }) {
                options["model"] = saved
            }
            if prior.busy && !branch { throw CodexThreadConflict.busy }
            options["threadId"] = binding.destination
            options["excludeTurns"] = true
        } else {
            options["cwd"] = root.path
        }
        let opened: Object
        if binding == nil { opened = try rpc("thread/start", options) }
        else if branch { opened = try rpc("thread/fork", options) }
        else { opened = try resume(options) }
        guard let values = opened["thread"] as? Object, let thread = CodexThread(values),
              let sandbox = opened["sandbox"] as? Object, sandbox["type"] as? String == "readOnly",
              opened["approvalPolicy"] as? String == "never" else {
            throw ManuscriptError("Codex did not confirm a read-only session. Nothing was sent.")
        }
        if let binding, (branch ? thread.id == binding.threadID : thread.id != binding.destination) {
            throw ManuscriptError("Codex returned an unexpected conversation. Please reconnect.")
        }
        if thread.busy {
            if binding != nil && !branch { throw CodexThreadConflict.busy }
            throw ManuscriptError(L("This conversation is busy. Nothing was sent."))
        }
        let linked = branch ? CodexBinding(threadID: binding!.threadID, mode: .fork, branchID: thread.id)
                            : (binding ?? CodexBinding(threadID: thread.id))
        guard !cancelled else { throw CancellationError() }
        let params: Object = ["threadId":thread.id,"input":[["type":"text","text":prompt]],
                              "outputSchema":CodexReply.schema]
        let started = try rpc("turn/start",params)
        guard let turn = started["turn"] as? Object, let turnID = turn["id"] as? String else {
            throw ManuscriptError("Codex did not return a turn ID.")
        }
        // A thread opening alone is not an acknowledgement of the user's prompt.
        onThread(linked)
        var live = [String:String](), finalText = "", lastUpdate = Date.distantPast
        var lastVisible = ""
        do {
            var deadline = Date().addingTimeInterval(timeout)
            while true {
                let event = try pending.isEmpty ? next(deadline: deadline) : pending.removeFirst()
                guard let p = event["params"] as? Object, p["threadId"] as? String == thread.id else { continue }
                let name = event["method"] as? String
                if name == "turn/completed", let result = p["turn"] as? Object, result["id"] as? String == turnID {
                    guard result["status"] as? String == "completed" else {
                        let error = (result["error"] as? Object)?["message"] as? String ?? "The turn was interrupted."
                        throw ManuscriptError(String(error.prefix(350)))
                    }
                    if finalText.isEmpty, let items = result["items"] as? [Object] {
                        finalText = items.last(where: { $0["type"] as? String == "agentMessage" })?["text"] as? String ?? ""
                    }
                    guard let reply = try? JSONDecoder().decode(CodexReply.self, from: Data(finalText.utf8)) else {
                        throw ManuscriptError("Codex returned an incomplete proposal. No changes were applied.")
                    }
                    onText(reply.reply)
                    return reply
                }
                guard p["turnId"] as? String == turnID else { continue }
                deadline = Date().addingTimeInterval(timeout)
                if name == "item/agentMessage/delta", let id = p["itemId"] as? String, let delta = p["delta"] as? String {
                    live[id,default:""] += delta
                    if live[id]!.utf8.count > 4_000_000 {
                        throw ManuscriptError("The streamed reply is too large. Choose a smaller scope.")
                    }
                    if Date().timeIntervalSince(lastUpdate) > 0.045, let visible = CodexReply.streamingText(live[id]!), visible != lastVisible {
                        lastVisible = visible
                        lastUpdate = Date()
                        onText(visible)
                    }
                }
                if name == "item/completed", let item = p["item"] as? Object, item["type"] as? String == "agentMessage",
                   let text = item["text"] as? String {
                    if let id = item["id"] as? String { live[id] = nil }
                    finalText = text
                }
            }
        } catch {
            nextID += 1
            try? write(["id":nextID, "method":"turn/interrupt","params":["threadId":thread.id,"turnId":turnID]])
            throw error
        }
    }
}
