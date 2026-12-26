import Foundation
import Testing
@testable import LumenTexCore

@Suite("Editing and reliability")
struct Release220Tests {
    @Test func multiLineEditsInvalidateUnchangedContext() {
        let text = "\\documentclass{article}\nExample 😀\n\\section{Results}" as NSString
        #expect(SyntaxHighlighter.replacesMultipleLines(text, range: NSRange(location: 0, length: text.length)))
        #expect(!SyntaxHighlighter.replacesMultipleLines(text, range: text.range(of: "Example 😀")))
        #expect(!SyntaxHighlighter.replacesMultipleLines(text, range: NSRange(location: 0, length: 1)))
        #expect(!SyntaxHighlighter.replacesMultipleLines(text, range: NSRange(location: NSNotFound, length: 0)))
    }

    @Test func incrementalLineIndexMatchesFoundation() {
        var seed: UInt64 = 187
        func pick(_ count: Int) -> Int {
            seed = 6364136223846793005 &* seed &+ 1442695040888963407
            return Int(seed >> 32) % count
        }
        var text = String(repeating:"α😊\n正文\r\nend\rX\u{2028}",count:6)
        var index = SourceLineIndex(text)
        let replacements = ["","a","🙂","e\u{301}","\r","\n","\r\n","a\nb","世界","𝛼\n","\u{2029}"]
        for _ in 0..<1200 {
            let scalars = text.unicodeScalars
            let lower = scalars.index(scalars.startIndex,offsetBy:pick(scalars.count+1))
            let upper = scalars.index(lower,offsetBy:pick(1 + min(4,scalars.distance(from:lower,to:scalars.endIndex))))
            let oldRange = NSRange(lower..<upper,in:text)
            let fragment = replacements[pick(replacements.count)]
            text = (text as NSString).replacingCharacters(in:oldRange,with:fragment)
            let ns = text as NSString
            index.update(ns,edited:NSRange(location:oldRange.location,length:fragment.utf16.count),delta:fragment.utf16.count-oldRange.length)
            var expected = [0], i = 0
            while i < ns.length {
                var end = 0, contentEnd = 0
                ns.getLineStart(nil,end:&end,contentsEnd:&contentEnd,for:NSRange(location:i,length:0))
                if end > contentEnd { expected.append(end) }
                i = end
            }
            guard index.starts == expected, index.length == ns.length else {
                Issue.record("Line starts diverged for \(text.debugDescription): \(index.starts), expected \(expected)")
                return
            }
            for row in expected.indices where index.row(at:expected[row]) != row {
                Issue.record("Line lookup failed for \(row)")
                return
            }
        }
    }

    @Test func sectionsAndFoldsRespectCommentsAndLineEndings() throws {
        for newline in ["\n","\r\n","\r"] {
            let lines = ["\\section{A \\textit{nested} title}", "🌙", "% \\section{Hidden}",
                         "\\begin{verbatim}", "\\section{Example}", "\\end{verbatim}",
                         "\\section{End}", "last 😊"]
            let text = lines.joined(separator:newline)
            let structure = TeXStructure(text)
            #expect(structure.outline.map(\.lineNumber) == [1,7])
            #expect(structure.outline.first?.title == "A \\textit{nested} title")
            let end = try #require(structure.folds.first(where: { $0.startLine == 7 }))
            #expect((text as NSString).substring(with:end.hiddenCharRange) == newline + "last 😊")
            let first = try #require(structure.folds.first(where: { $0.startLine == 1 }))
            #expect(first.endLine == 6)
            #expect(NSMaxRange(first.hiddenCharRange) == lines.prefix(6).joined(separator:newline).utf16.count)
        }
    }

