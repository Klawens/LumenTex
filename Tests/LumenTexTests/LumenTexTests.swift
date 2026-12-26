import Foundation
import AppKit
import Testing
@testable import LumenTexCore

@Suite("LumenTex Core Suite")
struct LumenTexTests {
    private func makeTempRoot() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("LumenTexTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test("Shadow build succeeds inside iCloud and Google Drive paths containing '~', spaces, '@', '#'")
    func shadowBuildInsideICloudAndGoogleDrivePaths() throws {
        let tempRoot = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let cloudDirs = [
            tempRoot.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/My Paper #1 (Final)", isDirectory: true),
            tempRoot.appendingPathComponent("Library/CloudStorage/GoogleDrive-researcher@gmail.com/My Drive/Thesis~2026", isDirectory: true)
        ]

        // Create a mock pdflatex binary that FAILS if its cwd contains '~', ' ', '@', or '#'
        let mockBinDir = tempRoot.appendingPathComponent("mockbin", isDirectory: true)
        try FileManager.default.createDirectory(at: mockBinDir, withIntermediateDirectories: true)
        let mockPdflatex = mockBinDir.appendingPathComponent("pdflatex")
        let script = """
        #!/bin/sh
        PWD_NOW="$(pwd)"
        case "$PWD_NOW" in
          *~*|*" "*|*@*|*"#"*)
            echo "FATAL: Unsafe path detected: $PWD_NOW" >&2
            exit 42
            ;;
        esac
        TEXFILE=""
        for arg in "$@"; do
          TEXFILE="$arg"
        done
        BASE="${TEXFILE%.tex}"
        printf '%%PDF-1.4\\n1 0 obj<<>>endobj\\ntrailer<<>>\\n%%%%EOF\\n' > "${BASE}.pdf"
        printf '\\\\relax\\n' > "${BASE}.aux"
        printf 'This is mock pdfTeX\\n./sections/intro.tex:12: LaTeX Warning: Reference `fig:1` undefined on input line 12.\\n' > "${BASE}.log"
        cat "${BASE}.log"
        exit 0
        """
        try script.write(to: mockPdflatex, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: mockPdflatex.path)

        let cacheBase = tempRoot.appendingPathComponent("clean_cache", isDirectory: true)
        let engine = ShadowBuildEngine(cacheBaseURL: cacheBase)

        for projectDir in cloudDirs {
            let sectionsDir = projectDir.appendingPathComponent("sections", isDirectory: true)
            try FileManager.default.createDirectory(at: sectionsDir, withIntermediateDirectories: true)

            let mainTex = projectDir.appendingPathComponent("main.tex")
            try "\\documentclass{article}\n\\begin{document}\n\\input{sections/intro}\n\\end{document}\n"
                .write(to: mainTex, atomically: true, encoding: .utf8)

            let introTex = sectionsDir.appendingPathComponent("intro.tex")
            try "\\section{Introduction}\nHello cloud LaTeX!\n"
                .write(to: introTex, atomically: true, encoding: .utf8)

            let stagingDir = engine.stagingDirectory(for: projectDir)
            #expect(ShadowBuildEngine.isSafeTeXPath(stagingDir.path))

            let result = engine.compile(
                projectRoot: projectDir,
                mainTexURL: mainTex,
                engine: .pdflatex,
                customTeXBinPath: mockBinDir.path
            )

            #expect(result.success)
            #expect(result.outputPDFURL != nil)

            // Final PDF is copied back atomically
            let expectedPDF = projectDir.appendingPathComponent("main.pdf")
            #expect(FileManager.default.fileExists(atPath: expectedPDF.path))

            // Transient .aux and .log stay out of the cloud folder
            #expect(!FileManager.default.fileExists(atPath: projectDir.appendingPathComponent("main.aux").path))
            #expect(!FileManager.default.fileExists(atPath: projectDir.appendingPathComponent("main.log").path))
        }
    }

    @Test("Log parser extracts errors/warnings and remaps staging paths back to real cloud paths")
    func logParserRemapsStagingPaths() throws {
        let tempRoot = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let projectRoot = tempRoot.appendingPathComponent("com~apple~CloudDocs/Paper Draft", isDirectory: true)
        let stagingRoot = tempRoot.appendingPathComponent("cache/proj_1234/src", isDirectory: true)
        let log = """
        \(stagingRoot.path)/sections/methods.tex:42: Undefined control sequence.
        ./main.tex:10: LaTeX Error: Environment theorem undefined.
        LaTeX Warning: Citation `knuth1984' on page 2 undefined on input line 18.
        """

        let diagnostics = ShadowBuildEngine.parseLog(
            log,
            stagingRoot: stagingRoot,
            stagingWorkDir: stagingRoot,
            projectRoot: projectRoot,
            realWorkDir: projectRoot
        )

        #expect(diagnostics.count == 3)
        #expect(diagnostics[0].severity == .error)
        #expect(diagnostics[0].line == 42)
        #expect(diagnostics[0].fileURL?.standardizedFileURL == projectRoot.appendingPathComponent("sections/methods.tex").standardizedFileURL)

        #expect(diagnostics[1].severity == .error)
        #expect(diagnostics[1].line == 10)
        #expect(diagnostics[1].fileURL?.standardizedFileURL == projectRoot.appendingPathComponent("main.tex").standardizedFileURL)

        #expect(diagnostics[2].severity == .warning)
        #expect(diagnostics[2].line == 18)
    }

    @Test("SyncTeX native parser resolves forward and inverse jumps across cloud shadow paths")
    func syncTeXForwardAndInverseAcrossCloudPath() throws {
        let tempRoot = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let projectRoot = tempRoot.appendingPathComponent("com~apple~CloudDocs/My Paper", isDirectory: true)
        let stagingRoot = tempRoot.appendingPathComponent("cache/proj_abcd/src", isDirectory: true)
        let stagingTex = stagingRoot.appendingPathComponent("main.tex")
        let realTex = projectRoot.appendingPathComponent("main.tex")

        let sampleSyncTeX = """
        SyncTeX Version:1
        Input:1:\(stagingTex.path)
        Output:pdf
        Magnification:1000
        Unit:1
        X Offset:0
        Y Offset:0
        Content:
        {1
        h1,15:6578176,13156352:13156352,789381,0
        h1,28:6578176,26312704:13156352,789381,0
        }1
        """

        let inv = SyncTeXService.parseInverseSearch(
            from: sampleSyncTeX,
            page: 1,
            xTopLeft: 100,
            yTopLeft: 400,
            stagingRoot: stagingRoot,
            stagingWorkDir: stagingRoot,
            projectRoot: projectRoot
        )
        #expect(inv?.fileURL.standardizedFileURL == realTex.standardizedFileURL)
        #expect(inv?.line == 28)

        let fwd = SyncTeXService.parseForwardSearch(
            from: sampleSyncTeX,
            targetRelativePath: "main.tex",
            targetStagingPath: stagingTex.standardizedFileURL.path,
            line: 15,
            stagingRoot: stagingRoot,
            stagingWorkDir: stagingRoot
        )
        #expect(fwd?.page == 1)
        #expect(abs(Double(fwd?.x ?? 0) - 100.0) < 2.0)
        #expect(abs(Double(fwd?.y ?? 0) - 200.0) < 2.0)
    }

    @Test("Project scanner detects main .tex, filters aux files, and parses document outline")
    func projectScannerMainDetectionOutlineAndAuxFilter() throws {
        let tempRoot = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let proj = tempRoot.appendingPathComponent("SampleProject", isDirectory: true)
        try FileManager.default.createDirectory(at: proj, withIntermediateDirectories: true)

        let mainTex = proj.appendingPathComponent("paper.tex")
        let latexSrc = """
        \\documentclass{article}
        \\begin{document}
        \\section{Introduction}
        % \\section{Commented Out Section}
        \\subsection{Motivation}
        \\section*{Conclusion}
        \\end{document}
        """
        try latexSrc.write(to: mainTex, atomically: true, encoding: .utf8)
        try "\\section{Helper}".write(to: proj.appendingPathComponent("helper.tex"), atomically: true, encoding: .utf8)
        try "aux data".write(to: proj.appendingPathComponent("paper.aux"), atomically: true, encoding: .utf8)

        let detected = ProjectScanner.detectMainTexFile(in: proj)
        #expect(detected?.lastPathComponent == "paper.tex")

        let hiddenAux = ProjectScanner.scanProjectTree(at: proj, showAuxFiles: false)
        #expect(!hiddenAux.contains { $0.name == "paper.aux" })
        let shownAux = ProjectScanner.scanProjectTree(at: proj, showAuxFiles: true)
        #expect(shownAux.contains { $0.name == "paper.aux" })

        let outline = ProjectScanner.extractOutline(from: latexSrc)
        #expect(outline.map(\.title) == ["Introduction", "Motivation", "Conclusion"])
        #expect(outline.map(\.level) == [1, 2, 1])
        #expect(outline.map(\.lineNumber) == [3, 5, 6])
    }

    @Test("Syntax highlighter highlights LaTeX, BibTeX, and Python files")
    func syntaxHighlighterMultipleFileKinds() {
        let font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)

        let texSpans = SyntaxHighlighter.shared.highlightAttributes(
            in: "\\section{Intro}\n$E = mc^2$ % comment\n\\cite{knuth}\n",
            kind: .latex,
            font: font,
            isDarkMode: false
        )
        #expect(texSpans.count >= 4)

        let bibSpans = SyntaxHighlighter.shared.highlightAttributes(
            in: "@article{knuth1984,\n  author = \"Donald Knuth\",\n  year = 1984\n}\n",
            kind: .bibtex,
            font: font,
            isDarkMode: true
        )
        #expect(bibSpans.count >= 3)

        let pySpans = SyntaxHighlighter.shared.highlightAttributes(
            in: "def plot():\n    # render figure\n    return \"fig.pdf\"\n",
            kind: .python,
            font: font,
            isDarkMode: false
        )
        #expect(pySpans.count >= 3)
    }

