import Foundation

// MARK: - Compiler Engine

public enum TeXEngine: String, CaseIterable, Codable {
    case pdflatex = "pdflatex"
    case xelatex = "xelatex"
    case lualatex = "lualatex"
    case latexmk = "latexmk"
    case tectonic = "tectonic"

    public var displayName: String {
        switch self {
        case .pdflatex: return "pdfLaTeX (Auto BibTeX/Biber)"
        case .xelatex: return "XeLaTeX (Auto BibTeX/Biber)"
        case .lualatex: return "LuaLaTeX (Auto BibTeX/Biber)"
        case .latexmk: return "latexmk (PDF)"
        case .tectonic: return "Tectonic"
        }
    }

    public var shortName: String {
        switch self {
        case .pdflatex: return "pdfLaTeX"
        case .xelatex: return "XeLaTeX"
        case .lualatex: return "LuaLaTeX"
        case .latexmk: return "latexmk"
        case .tectonic: return "Tectonic"
        }
    }

    public var executableName: String {
        rawValue
    }
}

// MARK: - File Kinds

public enum FileKind: Equatable {
    case latex
    case bibtex
    case texAuxOrLog
    case markdown
    case python
    case json
    case yaml
    case shell
    case plainText
    case pdf
    case image
    case unknown

    public static func detect(for url: URL) -> FileKind {
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "tex", "sty", "cls", "ltx", "dtx", "ins", "tikz", "pgf":
            return .latex
        case "bib", "bst", "bbx", "cbx":
            return .bibtex
        case "log", "aux", "toc", "lof", "lot", "bbl", "blg", "fls", "out", "nav", "snm", "vrb", "bcf":
            return .texAuxOrLog
        case "md", "markdown":
            return .markdown
        case "py":
            return .python
        case "json":
            return .json
        case "yml", "yaml":
            return .yaml
        case "sh", "zsh", "bash":
            return .shell
        case "txt", "csv", "tsv", "cfg", "ini", "makefile", "mk", "gitignore", "latexmkrc":
            return .plainText
        case "pdf":
            return .pdf
        case "png", "jpg", "jpeg", "gif", "tiff", "tif", "bmp", "webp", "heic", "svg", "eps":
            return .image
        default:
            let name = url.lastPathComponent.lowercased()
            if name == "makefile" || name == ".latexmkrc" || name == "latexmkrc" {
                return .plainText
            }
            return .unknown
        }
    }

    public var opensInPreviewPane: Bool {
        self == .pdf || self == .image
    }

    public var isEditableText: Bool {
        switch self {
        case .latex, .bibtex, .texAuxOrLog, .markdown, .python, .json, .yaml, .shell, .plainText:
            return true
        case .pdf, .image, .unknown:
            return false
        }
    }

    public static let buildArtifactExtensions: Set<String> = [
        "aux", "log", "fls", "fdb_latexmk", "synctex", "out", "toc",
        "lof", "lot", "lol", "loa", "nav", "snm", "vrb", "blg", "bcf",
        "idx", "ilg", "ind", "acn", "acr", "alg", "glg", "glo", "gls",
        "ist", "xdv", "dvi", "thm", "bbl", "brf", "spl", "tdo", "mw",
        "xwm", "run", "nlo", "nls", "pyg", "bak"
    ]

    public static func isBuildArtifact(_ url: URL) -> Bool {
        let name = url.lastPathComponent.lowercased()
        if name.hasSuffix(".synctex.gz") || name.hasSuffix(".synctex(busy)") || name.hasSuffix(".run.xml") || name.hasSuffix(".fdb_latexmk") {
            return true
        }
        let ext = url.pathExtension.lowercased()
        if ext == "xml" || ext == "gz" { return false }
        return buildArtifactExtensions.contains(ext)
    }
}

// MARK: - Project File Tree Node

public final class ProjectFileNode {
    public let url: URL
    public let name: String
    public let isDirectory: Bool
    public let kind: FileKind
    public var children: [ProjectFileNode]

    public init(url: URL, isDirectory: Bool, children: [ProjectFileNode] = []) {
        self.url = url
        self.name = url.lastPathComponent
        self.isDirectory = isDirectory
        self.kind = isDirectory ? .unknown : FileKind.detect(for: url)
        self.children = children
    }
}

// MARK: - Document Outline Item

