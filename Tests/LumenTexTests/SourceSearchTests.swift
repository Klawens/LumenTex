import Foundation
import Testing
@testable import LumenTexCore

@Suite struct SourceSearchTests {
    func apply(_ pattern: SourceSearch, _ text: String, _ value: String) throws -> String {
        let result = NSMutableString(string: text)
        for m in try pattern.matches(text).reversed() {
            result.replaceCharacters(in: m.range, with: try pattern.replacement(value, for: m, in: text as NSString))
        }
        return result as String
    }

    @Test func literalAndCase() throws {
        let s = "📝 model Model MODEL MoDeL model_1 models"
        #expect(try apply(SourceSearch("model", whole: true, preserve: true), s, "test") ==
                "📝 test Test TEST test model_1 models")
        #expect(try SourceSearch("Model", sensitive: true).matches(s).count == 1)
        #expect(try apply(SourceSearch(#"\ref{x}"#), #"See \ref{x}"#, #"\eqref{$1}"#) == #"See \eqref{$1}"#)
    }

    @Test func templatesAndOffsets() throws {
        let search = try SourceSearch(#"\\cite\{([^}]+)\}"#, regex: true)
        #expect(try apply(search, #"中😀\cite{a} \cite{b}"#, #"\citep{$1}"#) == #"中😀\citep{a} \citep{b}"#)
        #expect(try apply(SourceSearch("(a)(b)?", regex:true), "a ab", "$$:$0:$2") == "$:a: $:ab:b")
        #expect(throws: SourceSearch.Failure.invalidGroup) { try apply(search, #"\cite{a}"#, "$9") }
        #expect(throws: SourceSearch.Failure.invalidPattern) { try SourceSearch("(", regex:true) }
    }

    @Test func anchorsAndDeletion() throws {
        #expect(try apply(SourceSearch("^", regex:true), "x\ny", "% ") == "% x\n% y")
        #expect(try apply(SourceSearch(#"\d+"#, regex:true), "a12b23", "") == "ab")
        #expect(throws: SourceSearch.Failure.tooMany) { try SourceSearch("a").matches("aaa",limit:2) }
        #expect(try SourceSearch("a|b", whole:true, regex:true).matches("ab a b").count == 2)
    }

    @Test func projectBuffersAndConflicts() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root.appendingPathComponent("part"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        for name in ["part/a.tex","ref.bib","test.aux",".secret.tex","a.pdf","other.cls"] {
            try "disk".write(to:root.appendingPathComponent(name), atomically:true, encoding:.utf8)
        }
        let a = root.appendingPathComponent("part/a.tex")
        try fm.createSymbolicLink(at: root.appendingPathComponent("link.tex"), withDestinationURL:a)
        let draft = "unsaved 😀"
        let results = try SourceSearch("disk|unsaved", regex:true).project(root, buffers:[a:draft], replacement:"done")
        #expect(results.count == 3)
        let file = try #require(results.first { $0.url == a })
        #expect(file.original == draft)
        try file.validate(buffer:draft)
        #expect(throws: SourceSearch.Failure.changed) { try file.validate(buffer:"new") }
        try "changed".write(to:a, atomically:true, encoding:.utf8)
        #expect(throws: SourceSearch.Failure.changed) { try file.validate(buffer:draft) }
    }
}