    @Test("One-click residual cleaner deletes aux/log/latexmk files and shadow cache while preserving sources and PDF")
    func cleanAllBuildResidualsPreservesSourcesAndPDF() throws {
        let tempRoot = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let proj = tempRoot.appendingPathComponent("PaperProject", isDirectory: true)
        let sub = proj.appendingPathComponent("sections", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)

        // Files that MUST survive
        let keepFiles = [
            proj.appendingPathComponent("main.tex"),
            proj.appendingPathComponent("refs.bib"),
            proj.appendingPathComponent("main.pdf"),
            proj.appendingPathComponent("custom.sty"),
            proj.appendingPathComponent("fig1.png"),
            sub.appendingPathComponent("intro.tex")
        ]
        for f in keepFiles {
            try "keep".write(to: f, atomically: true, encoding: .utf8)
        }

        // Residual build files that MUST be deleted
        let residualFiles = [
            proj.appendingPathComponent("main.aux"),
            proj.appendingPathComponent("main.log"),
            proj.appendingPathComponent("main.fdb_latexmk"),
            proj.appendingPathComponent("main.fls"),
            proj.appendingPathComponent("main.synctex.gz"),
            proj.appendingPathComponent("main.out"),
            proj.appendingPathComponent("main.toc"),
            proj.appendingPathComponent("main.bbl"),
            proj.appendingPathComponent("main.blg"),
            proj.appendingPathComponent("main.run.xml"),
            sub.appendingPathComponent("intro.aux")
        ]
        for f in residualFiles {
            try "residual".write(to: f, atomically: true, encoding: .utf8)
        }

        let cacheBase = tempRoot.appendingPathComponent("cache", isDirectory: true)
        let engine = ShadowBuildEngine(cacheBaseURL: cacheBase)
        let staging = engine.stagingDirectory(for: proj)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        try "cached".write(to: staging.appendingPathComponent("main.aux"), atomically: true, encoding: .utf8)

        let outcome = try engine.cleanAllBuildResiduals(for: proj)
        #expect(outcome.clearedShadowCache)
        #expect(outcome.removedProjectFiles.count == residualFiles.count)

        for f in keepFiles {
            #expect(FileManager.default.fileExists(atPath: f.path), "Must preserve \(f.lastPathComponent)")
        }
        for f in residualFiles {
            #expect(!FileManager.default.fileExists(atPath: f.path), "Must remove \(f.lastPathComponent)")
        }
        #expect(!FileManager.default.fileExists(atPath: staging.deletingLastPathComponent().path))
    }

