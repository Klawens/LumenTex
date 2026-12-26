import Foundation

public struct WordCountStats: Equatable {
    public let wholePaperWords: Int
    public let currentFileWords: Int
    public let selectionWords: Int?

    public init(wholePaperWords: Int, currentFileWords: Int, selectionWords: Int? = nil) {
        self.wholePaperWords = wholePaperWords
        self.currentFileWords = currentFileWords
        self.selectionWords = selectionWords
    }
}

public enum LaTeXWordCounter {
    private static let environments = try! NSRegularExpression(pattern:
        #"\\begin\{(equation\*?|align\*?|gather\*?|multline\*?|tikzpicture|verbatim\*?|lstlisting|minted|comment)\}[\s\S]*?\\end\{\1\}"#)
    private static let comments = try! NSRegularExpression(pattern: #"(?m)(?<!\\)(?:\\\\)*%[^\r\n]*"#)
    private static let inputs = try! NSRegularExpression(pattern: #"\\(?:input|include|subfile)\s*\{([^}]+)\}"#)
    private static let markup = try! NSRegularExpression(pattern:
        #"\$\$[\s\S]*?\$\$|\\\[[\s\S]*?\\\]|\\(?:cite|citep|citet|autocite|parencite|textcite|ref|eqref|autoref|cref|Cref|pageref|label|includegraphics|input|include|subfile|bibliography|bibliographystyle|addbibresource|usepackage|documentclass|begin|end|hspace|vspace|setlength|newcommand|renewcommand|pagestyle|thispagestyle|color|textcolor)\*?\s*(?:\[[^\]]*\])*\{[^}]*\}|\\[a-zA-Z@]+\*?(?:\[[^\]]*\])?|\\[^a-zA-Z\s]"#)
    private static let tokens = try! NSRegularExpression(pattern: #"[A-Za-z0-9]+(?:['’-][A-Za-z0-9]+)*|[\p{Han}\p{Hiragana}\p{Katakana}]"#)

    private static func body(_ source: String, stripPreamble: Bool) -> String {
        var text = source
        if text.contains("%") {
            text = comments.stringByReplacingMatches(in: text, range:NSRange(location:0,length:text.utf16.count),withTemplate:" ")
        }
        if text.contains("\\begin{") {
            text = environments.stringByReplacingMatches(in:text, range:NSRange(location:0,length:text.utf16.count),withTemplate:" ")
        }
        if stripPreamble, let begin = text.range(of:"\\begin{document}") {
            text = String(text[begin.upperBound...])
        }
        if let end = text.range(of:"\\end{document}") { text = String(text[..<end.lowerBound]) }
        if let end = text.range(of:"\\endinput", options:.literal) { text = String(text[..<end.lowerBound]) }
        return text
    }

    private static func proseCount(_ source: String) -> Int {
        let text = markup.stringByReplacingMatches(in:source,range:NSRange(location:0,length:source.utf16.count),withTemplate:" ")
        return tokens.numberOfMatches(in:text,range:NSRange(location:0,length:text.utf16.count))
    }

    public static func countWords(in latex: String, stripPreamble: Bool = false) -> Int {
        proseCount(body(latex,stripPreamble:stripPreamble))
    }

    /// Recursively counts words across the whole paper starting from `mainTexURL`, following `\input{...}` and `\include{...}`,
    /// using `unsavedBuffers` for any currently open/modified files so the count updates live while typing!
    public static func countWholePaperWords(
        mainTexURL: URL,
        unsavedBuffers: [URL: String] = [:]
    ) -> Int {
        var visited = Set<String>()
        return countFileRecursive(
            url: mainTexURL.standardizedFileURL,
            baseDir: mainTexURL.deletingLastPathComponent().standardizedFileURL,
            isRoot: true,
            unsavedBuffers: unsavedBuffers,
            visited: &visited
        )
    }

    private static func countFileRecursive(
        url: URL,
        baseDir: URL,
        isRoot: Bool,
        unsavedBuffers: [URL: String],
        visited: inout Set<String>
    ) -> Int {
        let std = url.standardizedFileURL
        guard visited.insert(std.resolvingSymlinksInPath().path).inserted else { return 0 }

        let source: String
        if let live = unsavedBuffers[std] {
            source = live
        } else if let disk = try? String(contentsOf: std, encoding: .utf8) {
            source = disk
        } else {
            return 0
        }

        let content = body(source,stripPreamble:isRoot)
        var total = proseCount(content)
        let ns = content as NSString
        for match in inputs.matches(in:content,range:NSRange(location:0,length:ns.length)) {
            guard !TeXStructure.escaped(ns,at:match.range.location) else { continue }
            var name = ns.substring(with:match.range(at:1)).trimmingCharacters(in:.whitespacesAndNewlines)
            if name.contains("\\") || name.isEmpty { continue }
            if (name as NSString).pathExtension.isEmpty { name += ".tex" }
            guard ["tex","ltx"].contains((name as NSString).pathExtension.lowercased()) else { continue }
            let primary = baseDir.appendingPathComponent(name).standardizedFileURL
            let local = std.deletingLastPathComponent().appendingPathComponent(name).standardizedFileURL
            let child = unsavedBuffers[primary] != nil || FileManager.default.fileExists(atPath:primary.path) ? primary : local
            total += countFileRecursive(url:child,baseDir:baseDir,isRoot:false,unsavedBuffers:unsavedBuffers,visited:&visited)
        }
        return total
    }
}
