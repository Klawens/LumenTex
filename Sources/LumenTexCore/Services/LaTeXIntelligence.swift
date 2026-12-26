import Foundation

// MARK: - Completion Models

public struct CompletionItem: Equatable {
    public enum Kind: String {
        case command
        case environment
        case citation
        case label
        case file
    }

    public let kind: Kind
    public let title: String
    public let insertText: String
    public let detail: String
    /// Cursor offset back from end of inserted text (e.g. 1 to place caret inside `{}`)
    public let cursorBackOffset: Int

    public init(kind: Kind, title: String, insertText: String, detail: String = "", cursorBackOffset: Int = 0) {
        self.kind = kind
        self.title = title
        self.insertText = insertText
        self.detail = detail
        self.cursorBackOffset = cursorBackOffset
    }
}

public struct BibEntry: Equatable {
    public let key: String
    public let title: String
    public let author: String
    public let year: String

    public var summary: String {
        var parts: [String] = []
        if !author.isEmpty { parts.append(author) }
        if !year.isEmpty { parts.append("(\(year))") }
        if !title.isEmpty { parts.append("— \(title)") }
        return parts.joined(separator: " ")
    }
}

// MARK: - Foldable Block & Math Span Models

public struct FoldRegion: Equatable {
    /// 1-based start line (remains visible as header)
    public let startLine: Int
    /// 1-based end line (last line folded)
    public let endLine: Int
    /// Character range in the document string to visually hide (starts at `\n` after startLine, ends at end of endLine)
    public let hiddenCharRange: NSRange
    public let label: String

    public var foldedLineCount: Int { max(0, endLine - startLine) }

    public init(startLine: Int, endLine: Int, hiddenCharRange: NSRange, label: String) {
        self.startLine = startLine
        self.endLine = endLine
        self.hiddenCharRange = hiddenCharRange
        self.label = label
    }
}

public struct MathSpan: Equatable {
    public let range: NSRange
    public let latexBody: String
    public let isDisplay: Bool

    public init(range: NSRange, latexBody: String, isDisplay: Bool) {
        self.range = range
        self.latexBody = latexBody
        self.isDisplay = isDisplay
    }
}

public struct BracketMatch: Equatable {
    public let openRange: NSRange
    public let closeRange: NSRange

    public init(openRange: NSRange, closeRange: NSRange) {
        self.openRange = openRange
        self.closeRange = closeRange
    }
}

// MARK: - LaTeX Project Indexer & Intelligence

public final class LaTeXIntelligence {
    public static let shared = LaTeXIntelligence()

    private init() {}

    // MARK: Built-in LaTeX Commands & Environments

