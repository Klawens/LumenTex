import AppKit
import Foundation
import Testing
@testable import LumenTexCore

@Suite struct ReferencePreviewTests {
    @Test func referenceHit() {
        let text = #"中文🙂 \cref{one, two} and \eqref{foo} % \ref{skip}"#
        func key(_ sub:String) -> String? {
            ReferencePreview.hit(in:text, at:(text as NSString).range(of:sub).location)?.key
        }
        #expect(key("one") == "one")
        #expect(key("two") == "two")
        #expect(key("foo") == "foo")
        #expect(key("skip") == nil)
        #expect(key("and") == nil)
        #expect(ReferencePreview.hit(in:#"\verb|\ref{skip}|"#, at:10) == nil)
    }

    @Test func referenceResolution() async throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        defer { try? fm.removeItem(at:tmp) }
        let root = tmp.appendingPathComponent("paper",isDirectory:true)
        let main = root.appendingPathComponent("article.tex")
        let part = root.appendingPathComponent("section.tex")
        let picture = root.appendingPathComponent("images/plot.png")
        try fm.createDirectory(at:picture.deletingLastPathComponent(),withIntermediateDirectories:true)
        let sample = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("docs/images/icon.png")
        try fm.copyItem(at:sample,to:picture)
        try fm.createSymbolicLink(at:root.appendingPathComponent("external.png"),withDestinationURL:sample)
        let source = #"""
        \newcommand{\foo}{\alpha}
        \graphicspath{{images/}}
        \input{section}
        % \label{x}
        \begin{verbatim}\label{x}\end{verbatim}
        """#
        try source.write(to:main,atomically:true,encoding:.utf8)
        try "Old".write(to:part,atomically:true,encoding:.utf8)
        let edits = #"""
        \input{article}
        \begin{figure*}\includegraphics[width=.8\linewidth]{plot}\caption{Image}\label{x}\end{figure*}
        \begin{table}\caption{Numbers}\label{y}
        \begin{tabular}{cc}\toprule One & Two \\ \bottomrule A & B \\\end{tabular}\end{table}
        \begin{equation}\foo = \pm1\label{z}\end{equation}
        \begin{figure}\includegraphics{external.png}\label{escape}\end{figure}
        \begin{figure}\includegraphics{missing}\label{missing}\end{figure}
        """#
        func find(_ key:String, extra:String = "") throws -> ReferencePreview {
            try ReferencePreview.resolve(key:key,root:root,main:main,active:main,buffers:[part:edits+extra])
        }
        let figure = try find("x")
        guard case .figure(let url) = figure.content else { Issue.record("expected image"); return }
        #expect(url == picture)
        #expect(ReferencePreview.thumbnail(url) != nil)
        #expect(figure.location.contains("section.tex"))
        #expect(throws:ManuscriptError.self) { try find("x",extra:#"\label{x}"#) }
        for key in ["escape","missing","absent"] {
            #expect(throws:ManuscriptError.self) { try find(key) }
        }
        for key in ["y","z"] {
            let target = try find(key)
            let body: String
            switch target.content {
            case .table(let t): body = t; #expect(key=="y")
            case .equation(let e): body = e; #expect(key=="z")
            default: Issue.record("missing preview"); return
            }
            #expect(!body.contains("\\label"))
            if TeXEnvironment.shared.findExecutable("pdflatex") != nil {
                let span = MathSpan(range:NSRange(location:0,length:0),latexBody:body,isDisplay:key=="z")
                let image: NSImage = try await withCheckedThrowingContinuation { pending in
                    EquationPreviewService.shared.renderPreview(for:span,customMacros:target.macros,
                        isDarkTheme:true,isTable:key=="y") { pending.resume(with:$0) }
                }
                #expect(image.size.width > 20)
            }
        }
    }
}
