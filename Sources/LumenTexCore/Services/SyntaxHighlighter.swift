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
        theme: EditorTheme
    ) -> [(NSRange, [NSAttributedString.Key: Any])] {
        let activeRules = rules(for: kind)
        guard !activeRules.isEmpty else { return [] }

        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        guard fullRange.length > 0 else { return [] }

        let boldFont = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
        let italicFont = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)

        var results: [(NSRange, [NSAttributedString.Key: Any])] = []
        for rule in activeRules {
            let color = rule.colorProvider(theme)
            var attrs: [NSAttributedString.Key: Any] = [.foregroundColor: color]
            if rule.isBold {
                attrs[.font] = boldFont
            } else if rule.isItalic {
                attrs[.font] = italicFont
            }
            rule.regex.enumerateMatches(in: text, options: [], range: fullRange) { match, _, _ in
                guard let range = match?.range, range.length > 0 else { return }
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

    /// Applies syntax highlighting directly onto an `NSTextStorage` without breaking undo history.
    public func applyHighlighting(
        to textStorage: NSTextStorage,
        kind: FileKind,
        font: NSFont,
        theme: EditorTheme
    ) {
        let text = textStorage.string
        let fullRange = NSRange(location: 0, length: (text as NSString).length)
        guard fullRange.length > 0 else { return }

        let spans = highlightAttributes(in: text, kind: kind, font: font, theme: theme)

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
                textStorage.addAttributes(attrs, range: range)
            }
        }
        textStorage.endEditing()
    }
}