    @Test("Editor themes resolve across all curated light and dark palettes")
    func editorThemesResolveCleanly() {
        #expect(EditorThemeID.lightThemes.count == 4)
        #expect(EditorThemeID.darkThemes.count == 4)
        for id in EditorThemeID.lightThemes {
            #expect(!EditorTheme.resolve(id, systemIsDark: true).isDark)
        }
        for id in EditorThemeID.darkThemes {
            #expect(EditorTheme.resolve(id, systemIsDark: false).isDark)
        }
        #expect(!EditorTheme.resolve(.autoSystem, systemIsDark: false).isDark)
        #expect(EditorTheme.resolve(.autoSystem, systemIsDark: true).isDark)
    }

    @Test("LaTeX intelligence provides cite, ref, figure, and command completions")
    func latexIntelligenceCompletions() throws {
        let tempRoot = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let figs = tempRoot.appendingPathComponent("figures", isDirectory: true)
        try FileManager.default.createDirectory(at: figs, withIntermediateDirectories: true)
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: figs.appendingPathComponent("loss_curve.png"))

        let bib = """
        @article{vaswani2017,
          author = {Ashish Vaswani and Noam Shazeer},
          title = {Attention Is All You Need},
          year = {2017}
        }
        """
        try bib.write(to: tempRoot.appendingPathComponent("refs.bib"), atomically: true, encoding: .utf8)
        try "\\section{Intro}\\label{sec:intro}\n".write(to: tempRoot.appendingPathComponent("main.tex"), atomically: true, encoding: .utf8)