    @Test func environmentOrderAndEscapedCommands() throws {
        let src = "\\begin{itemize}\nA\n\\end{itemize}\\begin{itemize}\nB\n\\end{itemize}"
        let intel = LaTeXIntelligence.shared
        #expect(intel.detectFoldRegions(in:src).map(\.endLine) == [3,5])
        let commented = "\\begin{align}\n% \\end{align}\na=b\n\\end{align}"
        let match = try #require(intel.findMatchingBracketOrEnvironment(in:commented,at:2))
        #expect(NSMaxRange(match.closeRange) == commented.utf16.count)
        #expect(intel.findMatchingBracketOrEnvironment(in:"\\\\{a}",at:3)?.closeRange.location == 4)
        #expect(intel.findMatchingBracketOrEnvironment(in:src,at:NSNotFound) == nil)
    }

    @Test func multiReferenceCompletionPreservesPreviousKey() throws {
        let text = "图 \\cref{fig:first, fig:se}"
        let loc = text.utf16.count - 1
        let match = try #require(LaTeXIntelligence.shared.completions(in:text,at:loc,bibEntries:[],labels:["fig:second"],figurePaths:[],texPaths:[]))
        let replaced = (text as NSString).replacingCharacters(in:match.replaceRange,with:match.items[0].insertText)
        #expect(replaced == "图 \\cref{fig:first, fig:second}")
        #expect(LaTeXIntelligence.shared.completions(in:"% \\se",at:5,bibEntries:[],labels:[],figurePaths:[],texPaths:[]) == nil)
    }

    private func workspace(_ operation: (URL) throws -> Void) throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("LT220-\(UUID())")
        defer { try? FileManager.default.removeItem(at:dir) }
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        try operation(dir)
    }

    @Test func wholePaperIgnoresCommentedAndTrailingInputs() throws {
        try workspace { root in
            let file = root.appendingPathComponent("paper.tex")
            let body = root.appendingPathComponent("body.tex")
            let draft = root.appendingPathComponent("draft.tex")
            try "% \\begin{document}\nPreamble\n\\begin{document}\nHello % \\input{draft}\n\\subfile{body}\n\\end{document}\nPrivate notes \\input{draft}".write(to:file,atomically:true,encoding:.utf8)
            try "Two words".write(to:body,atomically:true,encoding:.utf8)
            try "not part of the paper".write(to:draft,atomically:true,encoding:.utf8)
            #expect(LaTeXWordCounter.countWholePaperWords(mainTexURL:file) == 3)
            let request = try CodexDraft(root:root,main:file,active:file,selection:NSRange(),scope:.paper,buffers:[:])
            let prompt = try request.prompt(instruction:"Edit")
            #expect(request.documents.count == 2)
            #expect(!prompt.contains("Private notes"))
            #expect(!prompt.contains("not part of the paper"))
            #expect(request.documents[0].excerpt.hasSuffix("\\end{document}"))
        }
    }

    @Test func restoreFailureRollsBackNewFiles() throws {
        try workspace { root in
            let project = root.appendingPathComponent("src")
            let fm = FileManager.default
            try fm.createDirectory(at:project,withIntermediateDirectories:true)
            let h = ManuscriptHistory(root:project,library:root.appendingPathComponent("history"))
            try Data("blocking file".utf8).write(to:project.appendingPathComponent("z"))
            let base = try h.capture("Before",main:nil,engine:"pdflatex")
            #expect(throws:(any Error).self) { try h.replace(["new.tex":Data("new".utf8),"z/other.tex":Data()],expected:base,reason:"test") }
            #expect(!fm.fileExists(atPath:project.appendingPathComponent("new.tex").path))
            #expect(try Data(contentsOf:project.appendingPathComponent("z")) == Data("blocking file".utf8))
        }
    }

    @Test func outsideMainDoesNotPublishAnUnrelatedPDF() throws {
        try workspace { root in
            let project = root.appendingPathComponent("src")
            try FileManager.default.createDirectory(at:project,withIntermediateDirectories:true)
            let other = root.appendingPathComponent("main.tex")
            let pdf = root.appendingPathComponent("main.pdf")
            try Data("keep".utf8).write(to:pdf)
            try Data("other".utf8).write(to:other)
            try Data("inside".utf8).write(to:project.appendingPathComponent("main.tex"))
            let engine = ShadowBuildEngine(cacheBaseURL:root.appendingPathComponent("cache"))
            let result = engine.compile(projectRoot:project,mainTexURL:other,engine:.pdflatex)
            #expect(!result.success && result.summaryMessage == "Staging failed")
            #expect(try Data(contentsOf:pdf) == Data("keep".utf8))
        }
    }

    @Test func graphicsPathAndMainSelection() throws {
        let paper = "\\documentclass{article}\n\\graphicspath{{plots/}{figs/}}\n\\begin{document}\n\\includegraphics{graph}\n\\end{document}"
        let audit = ManuscriptInspector(texts:["study.tex":paper],paths:["study.tex","figs/graph.pdf"],main:"study.tex")
        #expect(!audit.issues.contains { $0.group == "Files" })
        try workspace { root in
            let main = root.appendingPathComponent("study.tex")
            try paper.write(to:main,atomically:true,encoding:.utf8)
            try "% \\documentclass{article}\n% \\begin{document}".write(to:root.appendingPathComponent("main.tex"),atomically:true,encoding:.utf8)
            #expect(ProjectScanner.detectMainTexFile(in:root)?.lastPathComponent == "study.tex")
        }
    }
}

