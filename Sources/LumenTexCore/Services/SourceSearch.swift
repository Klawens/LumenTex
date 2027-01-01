import Foundation

/// All offsets are in the original UTF-16 buffer. A template never interprets
/// backslashes, so \text, \newcommand and TeX line breaks stay literal.
public struct SourceSearch: Equatable {
    public static func == (a: Self, b: Self) -> Bool {
        a.pattern.pattern == b.pattern.pattern && a.pattern.options == b.pattern.options &&
        a.preserve == b.preserve && a.regex == b.regex
    }

    public enum Failure: Error { case invalidPattern, invalidGroup, tooMany, changed, timeout }
    private let pattern: NSRegularExpression
    private let regex: Bool
    private let preserve: Bool

    public init(_ query: String, sensitive: Bool = false, whole: Bool = false,
                regex: Bool = false, preserve: Bool = false) throws {
        guard !query.isEmpty else { throw Failure.invalidPattern }
        self.regex = regex
        self.preserve = preserve
        var source = regex ? query : NSRegularExpression.escapedPattern(for: query)
        if whole { source = #"(?<![\p{L}\p{M}\p{N}_])(?:"# + source + #")(?![\p{L}\p{M}\p{N}_])"# }
        var options: NSRegularExpression.Options = [.anchorsMatchLines]
        if !sensitive { options.insert(.caseInsensitive) }
        do { pattern = try NSRegularExpression(pattern: source, options: options) }
        catch { throw Failure.invalidPattern }
    }

    public func matches(_ text: String, limit: Int = 50000) throws -> [NSTextCheckingResult] {
        var hits: [NSTextCheckingResult] = []
        // Give ICU a way to interrupt runaway backtracking during live typing.
        let deadline = ProcessInfo.processInfo.systemUptime + 0.3
        var timedOut = false
        pattern.enumerateMatches(in: text, options: [.reportProgress], range: NSRange(location: 0, length: text.utf16.count)) { hit, flags, stop in
            if flags.contains(.internalError) || (flags.contains(.progress) && ProcessInfo.processInfo.systemUptime > deadline) {
                timedOut = true
                stop.pointee = true
                return
            }
            if let hit { hits.append(hit) }
            if hits.count > limit { stop.pointee = true }
        }
        if timedOut { throw Failure.timeout }
        guard hits.count <= limit else { throw Failure.tooMany }
        return hits
    }

    public func replacement(_ template: String, for hit: NSTextCheckingResult, in text: NSString) throws -> String {
        var value = template
        if regex && template.contains("$") {
            var rest = template[...]
            value = ""
            while let char = rest.popFirst() {
                guard char == "$" else { value.append(char); continue }
                if rest.first == "$" { rest.removeFirst(); value.append("$"); continue }
                let digits = rest.prefix { $0.isASCII && $0.isNumber }
                guard !digits.isEmpty else { value.append("$"); continue }
                guard let index = Int(digits), index < hit.numberOfRanges else { throw Failure.invalidGroup }
                let range = hit.range(at: index)
                if range.location != NSNotFound { value += text.substring(with: range) }
                rest = rest.dropFirst(digits.count)
            }
        }
        guard preserve else { return value }
        let original = text.substring(with: hit.range)
        guard original.lowercased() != original.uppercased() else { return value }
        if original == original.uppercased() { return value.uppercased() }
        if original == original.lowercased() { return value.lowercased() }
        if original.first?.isUppercase == true, original.dropFirst().allSatisfy({ !$0.isUppercase }) {
            return value.prefix(1).uppercased() + value.dropFirst().lowercased()
        }
        return value
    }

    public struct File {
        public let url: URL
        public let original: String
        public let disk: String
        public let edits: [(NSRange, String)]

        public func validate(buffer: String?) throws {
            guard (buffer ?? disk).utf8.elementsEqual(original.utf8),
                  !url.isSymbolicLink, let now = try? String(contentsOf: url, encoding: .utf8),
                  now.utf8.elementsEqual(disk.utf8) else { throw Failure.changed }
        }
    }

    public func project(_ root: URL, buffers: [URL:String], replacement: String) throws -> [File] {
        guard let iter = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey],
                    options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { throw Failure.changed }
        let extensions: Set<String> = ["tex","ltx","bib","cls","sty","txt","md","py","json","yaml","sh","tikz","csv"]
        var files = [File]()
        var remaining = 10000
        for case let path as URL in iter {
            if path.isSymbolicLink { continue }
            if path.hasDirectoryPath && ["node_modules","__pycache__"].contains(path.lastPathComponent) {
                iter.skipDescendants()
                continue
            }
            let url = path.standardizedFileURL
            guard extensions.contains(url.pathExtension.lowercased()),
                  (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                  let disk = try? String(contentsOf: url, encoding: .utf8), !disk.utf8.contains(0) else { continue }
            let text = buffers[url] ?? disk
            let matches = try matches(text, limit: remaining)
            guard !matches.isEmpty else { continue }
            remaining -= matches.count
            let ns = text as NSString
            let edits = try matches.map { ($0.range, try self.replacement(replacement, for: $0, in: ns)) }
            files.append(File(url: url, original: text, disk: disk, edits: edits))
        }
        return files.sorted { $0.url.path < $1.url.path }
    }
}

private extension URL {
    var isSymbolicLink: Bool {
        (try? resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true
    }
}
