import Foundation
import Testing
import CoreGraphics
@testable import LumenTexCore

@Suite("Local manuscript review")
struct ManuscriptTests {
    final class Paper {
        let directory: URL
        let root: URL
        let archive: ManuscriptHistory
        init() throws {
            directory = FileManager.default.temporaryDirectory.appendingPathComponent("LumenReview-\(UUID().uuidString)")
            root = directory.appendingPathComponent("Paper #1")
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            archive = ManuscriptHistory(root: root, library: directory.appendingPathComponent("library"))
        }
        deinit { try? FileManager.default.removeItem(at: directory) }
        func write(_ source: String, _ file: String = "main.tex") throws {
            let url = root.appendingPathComponent(file)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try source.write(to: url, atomically: true, encoding: .utf8)
        }
        func read(_ file: String = "main.tex") throws -> String {
            try String(contentsOf: root.appendingPathComponent(file), encoding: .utf8)
        }
        func save(_ name: String = "Saved", milestone: Bool = false) throws -> ManuscriptVersion {
            try archive.capture(name, main: "main.tex", engine: "pdflatex", milestone: milestone)
        }
    }

    @Test func partialReviewPreservesOtherHunksAndCRLF() throws {
        let p = try Paper()
        try p.write("α\r\nsame\r\n2.00 dB\r\n")
        let base = try p.save()
        try p.write("β\r\nsame\r\n2.50 dB")
        let now = try p.save()
        let edits = try SourceChange.compare(base, now, history: p.archive)
        try #require(edits.count == 2)
        #expect(edits[1].numberChange == "2.00  →  2.50")
        try p.archive.accept(edits[0], from: base, current: now)
        let next = try #require(try p.archive.baseline())
        let outstanding = try SourceChange.compare(next, now, history: p.archive)
        #expect(outstanding.count == 1)
        try p.archive.reject(edits[1], current: now)
        #expect(try p.read() == "β\r\nsame\r\n2.00 dB\r\n")
        #expect(try p.archive.versions().contains { $0.milestone && $0.files == now.files })
        #expect(try SourceChange.compare(next, p.save(), history: p.archive).isEmpty)
    }

    @Test func insertionDeletionEmptyAndTable() throws {
        let p = try Paper()
        for (a,b) in [("a\n","a\nb\n"),("","Hello\n"),("Hi",""),("one\none\ntwo","one\ntwo"),
                      ("A & 3.5 \\\\\n","A & 5.6 \\\\\n"),("x\n","x"),("a\nb\nc\n","a\nc\n")] {
            try p.write(a)
            let old = try p.save()
            try p.write(b)
            let new = try p.save()
            let diff = try SourceChange.compare(old, new, history: p.archive)
            try #require(diff.count == 1)
            #expect(diff[0].applying(toOld: true) == b)
            #expect(diff[0].applying(toOld: false) == a)
            if a.contains("&") { #expect(diff[0].cells.first?.contains("Column 2") == true) }
        }
    }

    @Test func staleDiskBlocksReviewAndMultiFileRestore() throws {
        let p = try Paper()
        try p.write("start")
        try p.write("old","dir/body.tex")
        let old = try p.save()
        try p.write("new")
        try p.write("new","dir/body.tex")
        let current = try p.save()
        let change = try #require(try SourceChange.compare(old, current, history: p.archive).first(where: { $0.path == "main.tex" }))
        try p.write("external")
        #expect(throws: ManuscriptError.self) { try p.archive.reject(change, current: current) }
        #expect(throws: ManuscriptError.self) { try p.archive.accept(change, from: old, current: current) }
        #expect(throws: ManuscriptError.self) { try p.archive.restore(old, paths: Array(old.files.keys), expected: current) }
        #expect(try p.read("dir/body.tex") == "new")
        #expect(try p.read() == "external")
    }

    @Test func rejectDeletedFileAndRestoreWholeSnapshot() throws {
        let p = try Paper()
        try p.write("first")
        try p.write("pic","figs/a.png")
        let old = try p.save()
        try FileManager.default.removeItem(at: p.root.appendingPathComponent("figs/a.png"))
        let now = try p.save()
        let removed = try #require(try SourceChange.compare(old, now, history: p.archive).first)
        try p.archive.reject(removed, current: now)
        #expect(try p.read("figs/a.png") == "pic")
        try p.write("second")
        try p.write("another", "figs/a.png")
        try p.write("added","new.tex")
        try p.archive.restore(old, paths: Array(old.inputs.keys), expected: p.save())
        #expect(try p.read() == "first")
        #expect(try p.read("figs/a.png") == "pic")
        #expect(try p.read("new.tex") == "added")
    }

    @Test func symlinksAndTamperedObjectsFailClosed() throws {
        let p = try Paper()
        try p.write("start")
        let version = try p.save()
        let file = p.root.appendingPathComponent("main.tex")
        let other = p.directory.appendingPathComponent("outside.tex")
        try FileManager.default.moveItem(at: file, to: other)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: other)
        #expect(throws: ManuscriptError.self) { try p.archive.replace(["main.tex":Data()], expected: version, reason: "test") }
        #expect(throws: ManuscriptError.self) { try p.archive.verify(version, paths: ["../outside.tex"]) }
        #expect(try String(contentsOf: other, encoding: .utf8) == "start")
        let hash = try #require(version.files["main.tex"])
        try Data().write(to: p.archive.directory.appendingPathComponent("objects/" + hash))
        #expect(throws: ManuscriptError.self) { _ = try p.archive.data(hash) }
    }