    public static let commonCommands: [CompletionItem] = [
        CompletionItem(kind: .command, title: "\\section{}", insertText: "\\section{}", detail: "Section heading", cursorBackOffset: 1),
        CompletionItem(kind: .command, title: "\\subsection{}", insertText: "\\subsection{}", detail: "Subsection heading", cursorBackOffset: 1),
        CompletionItem(kind: .command, title: "\\subsubsection{}", insertText: "\\subsubsection{}", detail: "Subsubsection heading", cursorBackOffset: 1),
        CompletionItem(kind: .command, title: "\\paragraph{}", insertText: "\\paragraph{}", detail: "Paragraph heading", cursorBackOffset: 1),
        CompletionItem(kind: .command, title: "\\begin{}", insertText: "\\begin{}", detail: "Start environment", cursorBackOffset: 1),
        CompletionItem(kind: .command, title: "\\end{}", insertText: "\\end{}", detail: "End environment", cursorBackOffset: 1),
        CompletionItem(kind: .command, title: "\\textbf{}", insertText: "\\textbf{}", detail: "Bold text", cursorBackOffset: 1),
        CompletionItem(kind: .command, title: "\\textit{}", insertText: "\\textit{}", detail: "Italic text", cursorBackOffset: 1),
        CompletionItem(kind: .command, title: "\\emph{}", insertText: "\\emph{}", detail: "Emphasized text", cursorBackOffset: 1),
        CompletionItem(kind: .command, title: "\\texttt{}", insertText: "\\texttt{}", detail: "Monospace text", cursorBackOffset: 1),
        CompletionItem(kind: .command, title: "\\underline{}", insertText: "\\underline{}", detail: "Underlined text", cursorBackOffset: 1),
        CompletionItem(kind: .command, title: "\\cite{}", insertText: "\\cite{}", detail: "Citation", cursorBackOffset: 1),
        CompletionItem(kind: .command, title: "\\citep{}", insertText: "\\citep{}", detail: "Parenthetical citation", cursorBackOffset: 1),
        CompletionItem(kind: .command, title: "\\citet{}", insertText: "\\citet{}", detail: "Textual citation", cursorBackOffset: 1),
        CompletionItem(kind: .command, title: "\\ref{}", insertText: "\\ref{}", detail: "Cross-reference", cursorBackOffset: 1),
        CompletionItem(kind: .command, title: "\\eqref{}", insertText: "\\eqref{}", detail: "Equation reference", cursorBackOffset: 1),
        CompletionItem(kind: .command, title: "\\autoref{}", insertText: "\\autoref{}", detail: "Auto-named reference", cursorBackOffset: 1),
        CompletionItem(kind: .command, title: "\\cref{}", insertText: "\\cref{}", detail: "Cleveref reference", cursorBackOffset: 1),
        CompletionItem(kind: .command, title: "\\label{}", insertText: "\\label{}", detail: "Define label", cursorBackOffset: 1),
        CompletionItem(kind: .command, title: "\\caption{}", insertText: "\\caption{}", detail: "Figure/table caption", cursorBackOffset: 1),
        CompletionItem(kind: .command, title: "\\centering", insertText: "\\centering", detail: "Center float contents", cursorBackOffset: 0),
        CompletionItem(kind: .command, title: "\\includegraphics[]{}", insertText: "\\includegraphics[width=\\linewidth]{}", detail: "Include figure", cursorBackOffset: 1),
        CompletionItem(kind: .command, title: "\\input{}", insertText: "\\input{}", detail: "Input .tex file", cursorBackOffset: 1),
        CompletionItem(kind: .command, title: "\\include{}", insertText: "\\include{}", detail: "Include chapter", cursorBackOffset: 1),
        CompletionItem(kind: .command, title: "\\usepackage{}", insertText: "\\usepackage{}", detail: "Load package", cursorBackOffset: 1),
        CompletionItem(kind: .command, title: "\\newcommand{}{}", insertText: "\\newcommand{}{}", detail: "Define macro", cursorBackOffset: 3),
        CompletionItem(kind: .command, title: "\\footnote{}", insertText: "\\footnote{}", detail: "Footnote", cursorBackOffset: 1),
        CompletionItem(kind: .command, title: "\\item ", insertText: "\\item ", detail: "List item", cursorBackOffset: 0),
        CompletionItem(kind: .command, title: "\\frac{}{}", insertText: "\\frac{}{}", detail: "Fraction", cursorBackOffset: 3),
        CompletionItem(kind: .command, title: "\\sqrt{}", insertText: "\\sqrt{}", detail: "Square root", cursorBackOffset: 1),
        CompletionItem(kind: .command, title: "\\sum_{}^{}", insertText: "\\sum_{}^{}", detail: "Summation", cursorBackOffset: 4),
        CompletionItem(kind: .command, title: "\\int_{}^{}", insertText: "\\int_{}^{}", detail: "Integral", cursorBackOffset: 4),
        CompletionItem(kind: .command, title: "\\prod_{}^{}", insertText: "\\prod_{}^{}", detail: "Product", cursorBackOffset: 4),
        CompletionItem(kind: .command, title: "\\lim_{}", insertText: "\\lim_{}", detail: "Limit", cursorBackOffset: 1),
        CompletionItem(kind: .command, title: "\\mathbb{}", insertText: "\\mathbb{}", detail: "Blackboard bold", cursorBackOffset: 1),
        CompletionItem(kind: .command, title: "\\mathcal{}", insertText: "\\mathcal{}", detail: "Calligraphic math", cursorBackOffset: 1),
        CompletionItem(kind: .command, title: "\\mathbf{}", insertText: "\\mathbf{}", detail: "Bold math", cursorBackOffset: 1),
        CompletionItem(kind: .command, title: "\\text{}", insertText: "\\text{}", detail: "Text in math mode", cursorBackOffset: 1),
        CompletionItem(kind: .command, title: "\\left( \\right)", insertText: "\\left(  \\right)", detail: "Auto-sized parens", cursorBackOffset: 8),
        CompletionItem(kind: .command, title: "\\alpha", insertText: "\\alpha", detail: "α", cursorBackOffset: 0),
        CompletionItem(kind: .command, title: "\\beta", insertText: "\\beta", detail: "β", cursorBackOffset: 0),
        CompletionItem(kind: .command, title: "\\gamma", insertText: "\\gamma", detail: "γ", cursorBackOffset: 0),
        CompletionItem(kind: .command, title: "\\delta", insertText: "\\delta", detail: "δ", cursorBackOffset: 0),
        CompletionItem(kind: .command, title: "\\epsilon", insertText: "\\epsilon", detail: "ε", cursorBackOffset: 0),
        CompletionItem(kind: .command, title: "\\theta", insertText: "\\theta", detail: "θ", cursorBackOffset: 0),
        CompletionItem(kind: .command, title: "\\lambda", insertText: "\\lambda", detail: "λ", cursorBackOffset: 0),
        CompletionItem(kind: .command, title: "\\mu", insertText: "\\mu", detail: "μ", cursorBackOffset: 0),
        CompletionItem(kind: .command, title: "\\pi", insertText: "\\pi", detail: "π", cursorBackOffset: 0),
        CompletionItem(kind: .command, title: "\\sigma", insertText: "\\sigma", detail: "σ", cursorBackOffset: 0),
        CompletionItem(kind: .command, title: "\\omega", insertText: "\\omega", detail: "ω", cursorBackOffset: 0),
        CompletionItem(kind: .command, title: "\\partial", insertText: "\\partial", detail: "∂", cursorBackOffset: 0),
        CompletionItem(kind: .command, title: "\\nabla", insertText: "\\nabla", detail: "∇", cursorBackOffset: 0),
        CompletionItem(kind: .command, title: "\\infty", insertText: "\\infty", detail: "∞", cursorBackOffset: 0),
        CompletionItem(kind: .command, title: "\\approx", insertText: "\\approx", detail: "≈", cursorBackOffset: 0),
        CompletionItem(kind: .command, title: "\\leq", insertText: "\\leq", detail: "≤", cursorBackOffset: 0),
        CompletionItem(kind: .command, title: "\\geq", insertText: "\\geq", detail: "≥", cursorBackOffset: 0),
        CompletionItem(kind: .command, title: "\\neq", insertText: "\\neq", detail: "≠", cursorBackOffset: 0),
        CompletionItem(kind: .command, title: "\\rightarrow", insertText: "\\rightarrow", detail: "→", cursorBackOffset: 0),
        CompletionItem(kind: .command, title: "\\Rightarrow", insertText: "\\Rightarrow", detail: "⇒", cursorBackOffset: 0),
        CompletionItem(kind: .command, title: "\\forall", insertText: "\\forall", detail: "∀", cursorBackOffset: 0),
        CompletionItem(kind: .command, title: "\\exists", insertText: "\\exists", detail: "∃", cursorBackOffset: 0),
        CompletionItem(kind: .command, title: "\\toprule", insertText: "\\toprule", detail: "booktabs top rule", cursorBackOffset: 0),
        CompletionItem(kind: .command, title: "\\midrule", insertText: "\\midrule", detail: "booktabs mid rule", cursorBackOffset: 0),
        CompletionItem(kind: .command, title: "\\bottomrule", insertText: "\\bottomrule", detail: "booktabs bottom rule", cursorBackOffset: 0)
    ]

