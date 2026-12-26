import Foundation

/// Confined to the window's serial indexing queue.
public final class ProjectIndex {
    private struct Entry {
        let fingerprint: FileFingerprint
        let citations: [BibEntry]
        let labels: [String]
    }
    private var files: [URL: Entry] = [:]
    public init() {}

    public func refresh(root: URL, invalidating: Set<URL> = []) ->
        (citations: [BibEntry], labels: [String], figures: [String], sources: [String]) {
        var next: [URL: Entry] = [:]
        var figures = [String](), sources = [String]()
        var citations = [String: BibEntry](), labels = Set<String>()
        let intel = LaTeXIntelligence.shared
        let prefix = root.standardizedFileURL.path + "/"
        let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil,
                                                    options: [.skipsHiddenFiles, .skipsPackageDescendants])
        while let item = walker?.nextObject() as? URL {
            if item.lastPathComponent == "node_modules" { walker?.skipDescendants(); continue }
            let url = item.standardizedFileURL
            let path = String(url.path.dropFirst(prefix.count))
            let ext = url.pathExtension.lowercased()
            let kind = FileKind.detect(for: url)
            if kind == .image || kind == .pdf { figures.append(path) }
            guard ext == "tex" || ext == "bib", let fp = FileFingerprint.capture(at: url) else { continue }
            if ext == "tex" { sources.append((path as NSString).deletingPathExtension) }
            let row: Entry
            if let old = files[url], old.fingerprint == fp, !invalidating.contains(url) {
                row = old
            } else {
                row = Entry(fingerprint: fp, citations: ext == "bib" ? intel.parseBibFiles([url]) : [],
                            labels: ext == "tex" ? intel.parseLabelFiles([url]) : [])
            }
            next[url] = row
            for citation in row.citations { citations[citation.key] = citation }
            labels.formUnion(row.labels)
        }
        files = next
        return (citations.values.sorted { $0.key < $1.key }, labels.sorted(), figures.sorted(), sources.sorted())
    }
}