    @Test func deduplicationAndRetention() throws {
        let p = try Paper()
        try p.write("initial")
        try p.write("initial","same.tex")
        try p.write("ignored","main.aux")
        let v = try p.save("Checkpoint", milestone: true)
        #expect(v.files.count == 2)
        #expect(try p.save().id == v.id)
        let objects = p.archive.directory.appendingPathComponent("objects")
        #expect(try FileManager.default.contentsOfDirectory(atPath: objects.path).count == 1)
        for i in 0..<64 { try p.write(String(i)); _ = try p.save() }
        let all = try p.archive.versions()
        #expect(all.count == 61)
        #expect(all.last == v)
        #expect(try p.archive.texts(v)["main.tex"] == "initial")
        let reopened = ManuscriptHistory(root: p.root, library: p.directory.appendingPathComponent("library"))
        #expect(try reopened.baseline() == v)
    }

    @Test func buildUsesStagedInputsAndPDFSeparately() throws {
        let p = try Paper()
        try p.write("disk")
        let staged = p.directory.appendingPathComponent("stage")
        try FileManager.default.createDirectory(at: staged, withIntermediateDirectories: true)
        try Data("compiled".utf8).write(to: staged.appendingPathComponent("main.tex"))
        try Data("pdf".utf8).write(to: staged.appendingPathComponent("main.pdf"))
        _ = try p.save()
        let build = try p.archive.capture("Built", main: "main.tex", engine: "xelatex", staging: staged)
        #expect(build.build && build.pdf != nil)
        #expect(try p.archive.texts(build)["main.tex"] == "compiled")
        #expect(try p.read() == "disk")
        #expect(try SourceChange.compare(p.save(), build, history: p.archive).count == 1)
    }

    @Test func auditAndRenameRespectCommentsUnicodeAndExactKeys() throws {
        let files = [
            "main.tex": "😀 \\citep[cf.][p. 2]{a, ab} % \\cite{a}\n\\verb|\\cite{a}|\n\\begin{verbatim}\n\\cite{a}\n\\end{verbatim}\n\\input{sec}",
            "sec.tex": "\\label{x}\\label{x} \\ref{bad}\n\\textcite{a} \\cite{unknown}\n\\includegraphics{missing}",
            "refs.bib": "@article{a, title={An {Example}}, author={Ada}, year=2020, doi={10.1234/a}}\n@book{ab,title={Other},doi={10.1234/a}}\n@book{unused,title={Other}}"
        ]
        let audit = ManuscriptInspector(texts: files, paths: Set(files.keys))
        let ref = try #require(audit.references.first { $0.key == "a" })
        #expect(ref.title == "An {Example}")
        #expect(ref.uses.count == 2)
        #expect(ref.flags.contains { $0.contains("Same DOI") })
        for expected in ["Duplicate label","Unresolved reference","Missing","Unused","Check path · missing"] {
            #expect(audit.issues.contains { $0.title.hasPrefix(expected) })
        }
        #expect(!audit.issues.contains { $0.title.contains("Check path · sec") })
        let renamed = try audit.renamed("a", to: "new")
        let changed = try #require(renamed["main.tex"])
        #expect(String(decoding:changed, as:UTF8.self) == files["main.tex"]?.replacingOccurrences(of: "{a, ab}", with: "{new, ab}"))
        #expect(throws: ManuscriptError.self) { _ = try audit.renamed("a", to: "ab") }
    }