extension Release220Tests {
    @Test func saveBetweenCodexDecisionsKeepsRemainingEditsValid() throws {
        try workspace { root in
            let file = root.appendingPathComponent("study.tex")
            try "one two three".write(to:file,atomically:true,encoding:.utf8)
            let draft = try CodexDraft(root:root,main:file,active:file,selection:NSRange(),scope:.file,buffers:[:])
            var review = try Proposal(draft:draft,changes:[
                .init(file:0,before:"one",after:"first"), .init(file:0,before:"two",after:"second"),
                .init(file:0,before:"three",after:"last")
            ])
            review.accept([0])
            try review.text(file:0).write(to:file,atomically:true,encoding:.utf8)
            try review.acknowledgeSaves()
            review.accept([1])
            let updated = try review.draft.rebased(on:review)
            #expect(updated.documents.first?.excerpt == "first second three")
            try "unrelated edit".write(to:file,atomically:true,encoding:.utf8)
            #expect(throws:ManuscriptError.self) { try review.acknowledgeSaves() }
        }
    }

    @Test func largeSyncTeXOutputDrainsBothPipes() throws {
        try workspace { root in
            let executable = root.appendingPathComponent("synctex")
            let script = """
            #!/bin/sh
            /usr/bin/yes diagnostic | /usr/bin/head -n 20000 >&2
            /usr/bin/yes extra | /usr/bin/head -n 20000
            echo 'SyncTeX result begin'
            echo 'Page:2'
            echo 'x:90'
            echo 'y:120'
            echo 'h:90'
            echo 'v:120'
            echo 'W:32'
            echo 'H:10'
            echo 'SyncTeX result end'
            """
            try script.write(to:executable,atomically:true,encoding:.utf8)
            try FileManager.default.setAttributes([.posixPermissions:0o755],ofItemAtPath:executable.path)
            let result = SyncTeXService.shared.forwardSearch(realTexURL:root.appendingPathComponent("test.tex"),line:5,
                stagingPDFURL:root.appendingPathComponent("test.pdf"),stagingRoot:root,projectRoot:root,customTeXBinPath:root.path)
            #expect(result?.page == 2)
        }
    }

    @Test func savedUnicodeIsComparedLiterally() throws {
        try workspace { root in
            let url = root.appendingPathComponent("unicode.tex")
            try "e\u{301}".write(to:url,atomically:true,encoding:.utf8)
            let result = ExternalChangeEvaluator.evaluate(url:url,lastKnownFingerprint:nil,
                lastPromptedFingerprint:nil,savedContent:"é",isDirty:true)
            guard case .promptConflict = result else {
                Issue.record("A byte-level external change was missed.")
                return
            }
        }
    }
}
