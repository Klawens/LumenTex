import Foundation
import AppKit

public final class SyntaxHighlighter {
    public struct Rule {
        public let regex: NSRegularExpression
        public let colorProvider: (EditorTheme) -> NSColor
        public let isBold: Bool
        public let isItalic: Bool

        public init(
            pattern: String,
            options: NSRegularExpression.Options = [],
            isBold: Bool = false,
            isItalic: Bool = false,
            color: @escaping (EditorTheme) -> NSColor
        ) {
            self.regex = try! NSRegularExpression(pattern: pattern, options: options)
            self.colorProvider = color
            self.isBold = isBold
            self.isItalic = isItalic
        }
    }

    private let latexRules: [Rule]
    private let bibtexRules: [Rule]
    private let logRules: [Rule]
    private let markdownRules: [Rule]
    private let pythonRules: [Rule]
    private let jsonRules: [Rule]
    private let yamlRules: [Rule]
    private let shellRules: [Rule]

    public static let shared = SyntaxHighlighter()

    private init() {
        // Order matters: later rules override earlier rules (comments always last!)
        self.latexRules = [
            Rule(pattern: #"[\{\}\[\]]"#, color: { $0.brace }),
            Rule(pattern: #"\$\$[\s\S]*?\$\$|\$[^$\n]+\$|\\\[[\s\S]*?\\\]|\\\([\s\S]*?\\\)"#, color: { $0.math }),
            Rule(pattern: ##"\\[a-zA-Z@]+\*?|\\%|\\\$|\\&|\\#|\\_|\\\{|\\\}"##, color: { $0.keyword }),
            Rule(pattern: #"\\(?:cite|citep|citet|autocite|parencite|textcite|ref|eqref|autoref|cref|Cref|pageref|label|input|include|includegraphics|bibliography|addbibresource|usepackage|documentclass)\*?(?:\[[^\]]*\])?\{[^}]*\}"#, color: { $0.reference }),
            Rule(pattern: #"\\(?:begin|end)\{[^}]+\}"#, isBold: true, color: { $0.environment }),
            Rule(pattern: #"\\(?:part|chapter|section|subsection|subsubsection|paragraph|subparagraph|title|author)\*?(?:\[[^\]]*\])?\{[^}]*\}"#, isBold: true, color: { $0.section }),
            Rule(pattern: #"(?<!\\)%.*$"#, options: [.anchorsMatchLines], isItalic: true, color: { $0.comment })
        ]

        self.bibtexRules = [
            Rule(pattern: #""(?:[^"\\]|\\.)*""#, color: { $0.string }),
            Rule(pattern: #"(?m)^\s*[a-zA-Z0-9_\-]+\s*(?==)"#, color: { $0.keyword }),
            Rule(pattern: #"@[a-zA-Z]+\s*\{[^,\s}]*"#, isBold: true, color: { $0.environment }),
            Rule(pattern: #"(?m)^\s*%.*$"#, isItalic: true, color: { $0.comment })
        ]

        self.logRules = [
            Rule(pattern: #"(?m)^(?:!.*|.+:\d+:.*)$"#, isBold: true, color: { $0.error }),
            Rule(pattern: #"(?m)^.*(?:Warning|Overfull|Underfull).*$"#, color: { $0.warning }),
            Rule(pattern: #"\\(?:newlabel|bibcite|bibdata|citation|@writefile)\b"#, color: { $0.keyword }),
            Rule(pattern: #"(?m)^===.*===$"#, isBold: true, color: { $0.section })
        ]

        self.markdownRules = [
            Rule(pattern: #"`[^`\n]+`"#, color: { $0.math }),
            Rule(pattern: #"\*\*[^*\n]+\*\*"#, isBold: true, color: { $0.environment }),
            Rule(pattern: #"(?m)^#{1,6}\s+.*$"#, isBold: true, color: { $0.section }),
            Rule(pattern: #"\[[^\]]+\]\([^)]+\)"#, color: { $0.keyword })
        ]

        self.pythonRules = [
            Rule(pattern: #"\b(?:def|class|import|from|as|return|if|elif|else|for|while|in|try|except|finally|with|yield|lambda|pass|break|continue|True|False|None|and|or|not|is|async|await)\b"#, isBold: true, color: { $0.keyword }),
            Rule(pattern: #"\b\d+(?:\.\d+)?\b"#, color: { $0.math }),
            Rule(pattern: ##"(?:"""[\s\S]*?"""|'''[\s\S]*?'''|"(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*')"##, color: { $0.string }),
            Rule(pattern: #"#.*$"#, options: [.anchorsMatchLines], isItalic: true, color: { $0.comment })
        ]

        self.jsonRules = [
            Rule(pattern: #"\b(?:true|false|null|-?\d+(?:\.\d+)?)\b"#, color: { $0.math }),
            Rule(pattern: #""(?:[^"\\]|\\.)*""#, color: { $0.string }),
            Rule(pattern: #""(?:[^"\\]|\\.)*"\s*(?=:)"#, isBold: true, color: { $0.keyword })
        ]

        self.yamlRules = [
            Rule(pattern: #"(?m)^[\s\-]*[a-zA-Z0-9_.\-]+\s*(?=:)"#, isBold: true, color: { $0.keyword }),
            Rule(pattern: #""(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'"#, color: { $0.string }),
            Rule(pattern: #"#.*$"#, options: [.anchorsMatchLines], isItalic: true, color: { $0.comment })
        ]

        self.shellRules = [
            Rule(pattern: #"\b(?:if|then|else|elif|fi|for|do|done|while|case|esac|in|function|return|export|local|echo|exit|set)\b"#, isBold: true, color: { $0.keyword }),
            Rule(pattern: #"\$\{?[a-zA-Z0-9_@#?*!]+\}?"#, color: { $0.reference }),
            Rule(pattern: #""(?:[^"\\]|\\.)*"|'[^']*'"#, color: { $0.string }),
            Rule(pattern: #"#.*$"#, options: [.anchorsMatchLines], isItalic: true, color: { $0.comment })
        ]
    }

    public func rules(for kind: FileKind) -> [Rule] {
        switch kind {
        case .latex: return latexRules
        case .bibtex: return bibtexRules
        case .texAuxOrLog: return logRules
        case .markdown: return markdownRules
        case .python: return pythonRules
        case .json: return jsonRules
        case .yaml: return yamlRules
        case .shell: return shellRules
        case .plainText, .pdf, .image, .unknown: return []
        }
    }

    public func highlightAttributes(
        in text: String,
        kind: FileKind,
        font: NSFont,
        theme: EditorTheme,
        matches: [[NSRange]]? = nil
    ) -> [(NSRange, [NSAttributedString.Key: Any])] {
        let activeRules = rules(for: kind)
        guard !activeRules.isEmpty else { return [] }

        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        guard fullRange.length > 0 else { return [] }

        let boldFont = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
        let italicFont = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)

        var results: [(NSRange, [NSAttributedString.Key: Any])] = []
        for (index, rule) in activeRules.enumerated() {
            let color = rule.colorProvider(theme)
            var attrs: [NSAttributedString.Key: Any] = [.foregroundColor: color]
            if rule.isBold {
                attrs[.font] = boldFont
            } else if rule.isItalic {
                attrs[.font] = italicFont
            }
            let ranges = (matches?.count == activeRules.count ? matches?[index] : nil) ?? rule.regex.matches(in: text, range: fullRange).map(\.range)
            for range in ranges where range.length > 0 {
                results.append((range, attrs))
            }
        }
        return results
    }

    /// Backwards-compatible overload for callers passing `isDarkMode`.
    public func highlightAttributes(
        in text: String,
        kind: FileKind,
        font: NSFont,
        isDarkMode: Bool
    ) -> [(NSRange, [NSAttributedString.Key: Any])] {
        let theme = EditorTheme.resolve(.autoSystem, systemIsDark: isDarkMode)
        return highlightAttributes(in: text, kind: kind, font: font, theme: theme)
    }

    /// Reject the fast path if any rule might span a physical line.
    /// This is deliberately conservative for unbalanced or escaped delimiters.
    private static func maySpanLines(_ units: [UInt16]) -> Bool {
        var brace = false, bracket = false
        var previous: UInt16 = 0
        for u in units {
            switch u {
            case 123: brace = true
            case 125: brace = false
            case 91:
                if previous == 92 { return true }
                bracket = true
            case 93: bracket = false
            case 40 where previous == 92, 36 where previous == 36: return true
            case 10:
                if brace || bracket { return true }
            case 13, 0x85, 0x2028, 0x2029: return true
            default: break
            }
            previous = u
        }
        return false
    }

    public static func replacesMultipleLines(_ text: NSString, range: NSRange) -> Bool {
        guard range.length > 1, range.location != NSNotFound, NSMaxRange(range) <= text.length else {
            return false
        }
        return text.rangeOfCharacter(from: .newlines, options: [], range: range).location != NSNotFound
    }

    /// Compute line boundaries off the main thread. A change to delimiters or
    /// a spanning expression invalidates the full syntax context.
    public static func affectedRange(previous: String, current: String) -> NSRange {
        let a = Array(previous.utf16), b = Array(current.utf16)
        let full = NSRange(location: 0, length: b.count)
        var start = 0
        while start < min(a.count, b.count), a[start] == b[start] { start += 1 }
        var endA = a.count, endB = b.count
        while endA > start, endB > start, a[endA - 1] == b[endB - 1] { endA -= 1; endB -= 1 }
        let ns = current as NSString
        let range = ns.lineRange(for: NSRange(location: start, length: endB - start))
        let old = (previous as NSString).lineRange(for: NSRange(location: start, length: endA - start))
        if !maySpanLines(a) && !maySpanLines(b) { return range }
        // A multiline command can extend both before and after the edited line.
        for (text, window) in [(previous, old), (current, range)] {
            let all = NSRange(location: 0, length: (text as NSString).length)
            for rule in [1, 3, 4, 5] {
                var crosses = false
                shared.latexRules[rule].regex.enumerateMatches(in: text, range: all) { match, _, stop in
                    guard let r = match?.range else { return }
                    if r.location >= NSMaxRange(window) { stop.pointee = true; return }
                    if NSMaxRange(r) > window.location &&
                        (r.location < window.location || NSMaxRange(r) > NSMaxRange(window)) {
                        crosses = true
                        stop.pointee = true
                    }
                }
                if crosses { return full }
            }
        }
        return range
    }

    /// Applies syntax highlighting directly onto an `NSTextStorage` without breaking undo history.
    public func applyHighlighting(
        to textStorage: NSTextStorage,
        kind: FileKind,
        font: NSFont,
        theme: EditorTheme,
        range: NSRange? = nil,
        matches: [[NSRange]]? = nil
    ) {
        let fullRange = range ?? NSRange(location: 0, length: textStorage.length)
        guard NSMaxRange(fullRange) <= textStorage.length else { return }
        let text = (textStorage.string as NSString).substring(with: fullRange)
        guard fullRange.length > 0 else { return }

        let spans = highlightAttributes(in: text, kind: kind, font: font, theme: theme, matches: matches)

        let para = NSMutableParagraphStyle()
        para.lineHeightMultiple = 1.24

        textStorage.beginEditing()
        textStorage.setAttributes([
            .font: font,
            .foregroundColor: theme.text,
            .paragraphStyle: para
        ], range: fullRange)
        for (range, attrs) in spans {
            if NSMaxRange(range) <= fullRange.length {
                textStorage.addAttributes(attrs, range: NSRange(location: fullRange.location + range.location, length: range.length))
            }
        }
        textStorage.endEditing()
    }
}
