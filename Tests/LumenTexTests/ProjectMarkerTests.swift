import Foundation
import Testing
@testable import LumenTexCore

struct ProjectMarkerTests {
    private func withProject(_ run: (URL, URL) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Markers-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        for path in ["docs/A Study.tex","docs/second.tex","docs/refs/data.bib","refs/library.bib","docs/chapters/section.tex",
                     "docs/plots/demo.png","figures 2/x.pdf","alternate/x.png","docs/unused.bib","docs/style.bst"] {
            let target = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories:true)
            try Data().write(to:target)
        }
        try run(root,root.appendingPathComponent("docs/A Study.tex"))
    }

    @Test func usesActualMainAndReachableChapters() throws {
        try withProject { root, main in
            let source = #"""
            \documentclass{article}
            \graphicspath{{../figures 2/}{plots/}}
            % \addbibresource{unused.bib}
            \verb|\bibliography{unused}|
            \begin{verbatim}
            \includegraphics{../alternate/x}
            \end{verbatim}
            \input{chapters/section}
            \bibliographystyle{style}
            """#
            try source.write(to: main, atomically:true, encoding:.utf8)
            try #"\bibliography{refs/data, ../refs/library.bib}\include{A Study}"#
                .write(to:root.appendingPathComponent("docs/chapters/section.tex"),atomically:true,encoding:.utf8)
            let result = ProjectMarkers.detect(root:root,main:main)
            #expect(Set(result.references.map(\.path)) == [root.path + "/docs/refs/data.bib",root.path + "/refs/library.bib"])
            #expect(Set(result.figures.map(\.path)) == [root.path + "/figures 2",root.path + "/docs/plots"])
            #expect(ProjectMarkers.detect(root:root,main:root.appendingPathComponent("docs/second.tex")) == ProjectMarkers())
        }
    }

    @Test func editedBufferAndFigureSubdirectory() throws {
        try withProject { root,main in
            let edited = #"\addbibresource[location=local]{refs/data.bib}\includegraphics*[width=\linewidth]{plots/demo}\includegraphics{atRoot.pdf}"#
            let result = ProjectMarkers.detect(root:root,main:main,buffers:[main:edited])
            #expect(result.figures.map(\.path) == [root.path + "/docs/plots"])
            #expect(result.references.map(\.path) == [root.path + "/docs/refs/data.bib"])
        }
    }

    @Test func manualChoicesPersistPerMainAndReset() throws {
        try withProject { root,main in
            let suite = "LumenTexTests.\(UUID())"
            let defaults = try #require(UserDefaults(suiteName:suite))
            defer { defaults.removePersistentDomain(forName:suite) }
            let prefs = MarkerPreferences(root:root,defaults:defaults)
            let second = root.appendingPathComponent("docs/second.tex")
            let fig = root.appendingPathComponent("alternate")
            let bib = root.appendingPathComponent("docs/unused.bib")
            prefs.set(.main,main:nil,to:main)
            prefs.set(.reference,main:main,to:bib)
            prefs.set(.figure,main:main,to:fig)
            let loaded = MarkerPreferences(root:root,defaults:defaults)
            #expect(loaded.selected(.main,main:nil) == main)
            let result = loaded.resolved(ProjectMarkers(),main:main)
            #expect(result.figures == [fig] && result.references == [bib])
            #expect(loaded.resolved(ProjectMarkers(),main:second) == ProjectMarkers())
            prefs.set(.reference,main:main,to:nil)
            try FileManager.default.removeItem(at:fig)
            #expect(loaded.resolved(ProjectMarkers(), main:main) == ProjectMarkers())
        }
    }
}
