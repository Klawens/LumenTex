import Foundation
import CryptoKit

public struct ManuscriptVersion: Codable, Identifiable, Equatable {
    public let id: UUID
    public let date: Date
    public let title: String
    public let main: String?
    public let engine: String
    public let milestone: Bool
    public let build: Bool
    public var files: [String: String]
    public var output: String? { main.map { ($0 as NSString).deletingPathExtension + ".pdf" } }
    public var pdf: String? { output.flatMap { files[$0] } }
    public var inputs: [String: String] { files.filter { $0.key != output } }
}

public struct ManuscriptError: LocalizedError {
    public let errorDescription: String?
    public init(_ message: String) { errorDescription = message }
}

/// Use from one serial queue. Content objects are immutable and shared across versions.
public final class ManuscriptHistory {
    private struct Catalog: Codable {
        var versions: [ManuscriptVersion] = []
        var baseline: ManuscriptVersion?
    }
    private let fm = FileManager.default
    public let root: URL
    public let directory: URL
    private var indexURL: URL { directory.appendingPathComponent("history.json") }
    private var objects: URL { directory.appendingPathComponent("objects") }
    public var enabled: Bool { fm.fileExists(atPath: indexURL.path) }
    private var cache: [URL: (FileFingerprint, String)] = [:]

    public init(root: URL, library: URL? = nil) {
        self.root = root.standardizedFileURL
        let base = library ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LumenTex/History")
        directory = base.appendingPathComponent(Self.digest(Data(self.root.path.utf8)))
    }

