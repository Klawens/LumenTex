import Foundation
import CryptoKit

public final class ShadowBuildEngine {
    public let cacheBaseURL: URL
    private let lock = NSLock()
    private var activeProcess: Process?
    private var isCancelled = false
    private var previewBuffers: [URL:String]?

    /// Only the disposable engine inside this method sees the proposed source.
    public static func preview(root: URL, main: URL, buffers: [URL:String], engine: TeXEngine,
                               customPath: String? = nil, onStart: (ShadowBuildEngine) -> Void = { _ in }) throws -> Data {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("LumenCandidate-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: temp) }
        _ = try CodexDraft.relative(main, root:root)
        let isolated = ShadowBuildEngine(cacheBaseURL: temp)
        isolated.previewBuffers = buffers
        onStart(isolated)
        let result = isolated.compile(projectRoot: root, mainTexURL: main, engine: engine, customTeXBinPath: customPath)
        guard result.success, let pdf = result.outputPDFURL else {
            let reason = result.diagnostics.first { $0.severity == .error }?.message ?? result.summaryMessage
            throw ManuscriptError("Candidate PDF · " + String(reason.prefix(280)))
        }
        return try Data(contentsOf: pdf)
    }

    public init(cacheBaseURL: URL? = nil) {
        if let custom = cacheBaseURL {
            self.cacheBaseURL = custom
        } else {
            let defaultCache = FileManager.default
                .urls(for: .cachesDirectory, in: .userDomainMask)
                .first?
                .appendingPathComponent("LumenTex/builds", isDirectory: true)
                ?? URL(fileURLWithPath: "/tmp/lumentex-builds", isDirectory: true)

            // Guarantee the staging root itself never contains TeX-hostile characters
            if Self.isSafeTeXPath(defaultCache.path) {
                self.cacheBaseURL = defaultCache
            } else {
                self.cacheBaseURL = URL(fileURLWithPath: "/tmp/lumentex-builds", isDirectory: true)
            }
        }
    }

    public static func isSafeTeXPath(_ path: String) -> Bool {
        let forbidden = CharacterSet(charactersIn: " ~#%&$@^`{}[]'\"\\")
        return path.rangeOfCharacter(from: forbidden) == nil && path.allSatisfy(\.isASCII)
    }

    /// Computes a deterministic, pure-ASCII, symbol-free staging directory for any project folder
    /// (including iCloud `com~apple~CloudDocs` and Google Drive `GoogleDrive-user@gmail.com/My Drive`).
    public func stagingDirectory(for projectRoot: URL) -> URL {
        let canonical = projectRoot.standardizedFileURL.path
        let digest = SHA256.hash(data: Data(canonical.utf8))
        let hex = digest.prefix(8).map { String(format: "%02x", $0) }.joined()
        return cacheBaseURL
            .appendingPathComponent("proj_\(hex)", isDirectory: true)
            .appendingPathComponent("src", isDirectory: true)
    }

    public func cleanStagingDirectory(for projectRoot: URL) throws {
        let dir = stagingDirectory(for: projectRoot).deletingLastPathComponent()
        if FileManager.default.fileExists(atPath: dir.path) {
            try FileManager.default.removeItem(at: dir)
        }
    }

    /// One-click cleanup: removes both the local shadow build cache AND all residual compiled files
    /// whose base name matches a sibling TeX source.
    /// inside `projectRoot`, while strictly preserving `.tex`, `.bib`, `.pdf`, `.sty`, `.cls`, figures, and `.git`.
    /// Returns the list of removed residual file URLs from `projectRoot` and whether a shadow cache existed.
    @discardableResult
    public func cleanAllBuildResiduals(for projectRoot: URL) throws -> (removedProjectFiles: [URL], clearedShadowCache: Bool) {
        let fm = FileManager.default
        let cacheDir = stagingDirectory(for: projectRoot).deletingLastPathComponent()
        let hadCache = fm.fileExists(atPath: cacheDir.path)
        if hadCache {
            try fm.removeItem(at: cacheDir)
        }

        let stdRoot = projectRoot.standardizedFileURL
        let ignoredDirs: Set<String> = [".git", ".svn", ".hg", "node_modules", ".Trash"]
        var removed: [URL] = []

        if let enumerator = fm.enumerator(
            at: stdRoot,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsPackageDescendants]
        ) {
            for case let fileURL as URL in enumerator {
                let name = fileURL.lastPathComponent
                let vals = try? fileURL.resourceValues(forKeys: [.isDirectoryKey])
                if vals?.isDirectory == true {
                    if ignoredDirs.contains(name) {
                        enumerator.skipDescendants()
                    }
                    continue
                }
                let suffixes = [".aux", ".log", ".fdb_latexmk", ".fls", ".synctex.gz", ".out", ".toc", ".blg", ".run.xml", ".bcf", ".lof", ".lot"]
                guard let suffix = suffixes.first(where: { name.lowercased().hasSuffix($0) }) else { continue }
                let source = fileURL.deletingLastPathComponent().appendingPathComponent(String(name.dropLast(suffix.count)) + ".tex")
                if fm.fileExists(atPath: source.path) {
                    try fm.removeItem(at: fileURL)
                    removed.append(fileURL)
                }
            }
        }

        return (removed, hadCache)
    }