    @Test func numericEvidenceAndLayoutChecks() throws {
        let text = "PSNR is 32.47 dB on 1019 images.\nMethod & PSNR & SSIM \\\\\nOurs & 32.74 & 0.97 \\\\\n1091 images. % TODO\n"
        let audit = ManuscriptInspector(texts: ["main.tex":text], paths: ["main.tex"], log: "Overfull \\hbox (12pt too wide)")
        #expect(audit.numbers.contains { $0.title.contains("PSNR") && $0.places.count == 2 })
        #expect(audit.numbers.contains { $0.title.contains("images") && $0.group == "Compare" })
        #expect(audit.issues.count == 1 && audit.issues.first?.group == "Layout")
        let reversed = ManuscriptInspector(texts: ["main.tex":"Achieves 33.8 dB PSNR."], paths:["main.tex"])
        #expect(reversed.numbers.first?.title.contains("33.8") == true)
    }

    @Test func detectsGraphicsOnlyAndAddedPDFPages() throws {
        func pdf(_ widths: [Int]) throws -> Data {
            let bytes = NSMutableData()
            var rect = CGRect(x: 0, y: 0, width: 240, height: 320)
            let consumer = try #require(CGDataConsumer(data: bytes))
            let context = try #require(CGContext(consumer: consumer, mediaBox: &rect, nil))
            for w in widths {
                context.beginPDFPage(nil)
                context.setFillColor(gray: 0, alpha: 1)
                context.fill(CGRect(x: 20, y: 20, width: w, height: 20))
                context.endPDFPage()
            }
            context.closePDF()
            return bytes as Data
        }
        let a = try pdf([20,40]), b = try pdf([20,60,80])
        let inspection = try PDFInspection.pages(a)
        #expect(inspection.count == 2)
        #expect(inspection[0].title.contains("240 × 320 pt"))
        #expect(try PDFInspection.pages(pdf([0]))[0].title.contains("blank page"))
        #expect(try PDFComparison.changedPages(a,b) == [2,3])
        #expect(try PDFComparison.changedPages(b,a) == [2,3])
        #expect(try PDFComparison.changedPages(a,a).isEmpty)
    }
}

extension ManuscriptTests {
    @Test func adjacentParagraphsAndOldSelections() throws {
        let p = try Paper()
        try p.write("First\\par\nSecond\\par\n")
        let first = try p.save()
        try p.write("Updated\\par\nRevised\\par\n")
        let second = try p.save()
        let changes = try SourceChange.compare(first, second, history: p.archive)
        try #require(changes.count == 2)
        try p.archive.accept(changes[0], from: first, current: second)
        let latest = try #require(try p.archive.baseline())
        #expect(throws: ManuscriptError.self) { try p.archive.accept(changes[1], from: latest, current: second) }
        try p.write("Outside changes")
        let external = try p.save()
        #expect(throws: ManuscriptError.self) { try p.archive.reject(changes[1], current: external) }
        #expect(try p.read() == "Outside changes")
    }

    @Test func bulkRenameCanBeRestored() throws {
        let p = try Paper()
        try p.write("\\cite{a} and \\cite{a,b}")
        try p.write("\\textcite{a}", "chapters/intro.tex")
        try p.write("@article{a,title={Example}}","refs.bib")
        let original = try p.save()
        let audit = try ManuscriptInspector(texts:p.archive.texts(original), paths:Set(original.files.keys))
        try p.archive.replace(audit.renamed("a", to:"Smith2025"), expected:original, reason:"rename")
        #expect(try p.read() == "\\cite{Smith2025} and \\cite{Smith2025,b}")
        #expect(try p.read("chapters/intro.tex") == "\\textcite{Smith2025}")
        #expect(try p.read("refs.bib") == "@article{Smith2025,title={Example}}")
        try p.archive.restore(original, paths:Array(original.files.keys), expected:p.save())
        #expect(try p.save().files == original.files)
    }
}