    public static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func load() throws -> Catalog {
        guard enabled else { return Catalog() }
        return try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: indexURL))
    }

    private func commit(_ catalog: Catalog) throws {
        try fm.createDirectory(at: objects, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(catalog).write(to: indexURL, options: .atomic)
    }

    public func versions() throws -> [ManuscriptVersion] { try load().versions }
    public func baseline() throws -> ManuscriptVersion? { try load().baseline }

    private func store(_ bytes: Data) throws -> String {
        let hash = Self.digest(bytes)
        let url = objects.appendingPathComponent(hash)
        if !fm.fileExists(atPath: url.path) { try bytes.write(to: url, options: .atomic) }
        return hash
    }

    public func data(_ hash: String) throws -> Data {
        guard hash.count == 64, hash.allSatisfy(\.isHexDigit) else { throw ManuscriptError("Invalid history object.") }
        let bytes = try Data(contentsOf: objects.appendingPathComponent(hash), options: .mappedIfSafe)
        guard Self.digest(bytes) == hash else { throw ManuscriptError("History verification failed. No restore was attempted.") }
        return bytes
    }

    public static func isText(_ path: String) -> Bool {
        ["tex","ltx","bib","sty","cls","bst","bbx","cbx","dbx","tikz","pgf","def","cfg","clo","ist","bbl","csv","tsv","dat","txt","md"].contains((path as NSString).pathExtension.lowercased())
    }
    private static func tracks(_ path: String) -> Bool {
        isText(path) || ["png","jpg","jpeg","webp","tiff","tif","svg","eps","pdf","bmp","otf","ttf"].contains((path as NSString).pathExtension.lowercased())
    }

    // Do not follow symlinks on restoration, including a replaced parent directory.
    private func target(_ path: String) throws -> URL {
        var url = root
        guard Self.tracks(path) else { throw ManuscriptError("Unsupported file type.") }
        for part in path.components(separatedBy: "/") {
            guard !part.isEmpty, !part.hasPrefix("."), part != "node_modules" else { throw ManuscriptError("Invalid project path.") }
            url.appendPathComponent(part)
            if (try? fm.destinationOfSymbolicLink(atPath: url.path)) != nil {
                throw ManuscriptError("Refusing to replace a symbolic link at \(path).")
            }
        }
        return url
    }

    public func capture(_ title: String, main: String?, engine: String, milestone: Bool = false,
                        staging: URL? = nil, refresh: Bool = false) throws -> ManuscriptVersion {
        let source = (staging ?? root).standardizedFileURL
        var catalog = try load()
        try fm.createDirectory(at: objects, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var readError: Error?
        guard let walker = fm.enumerator(at: source, includingPropertiesForKeys: [.isRegularFileKey,.isSymbolicLinkKey],
                                        options: [.skipsHiddenFiles,.skipsPackageDescendants],
                                        errorHandler: { _, error in readError = error; return false }) else {
            throw ManuscriptError("Unable to read the project.")
        }
        var files = [String: String]()
        for case let url as URL in walker {
            if url.lastPathComponent == "node_modules" || url.standardizedFileURL == directory {
                walker.skipDescendants()
                continue
            }
            let info = try url.resourceValues(forKeys: [.isRegularFileKey,.isSymbolicLinkKey])
            guard info.isRegularFile == true, info.isSymbolicLink != true, Self.tracks(url.path) else { continue }
            let path = String(url.standardizedFileURL.path.dropFirst(source.path.count + 1))
            if staging != nil, url.pathExtension == "bbl", !fm.fileExists(atPath: root.appendingPathComponent(path).path) { continue }
            guard let fp = FileFingerprint.capture(at: url) else { throw ManuscriptError("File changed while reading \(path).") }
            if !refresh, !Self.isText(path), let (known, hash) = cache[url], fp == known,
               fm.fileExists(atPath: objects.appendingPathComponent(hash).path) {
                files[path] = hash
            } else {
                let bytes = try Data(contentsOf: url)
                guard fp == FileFingerprint.capture(at: url) else { throw ManuscriptError("File changed while reading \(path).") }
                let hash = try store(bytes)
                files[path] = hash
                cache[url] = (fp, hash)
            }
        }
        if let error = readError { throw error }
        let last = catalog.versions.first
        if !milestone, let last, files == last.files, main == last.main, engine == last.engine,
           staging == nil || last.build { return last }
        let version = ManuscriptVersion(id: UUID(), date: Date(), title: title, main: main, engine: engine,
                                        milestone: milestone, build: staging != nil, files: files)
        if catalog.baseline == nil { catalog.baseline = version }
        catalog.versions.insert(version, at: 0)
        // Keep named milestones, recent revisions and the latest ten builds.
        var automatic = 0, builds = 0
        let count = catalog.versions.count
        catalog.versions = catalog.versions.filter { item in
            if item.milestone { return true }
            automatic += 1
            if item.build { builds += 1 }
            return automatic <= 60 || (item.build && builds <= 10)
        }
        try commit(catalog)
        if catalog.versions.count < count {
            var keep = Set(catalog.versions.flatMap { $0.files.values })
            if let base = catalog.baseline { keep.formUnion(base.files.values) }
            for hash in (try? fm.contentsOfDirectory(atPath: objects.path)) ?? []
                where hash.count == 64 && hash.allSatisfy(\.isHexDigit) && !keep.contains(hash) {
                try? fm.removeItem(at: objects.appendingPathComponent(hash))
            }
        }
        return version
    }

    public func texts(_ version: ManuscriptVersion) throws -> [String: String] {
        var result = [String: String]()
        for (path, hash) in version.files where ["tex","ltx","bib"].contains((path as NSString).pathExtension.lowercased()) {
            let bytes = try data(hash)
            result[path] = String(data: bytes, encoding: .utf8)
        }
        return result
    }

    public func verify(_ expected: ManuscriptVersion, paths: [String]) throws {
        for path in paths {
            let url = try target(path)
            let hash = fm.fileExists(atPath: url.path) ? Self.digest(try Data(contentsOf: url)) : nil
            guard expected.files[path] == hash else { throw ManuscriptError("\(path) changed on disk. Refresh before continuing.") }
        }
    }

    public func accept(_ change: SourceChange?, from base: ManuscriptVersion, current: ManuscriptVersion) throws {
        var catalog = try load()
        guard catalog.baseline == base else { throw ManuscriptError("The review baseline changed. Refresh first.") }
        if let change {
            guard change.oldHash == base.files[change.path], change.newHash == current.files[change.path] else {
                throw ManuscriptError("The selected change is out of date. Refresh first.")
            }
            try verify(current, paths: [change.path])
            var next = base
            if let text = change.applying(toOld: true) {
                next.files[change.path] = try store(Data(text.utf8))
            } else {
                next.files[change.path] = current.files[change.path]
            }
            catalog.baseline = next
        } else {
            try verify(current, paths: Array(Set(base.files.keys).union(current.files.keys)))
            catalog.baseline = current
        }
        try commit(catalog)
    }

    /// Every write is preceded by a recoverable disk checkpoint. A stale file aborts the batch.
    public func replace(_ edits: [String: Data], expected: ManuscriptVersion, reason: String) throws {
        guard !edits.isEmpty else { return }
        let paths = edits.keys.sorted()
        try verify(expected, paths: paths)
        let backup = try capture("Before " + reason, main: expected.main, engine: expected.engine, milestone: true, refresh: true)
        guard paths.allSatisfy({ backup.files[$0] == expected.files[$0] }) else {
            throw ManuscriptError("The project changed while preparing the recovery version. Refresh before retrying.")
        }
        try verify(expected, paths: paths)
        var completed: [String] = []
        do {
            for path in paths {
                let url = try target(path)
                try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                let bytes = edits[path]!
                var coordinationError: NSError?
                var failure: Error?
                NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { location in
                    do {
                        try self.verify(expected, paths: [path])
                        try bytes.write(to: location, options: .atomic)
                    } catch { failure = error }
                }
                if let error = failure { throw error }
                if let error = coordinationError { throw error }
                completed.append(path)
            }
        } catch {
            for path in completed.reversed() {
                guard let url = try? target(path) else { continue }
                var coordinationError: NSError?
                NSFileCoordinator().coordinate(writingItemAt:url, options:.forReplacing, error:&coordinationError) { location in
                    guard let written = try? Data(contentsOf:location), written == edits[path] else { return }
                    if let old = backup.files[path] {
                        try? self.data(old).write(to:location,options:.atomic)
                    } else {
                        // Roll back only a file created by this batch that still matches its output.
                        try? self.fm.removeItem(at:location)
                    }
                }
            }
            throw ManuscriptError("\(error.localizedDescription) Check the saved ‘Before \(reason)’ milestone before retrying.")
        }
        _ = try capture(reason.capitalized, main: expected.main, engine: expected.engine, refresh: true)
    }

    public func restore(_ version: ManuscriptVersion, paths: [String], expected: ManuscriptVersion) throws {
        var edits = [String: Data]()
        for path in paths where version.files[path] != expected.files[path] {
            if let hash = version.files[path] { edits[path] = try data(hash) }
        }
        try replace(edits, expected: expected, reason: "restore")
    }

    public func reject(_ change: SourceChange, current: ManuscriptVersion) throws {
        guard current.files[change.path] == change.newHash else {
            throw ManuscriptError("The selected change is out of date. Refresh first.")
        }
        if let text = change.applying(toOld: false) {
            try replace([change.path: Data(text.utf8)], expected: current, reason: "reject change")
        } else if let hash = change.oldHash {
            try replace([change.path: try data(hash)], expected: current, reason: "restore file")
        } else {
            let url = try target(change.path)
            try verify(current, paths: [change.path])
            _ = try capture("Before moving \(change.path) to Trash", main: current.main, engine: current.engine, milestone: true, refresh: true)
            try verify(current, paths: [change.path])
            try fm.trashItem(at: url, resultingItemURL: nil)
            _ = try capture("Removed added file", main: current.main, engine: current.engine)
        }
    }
}