    public func cancelCurrentBuild() {
        lock.lock()
        isCancelled = true
        let proc = activeProcess
        lock.unlock()
        if let proc, proc.isRunning { proc.terminate() }
    }

    /// Incrementally mirrors the project folder into the clean local staging folder,
    /// materializing iCloud/cloud-storage items and skipping transient build artifacts.
    public func syncProjectToStaging(
        projectRoot: URL,
        mainTexRelativePath: String,
        log: ((String) -> Void)? = nil
    ) throws -> URL {
        let fm = FileManager.default
        let stagingSrc = stagingDirectory(for: projectRoot)
        try fm.createDirectory(at: stagingSrc, withIntermediateDirectories: true)

        let stdRoot = projectRoot.standardizedFileURL
        let rootPath = stdRoot.path.hasSuffix("/") ? stdRoot.path : stdRoot.path + "/"

        // Compute the relative path of the compiled output PDF so we don't overwrite freshly compiled PDFs
        let mainPDFRelative = ((mainTexRelativePath as NSString).deletingPathExtension as NSString)
            .appendingPathExtension("pdf") ?? ""

        let ignoredDirs: Set<String> = [".git", ".svn", ".hg", "node_modules", ".Trash", ".Spotlight-V100"]

        var sourceRelativeFiles = Set<String>()

        guard let enumerator = fm.enumerator(
            at: stdRoot,
            includingPropertiesForKeys: [
                .isDirectoryKey,
                .contentModificationDateKey,
                .fileSizeKey,
                .ubiquitousItemDownloadingStatusKey
            ],
            options: [.skipsPackageDescendants]
        ) else {
            throw NSError(domain: "LumenTex.ShadowBuild", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Unable to enumerate project folder: \(stdRoot.path)"
            ])
        }

        for case let fileURL as URL in enumerator {
            let name = fileURL.lastPathComponent
            if name == ".DS_Store" { continue }
            if previewBuffers != nil, (try? fileURL.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != false {
                enumerator.skipDescendants()
                continue
            }

            let values = try? fileURL.resourceValues(forKeys: [
                .isDirectoryKey,
                .contentModificationDateKey,
                .fileSizeKey,
                .ubiquitousItemDownloadingStatusKey
            ])

            if values?.isDirectory == true {
                if ignoredDirs.contains(name) {
                    enumerator.skipDescendants()
                }
                continue
            }

            // Trigger download for evicted iCloud placeholder files if needed
            if let status = values?.ubiquitousItemDownloadingStatus,
               status == .notDownloaded {
                log?("[iCloud] Requesting download for \(name)...\n")
                try? fm.startDownloadingUbiquitousItem(at: fileURL)
            }

            // Skip raw .icloud stub files (macOS exposes real file once downloaded)
            if name.hasPrefix(".") && name.hasSuffix(".icloud") {
                continue
            }

            let fileStdPath = fileURL.standardizedFileURL.path
            guard fileStdPath.hasPrefix(rootPath) else { continue }
            let relPath = String(fileStdPath.dropFirst(rootPath.count))

            // Skip transient TeX build artifacts from the cloud folder so stale/locked aux files don't interfere
            if FileKind.isBuildArtifact(fileURL) && !["bbl", "ist"].contains(fileURL.pathExtension.lowercased()) {
                continue
            }

            // Skip the main output PDF (still sync figure PDFs in subfolders or other PDFs!)
            if relPath == mainPDFRelative {
                continue
            }

            sourceRelativeFiles.insert(relPath)

            let destURL = stagingSrc.appendingPathComponent(relPath)
            let destDir = destURL.deletingLastPathComponent()
            if !fm.fileExists(atPath: destDir.path) {
                try fm.createDirectory(at: destDir, withIntermediateDirectories: true)
            }

            // Incremental copy: only copy if missing or modified/size changed
            var needsCopy = true
            if fm.fileExists(atPath: destURL.path),
               let destVals = try? destURL.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
               let srcSize = values?.fileSize,
               let destSize = destVals.fileSize,
               let srcDate = values?.contentModificationDate,
               let destDate = destVals.contentModificationDate,
               srcSize == destSize,
               srcDate == destDate,
               (srcSize > 8_388_608 && ["png","jpg","jpeg","pdf","tiff"].contains(fileURL.pathExtension.lowercased()) || fm.contentsEqual(atPath: fileURL.path, andPath: destURL.path)) {
                needsCopy = false
            }

            if needsCopy {
                if fm.fileExists(atPath: destURL.path) {
                    try fm.removeItem(at: destURL)
                }
                try fm.copyItem(at: fileURL, to: destURL)
                if let srcDate = values?.contentModificationDate {
                    try? fm.setAttributes([.modificationDate: srcDate], ofItemAtPath: destURL.path)
                }
            }
        }

        // Remove deleted source files from staging (preserving TeX build artifacts so incremental builds stay fast)
        let stagingPath = stagingSrc.standardizedFileURL.path
        let stagingPrefix = stagingPath.hasSuffix("/") ? stagingPath : stagingPath + "/"
        if let stageEnum = fm.enumerator(
            at: stagingSrc,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsPackageDescendants]
        ) {
            for case let stageURL as URL in stageEnum {
                let vals = try? stageURL.resourceValues(forKeys: [.isDirectoryKey])
                if vals?.isDirectory == true { continue }
                let sPath = stageURL.standardizedFileURL.path
                guard sPath.hasPrefix(stagingPrefix) else { continue }
                let relPath = String(sPath.dropFirst(stagingPrefix.count))
                if relPath == mainPDFRelative || FileKind.isBuildArtifact(stageURL) {
                    continue
                }
                if !sourceRelativeFiles.contains(relPath) {
                    try? fm.removeItem(at: stageURL)
                }
            }
        }