    public static let commonEnvironments: [String] = [
        "document", "abstract", "figure", "figure*", "table", "table*", "tabular",
        "equation", "equation*", "align", "align*", "gather", "gather*", "multline",
        "itemize", "enumerate", "description", "center", "minipage", "subfigure",
        "theorem", "lemma", "proposition", "corollary", "definition", "proof", "remark",
        "frame", "block", "columns", "column", "verbatim", "lstlisting", "algorithm", "algorithmic",
        "bmatrix", "pmatrix", "vmatrix", "cases", "split"
    ]

    // MARK: Project Indexing (.bib keys, \label, figures, .tex inputs)

    public func parseBibEntries(in projectRoot: URL) -> [BibEntry] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: projectRoot,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }

        return parseBibFiles(enumerator.compactMap { $0 as? URL })
    }

    func parseBibFiles(_ urls: [URL]) -> [BibEntry] {
        var entries: [BibEntry] = []
        var seen = Set<String>()
        let entryRegex = try? NSRegularExpression(pattern: #"@([a-zA-Z]+)\s*\{\s*([^,\s]+)\s*,"#)
        let titleRegex = try? NSRegularExpression(pattern: #"(?i)\btitle\s*=\s*[\{\"]([^\}\"]+)[\}\"]"#)
        let authorRegex = try? NSRegularExpression(pattern: #"(?i)\bauthor\s*=\s*[\{\"]([^\}\"]+)[\}\"]"#)
        let yearRegex = try? NSRegularExpression(pattern: #"(?i)\byear\s*=\s*[\{\"]?(\d{4})[\}\"]?"#)

        for url in urls {
            guard url.pathExtension.lowercased() == "bib",
                  let content = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let ns = content as NSString
            let matches = entryRegex?.matches(in: content, range: NSRange(location: 0, length: ns.length)) ?? []
            for (idx, match) in matches.enumerated() {
                let type = ns.substring(with: match.range(at: 1)).lowercased()
                if type == "comment" || type == "string" || type == "preamble" { continue }
                let key = ns.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !key.isEmpty, !seen.contains(key) else { continue }
                seen.insert(key)

                let bodyStart = NSMaxRange(match.range)
                let bodyEnd = (idx + 1 < matches.count) ? matches[idx + 1].range.location : ns.length
                let bodyRange = NSRange(location: bodyStart, length: max(0, bodyEnd - bodyStart))

                let title = firstGroup(titleRegex, in: content, range: bodyRange)?
                    .replacingOccurrences(of: "\n", with: " ")
                    .replacingOccurrences(of: "{", with: "")
                    .replacingOccurrences(of: "}", with: "") ?? ""
                let author = firstGroup(authorRegex, in: content, range: bodyRange)?
                    .components(separatedBy: " and ").first?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let year = firstGroup(yearRegex, in: content, range: bodyRange) ?? ""

                entries.append(BibEntry(key: key, title: title, author: author, year: year))
            }
        }
        return entries.sorted { $0.key.localizedCaseInsensitiveCompare($1.key) == .orderedAscending }
    }

    public func parseLabels(in projectRoot: URL, extraActiveSource: String? = nil) -> [String] {
        parseLabelFiles(ProjectScanner.findAllTexFiles(in: projectRoot), extraActiveSource: extraActiveSource)
    }

    func parseLabelFiles(_ urls: [URL], extraActiveSource: String? = nil) -> [String] {
        var labels = Set<String>()
        let regex = try? NSRegularExpression(pattern: #"\\label\{([^}]+)\}"#)

        func scan(_ text: String) {
            let ns = text as NSString
            regex?.enumerateMatches(in: text, range: NSRange(location: 0, length: ns.length)) { m, _, _ in
                if let m = m {
                    let lbl = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
                    if !lbl.isEmpty { labels.insert(lbl) }
                }
            }
        }

        if let extra = extraActiveSource { scan(extra) }

        for texURL in urls {
            if let text = try? String(contentsOf: texURL, encoding: .utf8) {
                scan(text)
            }
        }
        return labels.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    public func listFigureRelativePaths(in projectRoot: URL) -> [String] {
        let fm = FileManager.default
        let stdRoot = projectRoot.standardizedFileURL
        let rootPrefix = stdRoot.path.hasSuffix("/") ? stdRoot.path : stdRoot.path + "/"
        guard let enumerator = fm.enumerator(
            at: stdRoot,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }

        var results: [String] = []
        for case let url as URL in enumerator {
            let kind = FileKind.detect(for: url)
            if kind == .image || kind == .pdf {
                let p = url.standardizedFileURL.path
                if p.hasPrefix(rootPrefix) {
                    results.append(String(p.dropFirst(rootPrefix.count)))
                }
            }
        }
        return results.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    public func listTexRelativePaths(in projectRoot: URL) -> [String] {
        let stdRoot = projectRoot.standardizedFileURL
        let rootPrefix = stdRoot.path.hasSuffix("/") ? stdRoot.path : stdRoot.path + "/"
        return ProjectScanner.findAllTexFiles(in: stdRoot).compactMap { url in
            let p = url.standardizedFileURL.path
            guard p.hasPrefix(rootPrefix) else { return nil }
            let rel = String(p.dropFirst(rootPrefix.count))
            return (rel as NSString).deletingPathExtension
        }
    }

    /// Context-aware completions at `cursorLocation` in `text`.
    /// Returns `(replaceRange, [CompletionItem])`.
    public func completions(
        in text: String,
        at cursorLocation: Int,
        bibEntries: [BibEntry],
        labels: [String],
        figurePaths: [String],
        texPaths: [String]
    ) -> (replaceRange: NSRange, items: [CompletionItem])? {
        let ns = text as NSString
        let loc = min(max(0, cursorLocation), ns.length)
        let lineRange = ns.lineRange(for: NSRange(location: loc, length: 0))
        let prefixOnLine = ns.substring(with: NSRange(location: lineRange.location, length: loc - lineRange.location))

        // 1. Inside \cite{...}, \citep{...}, \citet{...}, \autocite{...}, \parencite{...}
        if let m = lastMatch(#"\\(?:cite|citep|citet|autocite|parencite|textcite|citeauthor|citeyear)\*?(?:\[[^\]]*\])*\{([^}]*)$"#, in: prefixOnLine) {
            let inside = (prefixOnLine as NSString).substring(with: m.range(at: 1))
            let partialKey = inside.components(separatedBy: ",").last?.trimmingCharacters(in: .whitespaces) ?? ""
            let replaceLen = (partialKey as NSString).length
            let replaceRange = NSRange(location: loc - replaceLen, length: replaceLen)
            let filtered = bibEntries.filter {
                partialKey.isEmpty ||
                $0.key.localizedCaseInsensitiveContains(partialKey) ||
                $0.title.localizedCaseInsensitiveContains(partialKey) ||
                $0.author.localizedCaseInsensitiveContains(partialKey)
            }.prefix(25).map {
                CompletionItem(kind: .citation, title: $0.key, insertText: $0.key, detail: $0.summary)
            }
            return filtered.isEmpty ? nil : (replaceRange, Array(filtered))
        }

        // 2. Inside \ref{...}, \eqref{...}, \autoref{...}, \cref{...}, \Cref{...}, \pageref{...}
        if let m = lastMatch(#"\\(?:ref|eqref|autoref|cref|Cref|pageref|nameref)\{([^}]*)$"#, in: prefixOnLine) {
            let partial = (prefixOnLine as NSString).substring(with: m.range(at: 1))
            let replaceRange = NSRange(location: loc - (partial as NSString).length, length: (partial as NSString).length)
            let filtered = labels.filter {
                partial.isEmpty || $0.localizedCaseInsensitiveContains(partial)
            }.prefix(25).map {
                CompletionItem(kind: .label, title: $0, insertText: $0, detail: "Label")
            }
            return filtered.isEmpty ? nil : (replaceRange, Array(filtered))
        }

        // 3. Inside \begin{...} or \end{...}
        if let m = lastMatch(#"\\(?:begin|end)\{([a-zA-Z0-9_\*]*)$"#, in: prefixOnLine) {
            let partial = (prefixOnLine as NSString).substring(with: m.range(at: 1))
            let replaceRange = NSRange(location: loc - (partial as NSString).length, length: (partial as NSString).length)
            let filtered = Self.commonEnvironments.filter {
                partial.isEmpty || $0.localizedCaseInsensitiveContains(partial)
            }.prefix(20).map {
                CompletionItem(kind: .environment, title: $0, insertText: $0, detail: "Environment")
            }
            return filtered.isEmpty ? nil : (replaceRange, Array(filtered))
        }

        // 4. Inside \includegraphics[...]{...}
        if let m = lastMatch(#"\\includegraphics(?:\[[^\]]*\])?\{([^}]*)$"#, in: prefixOnLine) {
            let partial = (prefixOnLine as NSString).substring(with: m.range(at: 1))
            let replaceRange = NSRange(location: loc - (partial as NSString).length, length: (partial as NSString).length)
            let filtered = figurePaths.filter {
                partial.isEmpty || $0.localizedCaseInsensitiveContains(partial)
            }.prefix(25).map {
                CompletionItem(kind: .file, title: $0, insertText: $0, detail: "Figure")
            }
            return filtered.isEmpty ? nil : (replaceRange, Array(filtered))
        }

        // 5. Inside \input{...} or \include{...}
        if let m = lastMatch(#"\\(?:input|include)\{([^}]*)$"#, in: prefixOnLine) {
            let partial = (prefixOnLine as NSString).substring(with: m.range(at: 1))
            let replaceRange = NSRange(location: loc - (partial as NSString).length, length: (partial as NSString).length)
            let filtered = texPaths.filter {
                partial.isEmpty || $0.localizedCaseInsensitiveContains(partial)
            }.prefix(25).map {
                CompletionItem(kind: .file, title: $0, insertText: $0, detail: "LaTeX file")
            }
            return filtered.isEmpty ? nil : (replaceRange, Array(filtered))
        }

        // 6. Typing a \command (at least 2 chars like `\s`)
        if let m = lastMatch(#"(\\[a-zA-Z]{1,})$"#, in: prefixOnLine) {
            let partial = (prefixOnLine as NSString).substring(with: m.range(at: 1))
            let replaceRange = NSRange(location: loc - (partial as NSString).length, length: (partial as NSString).length)
            let lower = partial.lowercased()
            let filtered = Self.commonCommands.filter {
                $0.title.lowercased().hasPrefix(lower)
            }.prefix(20)
            return filtered.isEmpty ? nil : (replaceRange, Array(filtered))
        }

        return nil
    }

    // MARK: Bracket & Environment Matching

    public func findMatchingBracketOrEnvironment(in text: String, at cursorLocation: Int) -> BracketMatch? {
        let ns = text as NSString
        guard ns.length > 0 else { return nil }

        // 1. Check if cursor is inside a \begin{env} or \end{env}
        if let envMatch = findMatchingEnvironment(in: text, at: cursorLocation) {
            return envMatch
        }

        // 2. Check character immediately before or at cursor for {}, [], ()
        let pairs: [(unichar, unichar, Bool)] = [
            (123, 125, true),  // { }
            (91, 93, true),    // [ ]
            (40, 41, true),    // ( )
            (125, 123, false), // } {
            (93, 91, false),   // ] [
            (41, 40, false)    // ) (
        ]

        let candidates = [cursorLocation - 1, cursorLocation].filter { $0 >= 0 && $0 < ns.length }
        for pos in candidates {
            let ch = ns.character(at: pos)
            guard let (_, matchChar, forward) = pairs.first(where: { $0.0 == ch }) else { continue }
            // Skip escaped \{ \}
            if pos > 0 && ns.character(at: pos - 1) == 92 { continue }

            var depth = 0
            if forward {
                var i = pos
                while i < ns.length {
                    let c = ns.character(at: i)
                    let escaped = (i > 0 && ns.character(at: i - 1) == 92)
                    if !escaped {
                        if c == ch { depth += 1 }
                        else if c == matchChar {
                            depth -= 1
                            if depth == 0 {
                                return BracketMatch(
                                    openRange: NSRange(location: pos, length: 1),
                                    closeRange: NSRange(location: i, length: 1)
                                )
                            }
                        }
                    }
                    i += 1
                }
            } else {
                var i = pos
                while i >= 0 {
                    let c = ns.character(at: i)
                    let escaped = (i > 0 && ns.character(at: i - 1) == 92)
                    if !escaped {
                        if c == ch { depth += 1 }
                        else if c == matchChar {
                            depth -= 1
                            if depth == 0 {
                                return BracketMatch(
                                    openRange: NSRange(location: i, length: 1),
                                    closeRange: NSRange(location: pos, length: 1)
                                )
                            }
                        }
                    }
                    i -= 1
                }
            }
        }
        return nil
    }

    private func findMatchingEnvironment(in text: String, at cursorLocation: Int) -> BracketMatch? {
        guard let regex = try? NSRegularExpression(pattern: #"\\(begin|end)\{([^}]+)\}"#) else { return nil }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard let activeIdx = matches.firstIndex(where: {
            cursorLocation >= $0.range.location && cursorLocation <= NSMaxRange($0.range)
        }) else { return nil }

        let active = matches[activeIdx]
        let kind = ns.substring(with: active.range(at: 1))
        let envName = ns.substring(with: active.range(at: 2))

        if kind == "begin" {
            var depth = 0
            for i in activeIdx..<matches.count {
                let m = matches[i]
                let k = ns.substring(with: m.range(at: 1))
                let n = ns.substring(with: m.range(at: 2))
                guard n == envName else { continue }
                if k == "begin" { depth += 1 }
                else {
                    depth -= 1
                    if depth == 0 {
                        return BracketMatch(openRange: active.range, closeRange: m.range)
                    }
                }
            }
        } else {
            var depth = 0
            for i in stride(from: activeIdx, through: 0, by: -1) {
                let m = matches[i]
                let k = ns.substring(with: m.range(at: 1))
                let n = ns.substring(with: m.range(at: 2))
                guard n == envName else { continue }
                if k == "end" { depth += 1 }
                else {
                    depth -= 1
                    if depth == 0 {
                        return BracketMatch(openRange: m.range, closeRange: active.range)
                    }
                }
            }
        }
        return nil
    }

    // MARK: Code Folding Detection (\begin...\end and \section/\subsection)

    public func detectFoldRegions(in text: String) -> [FoldRegion] {
        let ns = text as NSString
        guard ns.length > 0 else { return [] }

        // Build 1-based line ranges
        var lineRanges: [NSRange] = []
        var pos = 0
        while pos < ns.length {
            let r = ns.lineRange(for: NSRange(location: pos, length: 0))
            lineRanges.append(r)
            if NSMaxRange(r) <= pos { break }
            pos = NSMaxRange(r)
        }
        guard lineRanges.count >= 2 else { return [] }

        var regions: [FoldRegion] = []
        var usedStartLines = Set<Int>()

        // 1. \begin{env} ... \end{env} blocks (skip \begin{document} so user doesn't accidentally hide the whole paper)
        let beginRegex = try? NSRegularExpression(pattern: #"\\begin\{([^}]+)\}"#)
        let endRegex = try? NSRegularExpression(pattern: #"\\end\{([^}]+)\}"#)
        var envStack: [(name: String, startLine: Int)] = []

        for (idx, lr) in lineRanges.enumerated() {
            let lineNum = idx + 1
            let raw = ns.substring(with: lr)
            let code = stripComment(raw)
            let codeNS = code as NSString
            let codeRange = NSRange(location: 0, length: codeNS.length)

            let begins = beginRegex?.matches(in: code, range: codeRange) ?? []
            let ends = endRegex?.matches(in: code, range: codeRange) ?? []

            for b in begins {
                let name = codeNS.substring(with: b.range(at: 1))
                envStack.append((name, lineNum))
            }
            for e in ends {
                let name = codeNS.substring(with: e.range(at: 1))
                if let matchIdx = envStack.lastIndex(where: { $0.name == name }) {
                    let open = envStack.remove(at: matchIdx)
                    if name != "document" && lineNum > open.startLine && !usedStartLines.contains(open.startLine) {
                        if let hidden = hiddenRange(startLine: open.startLine, endLine: lineNum, lineRanges: lineRanges, totalLength: ns.length) {
                            regions.append(FoldRegion(startLine: open.startLine, endLine: lineNum, hiddenCharRange: hidden, label: name))
                            usedStartLines.insert(open.startLine)
                        }
                    }
                }
            }
        }

        // 2. Sectioning blocks (\part, \chapter, \section, \subsection, \subsubsection)
        let secRegex = try? NSRegularExpression(pattern: #"\\(part|chapter|section|subsection|subsubsection)\*?(?:\[[^\]]*\])?\{([^}]+)\}"#)
        let secLevels: [String: Int] = ["part": 0, "chapter": 1, "section": 2, "subsection": 3, "subsubsection": 4]
        var secHeaders: [(line: Int, level: Int, title: String)] = []
        var endDocLine = lineRanges.count

        for (idx, lr) in lineRanges.enumerated() {
            let lineNum = idx + 1
            let code = stripComment(ns.substring(with: lr))
            if code.contains("\\end{document}") {
                endDocLine = max(1, lineNum - 1)
            }
            let codeNS = code as NSString
            if let m = secRegex?.firstMatch(in: code, range: NSRange(location: 0, length: codeNS.length)) {
                let cmd = codeNS.substring(with: m.range(at: 1))
                let title = codeNS.substring(with: m.range(at: 2))
                secHeaders.append((lineNum, secLevels[cmd] ?? 2, title))
            }
        }

        for (i, hdr) in secHeaders.enumerated() {
            guard !usedStartLines.contains(hdr.line) else { continue }
            var endLine = endDocLine
            for j in (i + 1)..<secHeaders.count {
                if secHeaders[j].level <= hdr.level {
                    endLine = secHeaders[j].line - 1
                    break
                }
            }
            // Trim trailing blank lines from section fold
            while endLine > hdr.line {
                let txt = ns.substring(with: lineRanges[endLine - 1]).trimmingCharacters(in: .whitespacesAndNewlines)
                if txt.isEmpty { endLine -= 1 } else { break }
            }
            if endLine > hdr.line,
               let hidden = hiddenRange(startLine: hdr.line, endLine: endLine, lineRanges: lineRanges, totalLength: ns.length) {
                regions.append(FoldRegion(startLine: hdr.line, endLine: endLine, hiddenCharRange: hidden, label: hdr.title))
                usedStartLines.insert(hdr.line)
            }
        }

        return regions.sorted { $0.startLine < $1.startLine }
    }

    private func hiddenRange(startLine: Int, endLine: Int, lineRanges: [NSRange], totalLength: Int) -> NSRange? {
        guard startLine >= 1, endLine <= lineRanges.count, endLine > startLine else { return nil }
        let startLR = lineRanges[startLine - 1]
        let endLR = lineRanges[endLine - 1]
        // Hide starting from the newline at the end of startLine (so startLine remains visible!) through end of endLine (excluding endLine's trailing newline if present? Actually include startLine's \n through the char before endLine's \n so next line starts cleanly on a new line!)
        let startPos = max(startLR.location, NSMaxRange(startLR) - 1)
        let endPos: Int
        if endLR.length > 0 && NSMaxRange(endLR) <= totalLength {
            // Leave trailing newline of endLine so the line after endLine stays on its own line
            endPos = NSMaxRange(endLR) - 1
        } else {
            endPos = NSMaxRange(endLR)
        }
        let length = max(0, endPos - startPos)
        guard length > 0, startPos + length <= totalLength else { return nil }
        return NSRange(location: startPos, length: length)
    }

    // MARK: Math Span Detection (for Live Equation Hover Preview)

    public func findMathSpan(in text: String, at charIndex: Int) -> MathSpan? {
        let ns = text as NSString
        guard charIndex >= 0 && charIndex <= ns.length else { return nil }

        let patterns: [(String, Bool)] = [
            (#"\\begin\{(equation\*?|align\*?|gather\*?|multline\*?)\}([\s\S]*?)\\end\{\1\}"#, true),
            (#"\\\[([\s\S]*?)\\\]"#, true),
            (#"\$\$([\s\S]*?)\$\$"#, true),
            (#"\\\(([\s\S]*?)\\\)"#, false),
            (#"(?<!\\)\$([^$\n]+?)(?<!\\)\$"#, false)
        ]

        for (pat, isDisplay) in patterns {
            guard let regex = try? NSRegularExpression(pattern: pat) else { continue }
            let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
            for m in matches {
                if charIndex >= m.range.location && charIndex <= NSMaxRange(m.range) {
                    let full = ns.substring(with: m.range)
                    let body: String
                    if m.numberOfRanges >= 3 {
                        // Named math environment (\begin{align}...\end{align}) — keep full environment so align works!
                        body = full
                    } else if m.numberOfRanges >= 2 {
                        body = ns.substring(with: m.range(at: 1))
                    } else {
                        body = full
                    }
                    let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        return MathSpan(range: m.range, latexBody: trimmed, isDisplay: isDisplay)
                    }
                }
            }
        }
        return nil
    }

    /// Extracts `\newcommand`, `\renewcommand`, `\DeclareMathOperator`, `\def` macros from a LaTeX preamble
    /// so custom user macros render properly inside live equation hover popovers.
    public func extractCustomMathMacros(from source: String) -> String {
        let lines = source.components(separatedBy: .newlines)
        var macros: [String] = []
        for raw in lines {
            let trimmed = stripComment(raw).trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("\\begin{document}") { break }
            if trimmed.hasPrefix("\\newcommand") ||
               trimmed.hasPrefix("\\providecommand") ||
               trimmed.hasPrefix("\\DeclareMathOperator") ||
               trimmed.hasPrefix("\\def\\") {
                macros.append(trimmed)
            }
        }
        return macros.joined(separator: "\n")
    }

    // MARK: Helpers

    private func firstGroup(_ regex: NSRegularExpression?, in text: String, range: NSRange) -> String? {
        guard let m = regex?.firstMatch(in: text, range: range), m.numberOfRanges > 1 else { return nil }
        return (text as NSString).substring(with: m.range(at: 1))
    }

    private func lastMatch(_ pattern: String, in text: String) -> NSTextCheckingResult? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        return regex.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length)).last
    }

    private func stripComment(_ line: String) -> String {
        var escaped = false
        for idx in line.indices {
            let ch = line[idx]
            if escaped { escaped = false; continue }
            if ch == "\\" { escaped = true }
            else if ch == "%" { return String(line[..<idx]) }
        }
        return line
    }
}