public struct OutlineItem: Equatable {
    public let title: String
    public let level: Int
    public let lineNumber: Int
    public let command: String

    public init(title: String, level: Int, lineNumber: Int, command: String) {
        self.title = title
        self.level = level
        self.lineNumber = lineNumber
        self.command = command
    }
}

// MARK: - Build Diagnostic

public struct BuildDiagnostic: Equatable, Identifiable {
    public enum Severity: String {
        case error
        case warning
        case info
    }

    public let id = UUID()
    public let severity: Severity
    public let fileURL: URL?
    public let fileDisplay: String
    public let line: Int?
    public let message: String

    public init(severity: Severity, fileURL: URL?, fileDisplay: String, line: Int?, message: String) {
        self.severity = severity
        self.fileURL = fileURL
        self.fileDisplay = fileDisplay
        self.line = line
        self.message = message
    }
}

// MARK: - Build Result

public struct BuildResult {
    public let success: Bool
    public let cancelled: Bool
    public let engine: TeXEngine
    public let mainTexURL: URL
    public let outputPDFURL: URL?
    public let stagingDirectory: URL
    public let stagingMainTexRelativePath: String
    public let stagingPDFURL: URL?
    public let logOutput: String
    public let diagnostics: [BuildDiagnostic]
    public let missingFiles: [String]
    public let duration: TimeInterval
    public let summaryMessage: String

    public init(
        success: Bool,
        cancelled: Bool = false,
        engine: TeXEngine,
        mainTexURL: URL,
        outputPDFURL: URL?,
        stagingDirectory: URL,
        stagingMainTexRelativePath: String,
        stagingPDFURL: URL?,
        logOutput: String,
        diagnostics: [BuildDiagnostic],
        missingFiles: [String] = [],
        duration: TimeInterval,
        summaryMessage: String
    ) {
        self.success = success
        self.cancelled = cancelled
        self.engine = engine
        self.mainTexURL = mainTexURL
        self.outputPDFURL = outputPDFURL
        self.stagingDirectory = stagingDirectory
        self.stagingMainTexRelativePath = stagingMainTexRelativePath
        self.stagingPDFURL = stagingPDFURL
        self.logOutput = logOutput
        self.diagnostics = diagnostics
        self.missingFiles = missingFiles
        self.duration = duration
        self.summaryMessage = summaryMessage
    }

    public func shouldRevealOutput(automatic: Bool, superseded: Bool) -> Bool {
        guard !cancelled, !superseded else { return false }
        return !success || (!automatic && errorCount > 0)
    }

    public var errorCount: Int {
        diagnostics.filter { $0.severity == .error }.count
    }

    public var warningCount: Int {
        diagnostics.filter { $0.severity == .warning }.count
    }
}

// MARK: - Typography Preferences (Claude / Nature Editorial)

public enum UIFontStyle: String, CaseIterable, Codable {
    case claudeEditorial = "claude_editorial"
    case appleClean = "apple_clean"

    public var displayName: String {
        switch self {
        case .claudeEditorial: return "Editorial Serif (Claude / Nature)"
        case .appleClean: return "Apple Clean Sans (SF Pro)"
        }
    }
}

public enum EditorFontFamily: String, CaseIterable, Codable {
    case charterSerif = "Charter"
    case newYorkSerif = "NewYork"
    case sfMono = "SF Mono"
    case menlo = "Menlo"
    case georgiaSerif = "Georgia"
    case ptMono = "PT Mono"

    public var displayName: String {
        switch self {
        case .charterSerif: return "Charter Serif (Claude Style)"
        case .newYorkSerif: return "Apple New York Serif"
        case .sfMono: return "SF Mono (Apple Code)"
        case .menlo: return "Menlo (Classic Code)"
        case .georgiaSerif: return "Georgia (Journal Serif)"
        case .ptMono: return "PT Mono (Technical)"
        }
    }
}

// MARK: - App Settings

public final class AppSettings {
    public static let shared = AppSettings()

