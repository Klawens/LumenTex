import Foundation

public enum ProjectScanner {
    private static let ignoredNames: Set<String> = [
        ".git", ".svn", ".hg", ".DS_Store", "node_modules", ".Trash"
    ]

    /// Builds a sorted file tree for the given project folder.
    /// When `showAuxFiles` is true and `shadowStagingURL` contains build artifacts (`.aux`, `.log`, `.bbl`, etc.),
    /// appends a collapsible `Build Artifacts` virtual folder so shadow-compiled artifacts can be inspected directly.
    public static func scanProjectTree(
        at rootURL: URL,
        showAuxFiles: Bool,
        shadowStagingURL: URL? = nil
    ) -> [ProjectFileNode] {
        var nodes = scanChildren(of: rootURL, showAuxFiles: showAuxFiles)

        if showAuxFiles, let staging = shadowStagingURL, FileManager.default.fileExists(atPath: staging.path) {
            let artifactNodes = scanBuildArtifactsOnly(in: staging)
            if !artifactNodes.isEmpty {
                let virtualFolder = ProjectFileNode(
                    url: staging,
                    isDirectory: true,
                    children: artifactNodes
                )
                nodes.append(virtualFolder)
            }
        }
        return nodes
    }

    private static func scanBuildArtifactsOnly(in dirURL: URL) -> [ProjectFileNode] {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: dirURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var items: [ProjectFileNode] = []
        for url in urls {
            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDir {
                let sub = scanBuildArtifactsOnly(in: url)
                if !sub.isEmpty {
                    items.append(ProjectFileNode(url: url, isDirectory: true, children: sub))
                }
            } else if FileKind.isBuildArtifact(url) {
                items.append(ProjectFileNode(url: url, isDirectory: false))
            }
        }
        items.sort { a, b in
            if a.isDirectory != b.isDirectory { return a.isDirectory }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
        return items
    }

    private static func scanChildren(of dirURL: URL, showAuxFiles: Bool) -> [ProjectFileNode] {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: dirURL,
            includingPropertiesForKeys: [.isDirectoryKey, .isHiddenKey],
            options: []
        ) else {
            return []
        }

        var nodes: [ProjectFileNode] = []
        for url in urls {
            let name = url.lastPathComponent
            if ignoredNames.contains(name) { continue }
            if name.hasPrefix(".") && name != ".latexmkrc" && name != ".gitignore" { continue }

            let vals = try? url.resourceValues(forKeys: [.isDirectoryKey])
            let isDir = vals?.isDirectory ?? false

            if isDir {
                let children = scanChildren(of: url, showAuxFiles: showAuxFiles)
                nodes.append(ProjectFileNode(url: url, isDirectory: true, children: children))
            } else {
                if !showAuxFiles && FileKind.isBuildArtifact(url) {
                    continue
                }
                nodes.append(ProjectFileNode(url: url, isDirectory: false))
            }
        }

        // Sort: folders first, then files alphabetically (case-insensitive)
        nodes.sort { a, b in
            if a.isDirectory != b.isDirectory {
                return a.isDirectory
            }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
        return nodes
    }

    /// Finds all `.tex` files in the project (excluding hidden/ignored folders).
    public static func findAllTexFiles(in rootURL: URL) -> [URL] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            return []
        }

        var texFiles: [URL] = []
        for case let url as URL in enumerator {
            if ignoredNames.contains(url.lastPathComponent) {
                enumerator.skipDescendants()
                continue
            }
            if url.pathExtension.lowercased() == "tex", (try? url.resourceValues(forKeys:[.isDirectoryKey]).isDirectory) != true {
                texFiles.append(url.standardizedFileURL)
            }
        }
        return texFiles.sorted { $0.path.localizedCaseInsensitiveCompare($1.path) == .orderedAscending }
    }

    /// Automatically chooses the best candidate Main `.tex` file in a project folder.
    /// Prefers root-level `.tex` files containing `\documentclass` and `\begin{document}`,
    /// prioritizing common names like `main.tex`, `paper.tex`, `thesis.tex`, `manuscript.tex`.
    public static func detectMainTexFile(in rootURL: URL) -> URL? {
        return detectMainTexFile(in:rootURL, candidates:findAllTexFiles(in:rootURL))
    }

    public static func detectMainTexFile(in rootURL: URL, candidates texFiles: [URL]) -> URL? {
        guard !texFiles.isEmpty else { return nil }

        let stdRoot = rootURL.standardizedFileURL.path
        let preferredNames = ["main.tex", "paper.tex", "manuscript.tex", "thesis.tex", "document.tex", "report.tex", "article.tex"]

        func score(_ url: URL) -> Int {
            var s = 0
            let isRootLevel = url.deletingLastPathComponent().standardizedFileURL.path == stdRoot
            if isRootLevel { s += 50 }
            let lower = url.lastPathComponent.lowercased()
            if let idx = preferredNames.firstIndex(of: lower) {
                s += (30 - idx * 3)
            }
            if let content = try? String(contentsOf: url, encoding: .utf8) {
                if content.contains("\\documentclass") || content.contains("\\begin{document}") {
                    let code = content.contains("%") ? ManuscriptInspector.masked(content) : content
                    if code.contains("\\documentclass") { s += 100 }
                    if code.contains("\\begin{document}") { s += 100 }
                }
            }
            return s
        }

        return texFiles.map { ($0,score($0)) }.max { $0.1 < $1.1 }?.0
    }

    /// Extracts `\part`, `\chapter`, `\section`, `\subsection`, `\subsubsection`, `\paragraph` headings from LaTeX source.
    public static func extractOutline(from latexSource: String) -> [OutlineItem] {
        TeXStructure(latexSource, includeFolds: false).outline
    }
}
