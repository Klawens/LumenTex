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
    /// Counts prose words in a LaTeX snippet/document, ignoring comments, preamble (when full document),
    /// non-prose commands (`\cite`, `\ref`, `\label`, `\includegraphics`, `\begin`/`\end`), and markup braces.
    public static func countWords(in latex: String, stripPreamble: Bool = false) -> Int {
        var text = latex

        if stripPreamble, let startRange = text.range(of: "\\begin{document}") {
            text = String(text[startRange.upperBound...])
            if let endRange = text.range(of: "\\end{document}") {
                text = String(text[..<endRange.lowerBound])
            }
        }

        // 1. Strip LaTeX comments (unescaped % to end of line)
        let lines = text.components(separatedBy: .newlines).map { line -> String in
            var escaped = false
            for idx in line.indices {
                let ch = line[idx]
                if escaped { escaped = false; continue }
                if ch == "\\" { escaped = true }
                else if ch == "%" { return String(line[..<idx]) }
            }
            return line
        }
        text = lines.joined(separator: "\n")

        // 2. Remove non-prose environments (equation, align, tikzpicture, verbatim, lstlisting)
        let dropEnvs = ["equation", "equation*", "align", "align*", "gather", "gather*", "tikzpicture", "verbatim", "lstlisting", "comment"]
        for env in dropEnvs {
            let escapedEnv = NSRegularExpression.escapedPattern(for: env)
            text = replacingRegex(#"\\begin\{\#(escapedEnv)\}[\s\S]*?\\end\{\#(escapedEnv)\}"#, in: text, with: " ")
        }

        // 3. Remove display math \[...\] and $$...$$
        text = replacingRegex(#"\\\[[\s\S]*?\\\]|\$\$[\s\S]*?\$\$"#, in: text, with: " ")

        // 4. Remove commands whose arguments are metadata/keys rather than prose words
        let dropArgCmds = #"\\(?:cite|citep|citet|autocite|parencite|textcite|ref|eqref|autoref|cref|Cref|pageref|label|includegraphics|input|include|bibliography|bibliographystyle|addbibresource|usepackage|documentclass|begin|end|hspace|vspace|setlength|newcommand|renewcommand|pagestyle|thispagestyle|color|textcolor)\*?(?:\[[^\]]*\])*\{[^}]*\}"#
        text = replacingRegex(dropArgCmds, in: text, with: " ")

        // 5. Remove optional [...] options right after commands (e.g. \section[short]{Long})
        text = replacingRegex(#"(\\[a-zA-Z@]+\*?)\[[^\]]*\]"#, in: text, with: "$1")

        // 6. Remove remaining LaTeX command tokens (\textbf, \emph, \section, etc.) while keeping their braced prose!
        text = replacingRegex(#"\\[a-zA-Z@]+\*?"#, in: text, with: " ")
        text = replacingRegex(#"\\[^a-zA-Z\s]"#, in: text, with: " ")

        // 7. Strip braces, math $, ~, &
        text = replacingRegex(#"[\{\}\[\]\$~&^_]"#, in: text, with: " ")

        // 8. Count word tokens (supports Latin words, hyphenated words, and CJK characters)
        guard let tokenRegex = try? NSRegularExpression(pattern: #"[A-Za-z0-9]+(?:['’-][A-Za-z0-9]+)*|[\p{Han}\p{Hiragana}\p{Katakana}]"#) else {
            return 0
        }
        let ns = text as NSString
        return tokenRegex.numberOfMatches(in: text, range: NSRange(location: 0, length: ns.length))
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
        guard !visited.contains(std.path) else { return 0 }
        visited.insert(std.path)

        let source: String
        if let live = unsavedBuffers[std] {
            source = live
        } else if let disk = try? String(contentsOf: std, encoding: .utf8) {
            source = disk
        } else {
            return 0
        }

        var total = countWords(in: source, stripPreamble: isRoot)

        // Find \input{...} and \include{...} in body (ignoring commented lines)
        let body: String
        if isRoot, let r = source.range(of: "\\begin{document}") {
            body = String(source[r.upperBound...])
        } else {
            body = source
        }

        let inputRegex = try? NSRegularExpression(pattern: #"\\(?:input|include)\{([^}]+)\}"#)
        for rawLine in body.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("%") { continue }
            let ns = rawLine as NSString
            let matches = inputRegex?.matches(in: rawLine, range: NSRange(location: 0, length: ns.length)) ?? []
            for m in matches {
                var target = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
                if !target.lowercased().hasSuffix(".tex") {
                    target += ".tex"
                }
                let childURL = baseDir.appendingPathComponent(target).standardizedFileURL
                if FileManager.default.fileExists(atPath: childURL.path) || unsavedBuffers[childURL] != nil {
                    total += countFileRecursive(
                        url: childURL,
                        baseDir: baseDir,
                        isRoot: false,
                        unsavedBuffers: unsavedBuffers,
                        visited: &visited
                    )
                }
            }
        }
        return total
    }

    private static func replacingRegex(_ pattern: String, in text: String, with replacement: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let ns = text as NSString
        return regex.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: ns.length), withTemplate: replacement)
    }
}