    private let defaults: UserDefaults
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private enum Keys {
        static let customTeXBinPath = "LumenTex.customTeXBinPath"
        static let defaultEngine = "LumenTex.defaultEngine"
        static let editorFontSize = "LumenTex.editorFontSize"
        static let editorFontName = "LumenTex.editorFontName"
        static let uiFontSize = "LumenTex.uiFontSize"
        static let uiFontStyle = "LumenTex.uiFontStyle"
        static let softWrap = "LumenTex.softWrap"
        static let compileOnSave = "LumenTex.compileOnSave"
        static let showAuxFiles = "LumenTex.showAuxFiles"
        static let recentProjects = "LumenTex.recentProjects"
        static let editorThemeID = "LumenTex.editorThemeID"
        static let spellCheckEnabled = "LumenTex.spellCheckEnabled"
    }

    public static let didChangeNotification = Notification.Name("LumenTex.AppSettingsDidChange")

    public var customTeXBinPath: String {
        get { defaults.string(forKey: Keys.customTeXBinPath) ?? "" }
        set {
            defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.customTeXBinPath)
            NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
        }
    }

    public var defaultEngine: TeXEngine {
        get {
            if let raw = defaults.string(forKey: Keys.defaultEngine),
               let engine = TeXEngine(rawValue: raw) {
                return engine
            }
            return .pdflatex
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.defaultEngine)
            NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
        }
    }

    public var editorFontSize: CGFloat {
        get {
            let val = defaults.double(forKey: Keys.editorFontSize)
            return val >= 10 && val <= 32 ? CGFloat(val) : 15.5
        }
        set {
            let clamped = min(max(newValue, 10), 32)
            defaults.set(Double(clamped), forKey: Keys.editorFontSize)
            NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
        }
    }

    public var editorFontFamily: EditorFontFamily {
        get {
            if let raw = defaults.string(forKey: Keys.editorFontName),
               let fam = EditorFontFamily(rawValue: raw) {
                return fam
            }
            return .charterSerif
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.editorFontName)
            NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
        }
    }

    public var editorFontName: String {
        get { editorFontFamily.rawValue }
        set {
            defaults.set(newValue, forKey: Keys.editorFontName)
            NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
        }
    }

    public var uiFontSize: CGFloat {
        get {
            let val = defaults.double(forKey: Keys.uiFontSize)
            return val >= 10.5 && val <= 18 ? CGFloat(val) : 13.0
        }
        set {
            let clamped = min(max(newValue, 10.5), 18)
            defaults.set(Double(clamped), forKey: Keys.uiFontSize)
            NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
        }
    }

    public var uiFontStyle: UIFontStyle {
        get {
            if let raw = defaults.string(forKey: Keys.uiFontStyle),
               let style = UIFontStyle(rawValue: raw) {
                return style
            }
            return .appleClean
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.uiFontStyle)
            NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
        }
    }

    public var softWrap: Bool {
        get {
            if defaults.object(forKey: Keys.softWrap) == nil { return true }
            return defaults.bool(forKey: Keys.softWrap)
        }
        set {
            defaults.set(newValue, forKey: Keys.softWrap)
            NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
        }
    }

    public var compileOnSave: Bool {
        get { defaults.bool(forKey: Keys.compileOnSave) }
        set {
            defaults.set(newValue, forKey: Keys.compileOnSave)
            NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
        }
    }

    public var showAuxFiles: Bool {
        get { defaults.bool(forKey: Keys.showAuxFiles) }
        set {
            defaults.set(newValue, forKey: Keys.showAuxFiles)
            NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
        }
    }

    public var editorThemeID: EditorThemeID {
        get {
            if let raw = defaults.string(forKey: Keys.editorThemeID),
               let id = EditorThemeID(rawValue: raw) {
                return id
            }
            return .oneDarkPro
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.editorThemeID)
            NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
        }
    }

    public var spellCheckEnabled: Bool {
        get {
            if defaults.object(forKey: Keys.spellCheckEnabled) == nil { return true }
            return defaults.bool(forKey: Keys.spellCheckEnabled)
        }
        set {
            defaults.set(newValue, forKey: Keys.spellCheckEnabled)
            NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
        }
    }

    public var recentProjectPaths: [String] {
        get { defaults.stringArray(forKey: Keys.recentProjects) ?? [] }
        set {
            defaults.set(Array(newValue.prefix(10)), forKey: Keys.recentProjects)
        }
    }

    public func addRecentProject(_ url: URL) {
        let path = url.standardizedFileURL.path
        var list = recentProjectPaths.filter { $0 != path }
        list.insert(path, at: 0)
        recentProjectPaths = Array(list.prefix(10))
    }
}