        let intel = LaTeXIntelligence.shared
        let bibEntries = intel.parseBibEntries(in: tempRoot)
        let labels = intel.parseLabels(in: tempRoot)
        let figPaths = intel.listFigureRelativePaths(in: tempRoot)
        let texPaths = intel.listTexRelativePaths(in: tempRoot)

        #expect(bibEntries.first?.key == "vaswani2017")
        #expect(labels == ["sec:intro"])
        #expect(figPaths == ["figures/loss_curve.png"])

        let citeSrc = "As shown in \\cite{vas"
        let citeRes = intel.completions(in: citeSrc, at: citeSrc.count, bibEntries: bibEntries, labels: labels, figurePaths: figPaths, texPaths: texPaths)
        #expect(citeRes?.items.first?.insertText == "vaswani2017")

        let refSrc = "See Section \\ref{sec:"
        let refRes = intel.completions(in: refSrc, at: refSrc.count, bibEntries: bibEntries, labels: labels, figurePaths: figPaths, texPaths: texPaths)
        #expect(refRes?.items.first?.insertText == "sec:intro")

        let figSrc = "\\includegraphics[width=\\linewidth]{loss"
        let figRes = intel.completions(in: figSrc, at: figSrc.count, bibEntries: bibEntries, labels: labels, figurePaths: figPaths, texPaths: texPaths)
        #expect(figRes?.items.first?.insertText == "figures/loss_curve.png")
    }

    @Test("Code folding, bracket/environment matching, and math span detection work accurately")
    func foldingBracketAndMathDetection() {
        let source = """
        \\newcommand{\\R}{\\mathbb{R}}
        \\begin{document}
        \\section{Method}
        We define $x \\in \\R$ here.
        \\begin{equation}
          y = \\alpha x + \\beta
        \\end{equation}
        \\section{Results}
        Done.
        \\end{document}
        """

        let intel = LaTeXIntelligence.shared

        // Fold regions: section Method, equation block, section Results
        let folds = intel.detectFoldRegions(in: source)
        #expect(folds.contains { $0.label == "equation" && $0.startLine == 5 && $0.endLine == 7 })
        #expect(folds.contains { $0.label == "Method" && $0.startLine == 3 && $0.endLine == 7 })

        // Environment matching
        let ns = source as NSString
        let beginEqLoc = ns.range(of: "\\begin{equation}").location + 3
        let envMatch = intel.findMatchingBracketOrEnvironment(in: source, at: beginEqLoc)
        #expect(envMatch != nil)
        #expect(ns.substring(with: envMatch!.openRange) == "\\begin{equation}")
        #expect(ns.substring(with: envMatch!.closeRange) == "\\end{equation}")

        // Math span detection (inline & display)
        let inlineLoc = ns.range(of: "x \\in").location
        let inlineMath = intel.findMathSpan(in: source, at: inlineLoc)
        #expect(inlineMath?.isDisplay == false)
        #expect(inlineMath?.latexBody == "x \\in \\R")

        let eqLoc = ns.range(of: "\\alpha").location
        let displayMath = intel.findMathSpan(in: source, at: eqLoc)
        #expect(displayMath?.isDisplay == true)
        #expect(displayMath?.latexBody.contains("\\begin{equation}") == true)

        // Custom preamble macro extraction
        let macros = intel.extractCustomMathMacros(from: source)
        #expect(macros.contains("\\newcommand{\\R}{\\mathbb{R}}"))
    }

    @Test("LaTeX word counter counts selection and whole multi-file paper accurately")
    func latexWordCounterSelectionAndWholePaper() throws {
        let tempRoot = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let sections = tempRoot.appendingPathComponent("sections", isDirectory: true)
        try FileManager.default.createDirectory(at: sections, withIntermediateDirectories: true)

        let mainTex = tempRoot.appendingPathComponent("main.tex")
        try """
        \\documentclass{article}
        \\title{Ignored Preamble Title}
        \\begin{document}
        \\section{Intro}
        Hello \\textbf{world} from \\cite{knuth1984}. % commented words ignored
        \\input{sections/body}
        \\end{document}
        """.write(to: mainTex, atomically: true, encoding: .utf8)

        let bodyTex = sections.appendingPathComponent("body.tex")
        try """
        This section has five words.
        \\begin{equation}
          a + b = c
        \\end{equation}
        """.write(to: bodyTex, atomically: true, encoding: .utf8)

        // Selection word count
        let selWords = LaTeXWordCounter.countWords(in: "Hello \\textbf{world} from \\cite{knuth1984}.")
        #expect(selWords == 3) // Hello, world, from

        // Whole paper word count: "Intro" (1) + "Hello world from" (3) + "This section has five words" (5) = 9
        let total = LaTeXWordCounter.countWholePaperWords(mainTexURL: mainTex)
        #expect(total == 9)

        // Live unsaved buffer override updates whole paper word count immediately
        let totalWithUnsaved = LaTeXWordCounter.countWholePaperWords(
            mainTexURL: mainTex,
            unsavedBuffers: [bodyTex.standardizedFileURL: "Only two."]
        )
        #expect(totalWithUnsaved == 6)
    }

    @Test("LaTeX spell check masker preserves exact length while hiding LaTeX syntax")
    func latexSpellCheckMaskerPreservesIndices() {
        let src = "\\documentclass{article}\n\\begin{document}\nHello \\cite{foo2024} $x+y$ wrld! % cmnt\n\\end{document}"
        let masked = LaTeXSpellChecker.shared.maskLaTeXForSpellCheck(src)
        #expect((masked as NSString).length == (src as NSString).length)
        #expect(!masked.contains("documentclass"))
        #expect(!masked.contains("foo2024"))
        #expect(!masked.contains("cmnt"))
        #expect(masked.contains("Hello"))
        #expect(masked.contains("wrld"))
    }

    @Test("Missing LaTeX package extractor detects missing .sty/.cls files and typography resolves")
    func missingPackageExtractionAndTypography() {
        let log = """
        ! LaTeX Error: File `aliascnt.sty' not found.
        ! LaTeX Error: File 'siunitx.sty' not found.
        """
        let missing = ShadowBuildEngine.extractMissingTeXFiles(from: log)
        #expect(missing == ["aliascnt.sty", "siunitx.sty"])

        for fam in EditorFontFamily.allCases {
            let f = TexTypography.editorFont(family: fam, size: 14)
            #expect(f.pointSize == 14)
        }
        #expect(TexTypography.uiFont().pointSize > 9)
        #expect(TexTypography.editorialHeading().pointSize > 10)
    }

    @Test("External change evaluator auto-reloads clean tabs and prompts once on dirty conflicts")
    func externalChangeEvaluatorReloadAndConflict() throws {
        let tempRoot = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let texFile = tempRoot.appendingPathComponent("main.tex")
        let v1 = "\\section{Draft v1}\nInitial text.\n"
        try v1.write(to: texFile, atomically: true, encoding: .utf8)
        let fp1 = FileFingerprint.capture(at: texFile)
        #expect(fp1 != nil)

        // 1. No external change -> unchanged
        let actUnchanged = ExternalChangeEvaluator.evaluate(
            url: texFile,
            lastKnownFingerprint: fp1,
            lastPromptedFingerprint: nil,
            savedContent: v1,
            isDirty: false
        )
        #expect(actUnchanged == .unchanged)

        // 2. External atomic write (replaces inode like VS Code / iCloud / Google Drive) on clean tab -> reloadSilently
        let v2 = "\\section{Draft v2}\nUpdated externally from another editor!\n"
        try v2.write(to: texFile, atomically: true, encoding: .utf8)
        let actCleanReload = ExternalChangeEvaluator.evaluate(
            url: texFile,
            lastKnownFingerprint: fp1,
            lastPromptedFingerprint: nil,
            savedContent: v1,
            isDirty: false
        )
        guard case .reloadSilently(let reloaded, let fp2) = actCleanReload else {
            Issue.record("Expected .reloadSilently, got \(actCleanReload)")
            return
        }
        #expect(reloaded == v2)
        #expect(fp2 != fp1)

        // 3. Another external write while tab is dirty -> promptConflict
        let v3 = "\\section{Draft v3}\nSynced from Google Drive.\n"
        try v3.write(to: texFile, atomically: true, encoding: .utf8)
        let actConflict = ExternalChangeEvaluator.evaluate(
            url: texFile,
            lastKnownFingerprint: fp2,
            lastPromptedFingerprint: nil,
            savedContent: v2,
            isDirty: true
        )
        guard case .promptConflict(let conflictText, let fp3) = actConflict else {
            Issue.record("Expected .promptConflict, got \(actConflict)")
            return
        }
        #expect(conflictText == v3)

        // 4. Re-checking same conflict fingerprint does not re-prompt
        let actNoSpam = ExternalChangeEvaluator.evaluate(
            url: texFile,
            lastKnownFingerprint: fp2,
            lastPromptedFingerprint: fp3,
            savedContent: v2,
            isDirty: true
        )
        #expect(actNoSpam == .unchanged)
    }
}
