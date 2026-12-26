import Foundation

/// The markers follow the active TeX entry point. Manual choices affect navigation only.
public struct ProjectMarkers: Equatable {
    public var references = Set<URL>()
    public var figures = Set<URL>()
    public init() {}

    private static let command = try! NSRegularExpression(pattern:
        #"\\(bibliography|addbibresource|addglobalbib|addsectionbib|input|include|subfile|includegraphics|graphicspath)\*?\s*(?:\[[^\]]*\]\s*)*\{((?:[^{}]|\{[^{}]*\})*)\}"#)
    private static let directory = try! NSRegularExpression(pattern: #"\{([^{}]+)\}"#)

    static func graphicsPaths(in code: String) -> [String] {
        let ns = code as NSString
        return command.matches(in:code,range:NSRange(location:0,length:ns.length)).flatMap { m -> [String] in
            guard ns.substring(with:m.range(at:1)) == "graphicspath" else { return [] }
            return directory.matches(in:code,range:m.range(at:2)).map {
                ns.substring(with:$0.range(at:1)).trimmingCharacters(in:.whitespacesAndNewlines)
            }
        }
    }

    public static func detect(root: URL, main: URL, buffers: [URL:String] = [:]) -> ProjectMarkers {
        let root = root.standardizedFileURL, main = main.standardizedFileURL
        let base = main.deletingLastPathComponent()
        let allowed = root.resolvingSymlinksInPath().path + "/"
        let fm = FileManager.default
        var result = ProjectMarkers(), seen = Set<URL>()
        func withinProject(_ url: URL) -> Bool {
            url.path.hasPrefix(root.path + "/") && url.resolvingSymlinksInPath().path.hasPrefix(allowed)
        }
        func folder(_ url: URL) {
            let url = url.standardizedFileURL
            guard url.path != base.path, withinProject(url), (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { return }
            result.figures.insert(url)
        }
        func visit(_ url: URL) {
            guard withinProject(url), seen.insert(url).inserted,
                  let source = buffers[url] ?? (try? String(contentsOf: url, encoding: .utf8)) else { return }
            let code = ManuscriptInspector.masked(source) as NSString
            let range = NSRange(location: 0, length: code.length)
            for m in command.matches(in: code as String, range: range) {
                let name = code.substring(with: m.range(at: 1))
                let value = code.substring(with: m.range(at: 2))
                if name == "graphicspath" {
                    let dirs = directory.matches(in: value, range: NSRange(location: 0, length: value.utf16.count))
                    for dir in dirs {
                        let path = (value as NSString).substring(with: dir.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                        folder(base.appendingPathComponent(path, isDirectory: true))
                    }
                    continue
                }
                for part in name == "bibliography" ? value.components(separatedBy: ",") : [value] {
                    let path = part.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"")))
                    guard !path.isEmpty, !path.hasPrefix("/"), !path.contains("\\") else { continue }
                    // TeX resolves ordinary paths relative to the main file's working directory.
                    var target = base.appendingPathComponent(path).standardizedFileURL
                    switch name {
                    case "input", "include", "subfile":
                        if target.pathExtension.isEmpty { target.appendPathExtension("tex") }
                        if !fm.fileExists(atPath: target.path) {
                            target = url.deletingLastPathComponent().appendingPathComponent(path).standardizedFileURL
                            if target.pathExtension.isEmpty { target.appendPathExtension("tex") }
                        }
                        visit(target)
                    case "includegraphics":
                        if path.contains("/") { folder(target.deletingLastPathComponent()) }
                    default:
                        if target.pathExtension.lowercased() != "bib" { target.appendPathExtension("bib") }
                        if withinProject(target), (try? target.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                            result.references.insert(target)
                        }
                    }
                }
            }
        }
        visit(main)
        return result
    }
}

public enum ProjectMarker: String, CaseIterable {
    case main = "MAIN", reference = "REF", figure = "FIG"
}

public struct MarkerPreferences {
    private let defaults: UserDefaults
    private let root: URL
    private let key: String
    public init(root: URL, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.root = root.standardizedFileURL
        self.key = "LumenTex.markers." + ManuscriptHistory.digest(Data(root.standardizedFileURL.path.utf8))
    }
    private func storageKey(_ role: ProjectMarker, _ main: URL?) -> String {
        let scope = role == .main ? "" : (main?.standardizedFileURL.path ?? "")
        return key + "." + role.rawValue + "." + ManuscriptHistory.digest(Data(scope.utf8))
    }
    public func set(_ role: ProjectMarker, main: URL?, to url: URL?) {
        let k = storageKey(role, main)
        guard let path = url?.standardizedFileURL.path else { defaults.removeObject(forKey: k); return }
        guard path.hasPrefix(root.path + "/") else { return }
        defaults.set(String(path.dropFirst(root.path.count + 1)), forKey: k)
    }
    public func selected(_ role: ProjectMarker, main: URL?) -> URL? {
        guard let path = defaults.string(forKey: storageKey(role, main)) else { return nil }
        let url = root.appendingPathComponent(path).standardizedFileURL
        guard url.path.hasPrefix(root.path + "/"),
              url.resolvingSymlinksInPath().path.hasPrefix(root.resolvingSymlinksInPath().path + "/"),
              let values = try? url.resourceValues(forKeys: [.isDirectoryKey,.isRegularFileKey]) else { return nil }
        switch role {
        case .main: return values.isRegularFile == true && url.pathExtension.lowercased() == "tex" ? url : nil
        case .reference: return values.isDirectory == true || (values.isRegularFile == true && url.pathExtension.lowercased() == "bib") ? url : nil
        case .figure: return values.isDirectory == true ? url : nil
        }
    }
    public func resolved(_ detected: ProjectMarkers, main: URL?) -> ProjectMarkers {
        var result = detected
        if let ref = selected(.reference, main: main) { result.references = [ref] }
        if let fig = selected(.figure, main: main) { result.figures = [fig] }
        return result
    }
}