        return stagingSrc
    }

    /// Runs a full shadow compilation for `mainTexURL` inside `projectRoot`.
    public func compile(
        projectRoot: URL,
        mainTexURL: URL,
        engine: TeXEngine,
        customTeXBinPath: String? = nil,
        onLogChunk: ((String) -> Void)? = nil
    ) -> BuildResult {
        let startTime = Date()
        lock.lock()
        if previewBuffers == nil { isCancelled = false }
        lock.unlock()

        var combinedLog = ""
        func appendLog(_ text: String) {
            combinedLog += text
            onLogChunk?(text)
        }

        let stdRoot = projectRoot.standardizedFileURL
        let stdMain = mainTexURL.standardizedFileURL
        let rootPrefix = stdRoot.path.hasSuffix("/") ? stdRoot.path : stdRoot.path + "/"
        let mainRelPath: String
        if stdMain.path.hasPrefix(rootPrefix) {
            mainRelPath = String(stdMain.path.dropFirst(rootPrefix.count))
        } else {
            mainRelPath = stdMain.lastPathComponent
        }

        let stagingSrc: URL
        do {
            guard stdMain.path.hasPrefix(rootPrefix), FileManager.default.fileExists(atPath:stdMain.path) else {
                throw ManuscriptError("Choose a main file inside the open project.")
            }
            appendLog("=== LumenTex Shadow Build ===\n")
            appendLog("Project: \(stdRoot.path)\n")
            appendLog("Main file: \(mainRelPath)\n")
            stagingSrc = try syncProjectToStaging(
                projectRoot: stdRoot,
                mainTexRelativePath: mainRelPath,
                log: appendLog
            )
            if let overrides = previewBuffers {
                for (url, text) in overrides {
                    let relative = try CodexDraft.relative(url, root:stdRoot)
                    let file = stagingSrc.appendingPathComponent(relative).standardizedFileURL
                    guard file.path.hasPrefix(stagingSrc.standardizedFileURL.path + "/"),
                          FileManager.default.fileExists(atPath:file.path) else {
                        throw ManuscriptError("Missing local source in preview: " + relative)
                    }
                    try text.write(to:file, atomically:true, encoding:.utf8)
                }
            }
            appendLog("Staging workspace: \(stagingSrc.path)\n")
        } catch {
            let msg = "Failed to prepare shadow build staging folder: \(error.localizedDescription)\n"
            appendLog(msg)
            return BuildResult(
                success: false,
                engine: engine,
                mainTexURL: stdMain,
                outputPDFURL: nil,
                stagingDirectory: stagingDirectory(for: stdRoot),
                stagingMainTexRelativePath: mainRelPath,
                stagingPDFURL: nil,
                logOutput: combinedLog,
                diagnostics: [BuildDiagnostic(severity: .error, fileURL: stdMain, fileDisplay: mainRelPath, line: nil, message: error.localizedDescription)],
                duration: Date().timeIntervalSince(startTime),
                summaryMessage: "Staging failed"
            )
        }

        let texEnv = TeXEnvironment.shared
        guard let enginePath = texEnv.findExecutable(engine.executableName, customPath: customTeXBinPath) else {
            let hint = """
            ERROR: Could not find '\(engine.executableName)' executable.
            Searched paths: \(texEnv.searchPaths(customPath: customTeXBinPath).prefix(8).joined(separator: ", "))

            To fix this:
            1. Open Settings (⌘,) and set your TeX binary directory (e.g. /Library/TeX/texbin), OR
            2. Install a TeX distribution such as MacTeX, BasicTeX, TinyTeX, or Tectonic.
            """
            appendLog(hint + "\n")
            return BuildResult(
                success: false,
                engine: engine,
                mainTexURL: stdMain,
                outputPDFURL: nil,
                stagingDirectory: stagingSrc,
                stagingMainTexRelativePath: mainRelPath,
                stagingPDFURL: nil,
                logOutput: combinedLog,
                diagnostics: [BuildDiagnostic(
                    severity: .error,
                    fileURL: nil,
                    fileDisplay: engine.executableName,
                    line: nil,
                    message: "Compiler '\(engine.executableName)' not found. Configure TeX path in Settings (⌘,)."
                )],
                duration: Date().timeIntervalSince(startTime),
                summaryMessage: "\(engine.shortName) not found"
            )
        }

        var env = texEnv.buildEnvironment(customPath: customTeXBinPath)
        if previewBuffers != nil {
            env["openout_any"] = "p"
            env["shell_escape"] = "f"
        }
        let stagingMainURL = stagingSrc.appendingPathComponent(mainRelPath)
        let stagingWorkDir = stagingMainURL.deletingLastPathComponent()
        let mainFileName = stagingMainURL.lastPathComponent
        let mainBaseName = (mainFileName as NSString).deletingPathExtension
        let stagingPDFURL = stagingWorkDir.appendingPathComponent("\(mainBaseName).pdf")
        let realPDFURL = previewBuffers != nil ? cacheBaseURL.appendingPathComponent("Candidate.pdf")
            : stdMain.deletingLastPathComponent().appendingPathComponent("\(mainBaseName).pdf")

        let fm = FileManager.default
        // A previous PDF must never count as output of a new run.
        if fm.fileExists(atPath: stagingPDFURL.path) {
            do { try fm.removeItem(at: stagingPDFURL) }
            catch {
                appendLog("Unable to clear stale preview: \(error.localizedDescription)\n")
                return BuildResult(success: false, engine: engine, mainTexURL: stdMain, outputPDFURL: nil,
                    stagingDirectory: stagingSrc, stagingMainTexRelativePath: mainRelPath, stagingPDFURL: nil,
                    logOutput: combinedLog, diagnostics: [], duration: Date().timeIntervalSince(startTime),
                    summaryMessage: "Cannot prepare PDF output")
            }
        }
        var exitCode: Int32 = 0

        switch engine {
        case .pdflatex, .xelatex, .lualatex:
            let texArgs = (previewBuffers == nil ? [] : ["-no-shell-escape"]) + ["-synctex=1", "-interaction=nonstopmode", "-file-line-error", mainFileName]
            appendLog("\n--- Pass 1: \(engine.executableName) \(mainFileName) ---\n")
            // Biber control files refer to the current preamble only.
            let bcfURL = stagingWorkDir.appendingPathComponent("\(mainBaseName).bcf")
            if fm.fileExists(atPath: bcfURL.path) { try? fm.removeItem(at: bcfURL) }
            let p1 = runProcess(executable: enginePath, arguments: texArgs, workingDirectory: stagingWorkDir, environment: env, onOutput: appendLog)
            exitCode = p1.exitCode

            if exitCode == 0 && !wasCancelled() {
                var ranBib = false
                let auxURL = stagingWorkDir.appendingPathComponent("\(mainBaseName).aux")
                let aux = (try? String(contentsOf: auxURL, encoding: .utf8)) ?? ""
                let tool = fm.fileExists(atPath: bcfURL.path) ? "biber" :
                    (aux.contains("\\bibdata{") && aux.contains("\\citation{") ? "bibtex" : nil)
                if let tool {
                    guard let path = texEnv.findExecutable(tool, customPath: customTeXBinPath) else {
                        appendLog("! Missing bibliography tool: \(tool)\n")
                        exitCode = 1
                        break
                    }
                    let cache = BibliographyCache(root: stagingSrc, work: stagingWorkDir, base: mainBaseName,
                                                  tool: path, control: tool == "biber" ? bcfURL : auxURL)
                    if cache.isCurrent {
                        appendLog("Bibliography up to date (\(tool))\n")
                    } else {
                        appendLog("\n--- Bibliography: \(tool) \(mainBaseName) ---\n")
                        let bibliography = runProcess(executable: path, arguments: [mainBaseName], workingDirectory: stagingWorkDir,
                                                      environment: env, onOutput: appendLog)
                        exitCode = bibliography.exitCode
                        if tool == "biber", exitCode != 0, !wasCancelled(),
                           bibliography.output.contains("binary with lipo failed") {
                            exitCode = retryUniversalBiber(path, base: mainBaseName, in: stagingWorkDir,
                                                           environment: env, onOutput: appendLog)
                        }
                        guard exitCode == 0 else { break }
                        ranBib = true
                        if !wasCancelled() { cache.record() }
                    }
                }

                let maxExtraPasses = ranBib ? 2 : (needsRerun(log: p1.output) ? 2 : 0)
                if maxExtraPasses > 0 {
                    for pass in 2...(1 + maxExtraPasses) {
                        if wasCancelled() { break }
                        appendLog("\n--- Pass \(pass): \(engine.executableName) \(mainFileName) ---\n")
                        let pNext = runProcess(executable: enginePath, arguments: texArgs, workingDirectory: stagingWorkDir, environment: env, onOutput: appendLog)
                        exitCode = pNext.exitCode
                        if exitCode != 0 { break }
                        if !ranBib && !needsRerun(log: pNext.output) {
                            break
                        }
                        ranBib = false
                    }
                }
            }

        case .latexmk:
            let args = (previewBuffers == nil ? [] : ["-norc","-no-shell-escape"]) + ["-pdf", "-synctex=1", "-interaction=nonstopmode", "-file-line-error", mainFileName]
            appendLog("\n--- Running latexmk \(mainFileName) ---\n")
            let res = runProcess(executable: enginePath, arguments: args, workingDirectory: stagingWorkDir, environment: env, onOutput: appendLog)
            exitCode = res.exitCode

        case .tectonic:
            let args = (previewBuffers == nil ? [] : ["--untrusted"]) + ["--synctex", "--keep-logs", mainFileName]
            appendLog("\n--- Running tectonic \(mainFileName) ---\n")
            let res = runProcess(executable: enginePath, arguments: args, workingDirectory: stagingWorkDir, environment: env, onOutput: appendLog)
            exitCode = res.exitCode
        }

        // Parse diagnostics & missing LaTeX packages from log
        let diagnostics = Self.parseLog(
            combinedLog,
            stagingRoot: stagingSrc,
            stagingWorkDir: stagingWorkDir,
            projectRoot: stdRoot,
            realWorkDir: stdMain.deletingLastPathComponent()
        )
        let missingFiles = Self.extractMissingTeXFiles(from: combinedLog)

        if wasCancelled() {
            appendLog("\n=== Build cancelled by user ===\n")
            return BuildResult(
                success: false,
                cancelled: true,
                engine: engine,
                mainTexURL: stdMain,
                outputPDFURL: nil,
                stagingDirectory: stagingSrc,
                stagingMainTexRelativePath: mainRelPath,
                stagingPDFURL: FileManager.default.fileExists(atPath: stagingPDFURL.path) ? stagingPDFURL : nil,
                logOutput: combinedLog,
                diagnostics: diagnostics,
                duration: Date().timeIntervalSince(startTime),
                summaryMessage: "Build cancelled"
            )
        }

        // Copy only the compiled PDF back atomically to the real project directory (keeps iCloud/Google Drive clean!)
        var copiedPDFURL: URL? = nil
        if exitCode == 0 && !diagnostics.contains(where: { $0.severity == .error }),
           fm.fileExists(atPath: stagingPDFURL.path) {
            let fileSize = ((try? fm.attributesOfItem(atPath: stagingPDFURL.path)[.size]) as? NSNumber)?.intValue ?? 0
            if fileSize > 0 {
                do {
                    let pdfData = try Data(contentsOf: stagingPDFURL)
                    guard pdfData.starts(with: Data("%PDF-".utf8)), !wasCancelled() else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    try pdfData.write(to: realPDFURL, options: .atomic)
                    copiedPDFURL = realPDFURL
                    appendLog("\n✓ Copied compiled PDF to: \(realPDFURL.path)\n")
                } catch {
                    appendLog("\n⚠ Compiled PDF produced, but failed to copy back to project folder: \(error.localizedDescription)\n")
                }
            }
        }

        let succeeded = (exitCode == 0 && copiedPDFURL != nil)
        let elapsed = Date().timeIntervalSince(startTime)
        let errCount = diagnostics.filter { $0.severity == .error }.count
        let warnCount = diagnostics.filter { $0.severity == .warning }.count

        let summary: String
        if succeeded {
            summary = warnCount > 0
                ? String(format: L("Built in %.1fs (%d warning%@)"), elapsed, warnCount, warnCount == 1 ? "" : "s")
                : String(format: L("Built in %.1fs"), elapsed)

        } else {
            summary = errCount == 0 ? L("Build failed — see build log") : String(format: L("Build failed (%d error%@)"), errCount, errCount == 1 ? "" : "s")
        }

        appendLog("\n=== \(summary) ===\n")

        return BuildResult(
            success: succeeded,
            engine: engine,
            mainTexURL: stdMain,
            outputPDFURL: copiedPDFURL,
            stagingDirectory: stagingSrc,
            stagingMainTexRelativePath: mainRelPath,
            stagingPDFURL: fm.fileExists(atPath: stagingPDFURL.path) ? stagingPDFURL : nil,
            logOutput: combinedLog,
            diagnostics: diagnostics,
            missingFiles: missingFiles,
            duration: elapsed,
            summaryMessage: summary
        )
    }

    /// Extracts missing `.sty`/`.cls`/`.def`/`.fd` filenames from TeX error logs, e.g.
    /// `! LaTeX Error: File 'aliascnt.sty' not found.` -> `["aliascnt.sty"]`.
    public static func extractMissingTeXFiles(from log: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: #"File [`']([^`'\n]+\.(?:sty|cls|def|fd|cfg|clo|bst))' not found"#) else {
            return []
        }
        let ns = log as NSString
        var found: [String] = []
        var seen = Set<String>()
        regex.enumerateMatches(in: log, range: NSRange(location: 0, length: ns.length)) { m, _, _ in
            guard let m = m else { return }
            let name = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
            if !name.isEmpty && !seen.contains(name) {
                seen.insert(name)
                found.append(name)
            }
        }
        return found
    }

    /// Uses `tlmgr` to search for and install the TeX Live packages providing `missingFiles`.
    public func installMissingPackages(
        _ missingFiles: [String],
        customTeXBinPath: String? = nil,
        onLogChunk: ((String) -> Void)? = nil
    ) -> (success: Bool, installedPackages: [String], log: String) {
        lock.lock()
        isCancelled = false
        lock.unlock()
        let texEnv = TeXEnvironment.shared
        guard let tlmgrPath = texEnv.findExecutable("tlmgr", customPath: customTeXBinPath) else {
            let msg = "tlmgr not found. Please install the missing packages via your TeX Live manager.\n"
            onLogChunk?(msg)
            return (false, [], msg)
        }

        let env = texEnv.buildEnvironment(customPath: customTeXBinPath)
        let workDir = URL(fileURLWithPath: "/tmp")
        var fullLog = "=== Installing Missing TeX Live Packages via tlmgr ===\n"
        onLogChunk?(fullLog)

        var packagesToInstall: [String] = []
        var seenPkgs = Set<String>()

        // Well-known fast fallback mappings in case offline search is slow or terse
        let knownMap: [String: String] = [
            "aliascnt.sty": "oberdiek",
            "algorithm.sty": "algorithms",
            "algorithmic.sty": "algorithms",
            "algorithm2e.sty": "algorithm2e",
            "algpseudocode.sty": "algorithmicx",
            "subcaption.sty": "caption",
            "multirow.sty": "multirow",
            "wrapfig.sty": "wrapfig",
            "siunitx.sty": "siunitx",
            "tcolorbox.sty": "tcolorbox",
            "todonotes.sty": "todonotes",
            "bbm.sty": "bbm-macros",
            "dsfont.sty": "doublestroke",
            "pifont.sty": "psnfss",
            "makecell.sty": "makecell",
            "threeparttable.sty": "threeparttable",
            "adjustbox.sty": "adjustbox",
            "stfloats.sty": "sttools",
            "dblfloatfix.sty": "sttools",
            "balance.sty": "preprint",
            "flushend.sty": "sttools",
            "placeins.sty": "placeins",
            "soul.sty": "soul",
            "ulem.sty": "ulem",
            "csquotes.sty": "csquotes",
            "cleveref.sty": "cleveref"
        ]

        for file in missingFiles {
            let searchMsg = "Searching TeX Live for '\(file)'...\n"
            fullLog += searchMsg
            onLogChunk?(searchMsg)

            let res = runProcess(
                executable: tlmgrPath,
                arguments: ["search", "--global", "--file", "/\(file)"],
                workingDirectory: workDir,
                environment: env,
                onOutput: { chunk in
                    fullLog += chunk
                    onLogChunk?(chunk)
                }
            )

            var matched: String? = nil
            for line in res.output.components(separatedBy: .newlines) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasSuffix(":") && !trimmed.contains("/") && !trimmed.hasPrefix("tlmgr") {
                    let pkg = String(trimmed.dropLast())
                    if !pkg.isEmpty {
                        matched = pkg
                        break
                    }
                }
            }
            if matched == nil {
                matched = knownMap[file] ?? (file as NSString).deletingPathExtension
            }
            if let pkg = matched, !seenPkgs.contains(pkg) {
                seenPkgs.insert(pkg)
                packagesToInstall.append(pkg)
            }
        }

        guard !packagesToInstall.isEmpty else {
            return (false, [], fullLog)
        }

        let installHeader = "\nRunning: tlmgr install \(packagesToInstall.joined(separator: " "))\n"
        fullLog += installHeader
        onLogChunk?(installHeader)

        let installRes = runProcess(
            executable: tlmgrPath,
            arguments: ["install"] + packagesToInstall,
            workingDirectory: workDir,
            environment: env,
            onOutput: { chunk in
                fullLog += chunk
                onLogChunk?(chunk)
            }
        )

        let ok = (installRes.exitCode == 0)
        let footer = ok ? "\n✓ Installed: \(packagesToInstall.joined(separator: ", "))\n" : "\n✗ tlmgr install exited with status \(installRes.exitCode)\n"
        fullLog += footer
        onLogChunk?(footer)
        return (ok, ok ? packagesToInstall : [], fullLog)
    }

    private func wasCancelled() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return isCancelled
    }

    private func needsRerun(log: String) -> Bool {
        let triggers = [
            "Rerun to get cross-references right",
            "Rerun to get citations correct",
            "Rerun to get outlines right",
            "Label(s) may have changed",
            "There were undefined references",
            "There were undefined citations",
            "Table widths have changed. Rerun LaTeX"
        ]
        return triggers.contains { log.contains($0) }
    }

    /// Older MacTeX Biber launchers use a lipo invocation that newer tools reject.
    /// Retry only that launcher error using the verified native slice of the same binary.
    private func retryUniversalBiber(_ path: String, base: String, in work: URL,
                                     environment: [String:String], onOutput: @escaping (String) -> Void) -> Int32 {
        #if arch(arm64)
        let arch = "arm64"
        #else
        let arch = "x86_64"
        #endif
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent("LumenBiber-" + UUID().uuidString)
        do {
            try fm.createDirectory(at:temp,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        } catch { return 1 }
        defer { try? fm.removeItem(at:temp) }
        let binary = temp.appendingPathComponent("biber").path
        onOutput("\nBiber launcher failed. Checking its native \(arch) executable…\n")
        for (exe,args) in [("/usr/bin/lipo",[path,"-thin",arch,"-output",binary]),
                           ("/usr/bin/codesign",["--verify","--strict",binary])] {
            guard !wasCancelled(),
                  runProcess(executable:exe,arguments:args,workingDirectory:temp,
                             environment:environment,onOutput:onOutput).exitCode == 0 else { return 1 }
        }
        guard !wasCancelled() else { return 1 }
        return runProcess(executable:binary,arguments:[base],workingDirectory:work,
                          environment:environment,onOutput:onOutput).exitCode
    }

    private func runProcess(
        executable: String,
        arguments: [String],
        workingDirectory: URL,
        environment: [String: String],
        onOutput: @escaping (String) -> Void
    ) -> (exitCode: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = workingDirectory
        process.environment = environment

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        process.standardInput = FileHandle.nullDevice

        var output = ""
        // One reader drains the pipe before waiting. Keep log parsing ordered.
        defer {
            lock.lock()
            if activeProcess === process { activeProcess = nil }
            lock.unlock()
        }
        do {
            try process.run()
            lock.lock()
            activeProcess = process
            let cancelled = isCancelled
            lock.unlock()
            if cancelled && process.isRunning { process.terminate() }
            while true {
                let data = pipe.fileHandleForReading.availableData
                if data.isEmpty { break }
                let chunk = String(decoding: data, as: UTF8.self)
                output += chunk
                onOutput(chunk)
            }
            process.waitUntilExit()
        } catch {
            let msg = "Failed to launch \(executable): \(error.localizedDescription)\n"
            onOutput(msg)
            return (-1, output + msg)
        }

        return (process.terminationStatus, output)
    }

    // MARK: - Path Remapping & Log Parsing

    public static func remapStagingPathToReal(
        _ rawPath: String,
        stagingRoot: URL,
        stagingWorkDir: URL,
        projectRoot: URL,
        realWorkDir: URL
    ) -> (url: URL, display: String) {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let stdStagingRoot = stagingRoot.standardizedFileURL.path
        let stdStagingPrefix = stdStagingRoot.hasSuffix("/") ? stdStagingRoot : stdStagingRoot + "/"

        if trimmed.hasPrefix(stdStagingPrefix) {
            let rel = String(trimmed.dropFirst(stdStagingPrefix.count))
            return (projectRoot.appendingPathComponent(rel).standardizedFileURL, rel)
        }
        if trimmed.hasPrefix("./") {
            let rel = String(trimmed.dropFirst(2))
            let realURL = realWorkDir.appendingPathComponent(rel).standardizedFileURL
            let rootPrefix = projectRoot.standardizedFileURL.path + "/"
            let display = realURL.path.hasPrefix(rootPrefix) ? String(realURL.path.dropFirst(rootPrefix.count)) : rel
            return (realURL, display)
        }
        if trimmed.hasPrefix("/") {
            let stdPath = URL(fileURLWithPath: trimmed).standardizedFileURL.path
            if stdPath.hasPrefix(stdStagingPrefix) {
                let rel = String(stdPath.dropFirst(stdStagingPrefix.count))
                return (projectRoot.appendingPathComponent(rel).standardizedFileURL, rel)
            }
            return (URL(fileURLWithPath: stdPath), (stdPath as NSString).lastPathComponent)
        }
        let realURL = realWorkDir.appendingPathComponent(trimmed).standardizedFileURL
        return (realURL, trimmed)
    }

    public static func parseLog(
        _ log: String,
        stagingRoot: URL,
        stagingWorkDir: URL,
        projectRoot: URL,
        realWorkDir: URL
    ) -> [BuildDiagnostic] {
        var diagnostics: [BuildDiagnostic] = []
        var seenKeys = Set<String>()

        let lines = log.components(separatedBy: .newlines)

        // Regex for -file-line-error: `./main.tex:42: Undefined control sequence.`
        let fileLineRegex = try? NSRegularExpression(pattern: #"^(.+\.(?:tex|sty|cls|bib|ltx|tikz)):(\d+):\s*(.+)$"#)
        // Regex for warning line numbers: `on input line 42`
        let lineRefRegex = try? NSRegularExpression(pattern: #"on input line (\d+)"#)
        // Regex for classic `l.42 ...`
        let classicLineRegex = try? NSRegularExpression(pattern: #"^l\.(\d+)\s*(.*)$"#)

        var i = 0
        while i < lines.count {
            let line = lines[i]
            let nsLine = line as NSString

            // 1. -file-line-error style
            if let match = fileLineRegex?.firstMatch(in: line, range: NSRange(location: 0, length: nsLine.length)) {
                let rawFile = nsLine.substring(with: match.range(at: 1))
                let lineNum = Int(nsLine.substring(with: match.range(at: 2)))
                let msg = nsLine.substring(with: match.range(at: 3)).trimmingCharacters(in: .whitespaces)
                let remapped = remapStagingPathToReal(
                    rawFile,
                    stagingRoot: stagingRoot,
                    stagingWorkDir: stagingWorkDir,
                    projectRoot: projectRoot,
                    realWorkDir: realWorkDir
                )
                let key = "E:\(remapped.display):\(lineNum ?? 0):\(msg)"
                if !seenKeys.contains(key) {
                    seenKeys.insert(key)
                    diagnostics.append(BuildDiagnostic(
                        severity: msg.contains("Warning:") ? .warning : .error,
                        fileURL: remapped.url,
                        fileDisplay: remapped.display,
                        line: lineNum,
                        message: msg
                    ))
                }
                i += 1
                continue
            }

            // 2. Classic `! ...` error
            if line.hasPrefix("! ") {
                let msg = String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                var foundLine: Int? = nil
                for lookahead in 1...4 where (i + lookahead) < lines.count {
                    let next = lines[i + lookahead]
                    let nsNext = next as NSString
                    if let m = classicLineRegex?.firstMatch(in: next, range: NSRange(location: 0, length: nsNext.length)) {
                        foundLine = Int(nsNext.substring(with: m.range(at: 1)))
                        break
                    }
                }
                let key = "CE:\(foundLine ?? 0):\(msg)"
                if !seenKeys.contains(key) {
                    seenKeys.insert(key)
                    diagnostics.append(BuildDiagnostic(
                        severity: .error,
                        fileURL: nil,
                        fileDisplay: "LaTeX",
                        line: foundLine,
                        message: msg
                    ))
                }
                i += 1
                continue
            }

            // 3. LaTeX / Package / Class warnings
            if line.contains("LaTeX Warning:") || line.contains("Package ") && line.contains("Warning:") || line.contains("Class ") && line.contains("Warning:") {
                var fullMsg = line.trimmingCharacters(in: .whitespaces)
                // Some warnings wrap onto the next line with leading spaces
                if (i + 1) < lines.count {
                    let next = lines[i + 1]
                    if next.hasPrefix("               ") || next.hasPrefix("(") && next.contains("Warning") {
                        fullMsg += " " + next.trimmingCharacters(in: .whitespaces)
                    }
                }
                let nsMsg = fullMsg as NSString
                var lineNum: Int? = nil
                if let m = lineRefRegex?.firstMatch(in: fullMsg, range: NSRange(location: 0, length: nsMsg.length)) {
                    lineNum = Int(nsMsg.substring(with: m.range(at: 1)))
                }
                let key = "W:\(lineNum ?? 0):\(fullMsg)"
                if !seenKeys.contains(key) {
                    seenKeys.insert(key)
                    diagnostics.append(BuildDiagnostic(
                        severity: .warning,
                        fileURL: nil,
                        fileDisplay: "Warning",
                        line: lineNum,
                        message: fullMsg
                    ))
                }
                i += 1
                continue
            }

            i += 1
        }

        return diagnostics
    }
}
