import Foundation
import AppKit

public final class LaTeXSpellChecker {
    public static let shared = LaTeXSpellChecker()

    private init() {}

    /// Produces a same-length string where LaTeX syntax (preamble, comments, math, commands,
    /// citations, labels, refs, file paths) is replaced by spaces so `NSSpellChecker` only checks prose
    /// while preserving exact character indices!
    public func maskLaTeXForSpellCheck(_ source: String) -> String {
        let ns = source as NSString
        let length = ns.length
        guard length > 0 else { return source }

        var chars = [unichar](repeating: 0, count: length)
        ns.getCharacters(&chars, range: NSRange(location: 0, length: length))

        func blankOut(_ range: NSRange) {
            let start = max(0, range.location)
            let end = min(length, NSMaxRange(range))
            guard start < end else { return }
            for i in start..<end {
                if chars[i] != 10 && chars[i] != 13 { // keep newlines
                    chars[i] = 32 // space
                }
            }
        }

        // 1. Blank out preamble before \begin{document} (if present)
        let beginDoc = ns.range(of: "\\begin{document}")
        if beginDoc.location != NSNotFound {
            blankOut(NSRange(location: 0, length: NSMaxRange(beginDoc)))
        }
        let endDoc = ns.range(of: "\\end{document}")
        if endDoc.location != NSNotFound {
            blankOut(NSRange(location: endDoc.location, length: length - endDoc.location))
        }

        // 2. Blank out non-prose environments & display/inline math & comments & metadata commands
        let maskPatterns: [String] = [
            #"(?m)(?<!\\)%.*$"#,
            #"\\begin\{(equation\*?|align\*?|gather\*?|multline\*?|tikzpicture|verbatim|lstlisting|comment|tabular|array)\}[\s\S]*?\\end\{\1\}"#,
            #"\\\[[\s\S]*?\\\]"#,
            #"\$\$[\s\S]*?\$\$"#,
            #"\\\([\s\S]*?\\\)"#,
            #"(?<!\\)\$[^$\n]+?(?<!\\)\$"#,
            #"\\(?:cite|citep|citet|autocite|parencite|textcite|ref|eqref|autoref|cref|Cref|pageref|label|includegraphics|input|include|bibliography|bibliographystyle|addbibresource|usepackage|documentclass|begin|end|hspace|vspace|setlength|newcommand|renewcommand|url|href)\*?(?:\[[^\]]*\])*\{[^}]*\}"#,
            #"(\\[a-zA-Z@]+\*?)\[[^\]]*\]"#,
            #"\\[a-zA-Z@]+\*?"#,
            #"\\[^a-zA-Z\s]"#
        ]

        let fullRange = NSRange(location: 0, length: length)
        for pat in maskPatterns {
            guard let regex = try? NSRegularExpression(pattern: pat) else { continue }
            regex.enumerateMatches(in: source, range: fullRange) { m, _, _ in
                if let r = m?.range { blankOut(r) }
            }
        }

        // 3. Replace braces/brackets with spaces so `\textbf{word}` becomes `        word `
        for i in 0..<length {
            let c = chars[i]
            if c == 123 || c == 125 || c == 91 || c == 93 || c == 126 || c == 38 {
                chars[i] = 32
            }
        }

        return String(utf16CodeUnits: chars, count: length)
    }

    /// Returns exact misspelled word ranges in `source` using macOS `NSSpellChecker`,
    /// ignoring LaTeX commands, math, citations, labels, and comments.
    public func findMisspelledRanges(in source: String, documentTag: Int = 0) -> [NSRange] {
        let masked = maskLaTeXForSpellCheck(source)
        let ns = masked as NSString
        guard ns.length > 0 else { return [] }

        let checker = NSSpellChecker.shared
        var ranges: [NSRange] = []
        var offset = 0

        while offset < ns.length {
            let misspelled = checker.checkSpelling(
                of: masked,
                startingAt: offset,
                language: nil,
                wrap: false,
                inSpellDocumentWithTag: documentTag,
                wordCount: nil
            )
            if misspelled.location == NSNotFound || misspelled.length == 0 {
                break
            }
            // Skip all-caps acronyms (e.g. "LLM", "PDF", "RGB") and short 1-2 char tokens
            let word = ns.substring(with: misspelled)
            let isAcronym = word.count <= 5 && word == word.uppercased() && word.rangeOfCharacter(from: .uppercaseLetters) != nil
            if word.count > 2 && !isAcronym {
                ranges.append(misspelled)
            }
            let nextOffset = NSMaxRange(misspelled)
            if nextOffset <= offset { break }
            offset = nextOffset
        }

        return ranges
    }
}
