import Foundation

/// Formatting changes only the horizontal space following a sentence. The
/// scanner always starts at the top, even when a selection begins inside math.
public enum SentenceFormatter {
    private static let tokens = try! NSRegularExpression(pattern:
        #"\\(?:verb\*?|lstinline)(?![a-zA-Z])(?:\[[^\]\r\n]*\])?([^\sA-Za-z*])[^\r\n]*?\1|\\(?:begin|end)\s*\{([^{}\r\n]+)\}|\\(?:[a-zA-Z@]+|[^\r\n])|%[^\r\n]*|\$\$?|\r\n|[\r\n{}]|[.。．]+[”’」』】）》）)"'»]*[ \t]*"#)
    private static let protected = Set("""
        math displaymath equation align alignat aligned alignedat multline gather gathered flalign eqnarray
        split array cases matrix pmatrix bmatrix Bmatrix vmatrix Vmatrix subequations
        verbatim Verbatim lstlisting minted comment filecontents tikzpicture pgfpicture picture
        tabular tabularx longtable tabulary tblr longtblr thebibliography algorithm algorithmic
        """.split(whereSeparator: \.isWhitespace).map(String.init))
    private static let abbreviations = Set("""
        e.g i.e cf vs viz fig figs eq eqs ref refs sec secs ch chap tab tabs alg algs approx
        no nos vol vols p pp dr mr mrs ms prof jr sr st dept ed eds rev incl resp esp eg ie
        z.b d.h abb bzw usw
        """.split(whereSeparator: \.isWhitespace).map(String.init))

    private static func abbreviation(_ s: NSString, _ position: Int, _ lineStart: Int) -> Bool {
        var i = position
        while i > lineStart && position - i < 24 {
            let u = s.character(at: i - 1)
            guard (65...90).contains(u) || (97...122).contains(u) || u == 46 else { break }
            i -= 1
        }
        if i == position {
            guard position - lineStart <= 24 else { return false }
            let prefix = s.substring(with: NSRange(location:lineStart, length:position-lineStart))
                .trimmingCharacters(in:.whitespaces)
            return !prefix.isEmpty && prefix.allSatisfy(\.isNumber)
        }
        let word = s.substring(with: NSRange(location:i, length:position-i))
        if word.lowercased() == "al" {
            let prior = s.substring(with:NSRange(location:max(lineStart,i-3),length:min(3,i-lineStart)))
            return prior.lowercased() == "et " || prior.lowercased() == "et~"
        }
        if abbreviations.contains(word.lowercased()) { return true }
        if word.count == 1 && word.first?.isUppercase == true { return true }
        return word.contains(".") && word.split(separator:".").allSatisfy { $0.count == 1 && $0.first?.isUppercase == true }
    }

    public static func edits(in text: String, selection: NSRange) -> [(NSRange, String)] {
        let s = text as NSString
        guard selection.location >= 0, selection.location <= s.length, selection.length >= 0,
              selection.length <= s.length - selection.location else { return [] }
        let all = NSRange(location:0,length:s.length)
        let scope = selection.length == 0 ? all : selection
        let end = NSMaxRange(scope)
        let newline = text.contains("\r\n") ? "\r\n" : (text.contains("\n") ? "\n" : (text.contains("\r") ? "\r" : "\n"))
        var output = [(NSRange,String)]()
        var group = 0, lineStart = 0, preamble = false
        var math: String?, environment: String?
        tokens.enumerateMatches(in:text,range:all) { match, _, stop in
            guard let m = match else { return }
            let pos = m.range.location, next = NSMaxRange(m.range)
            if pos >= end { stop.pointee = true; return }
            let token = s.substring(with:m.range)
            if token == "\n" || token == "\r" || token == "\r\n" { lineStart = next; return }
            if let current = environment {
                if token.hasPrefix("\\end"), m.range(at:2).location != NSNotFound,
                   s.substring(with:m.range(at:2)) == current { environment = nil }
                return
            }
            if let close = math { if token == close { math = nil }; return }
            if token == "$" || token == "$$" { math = token; return }
            if token == "\\(" { math = "\\)"; return }
            if token == "\\[" { math = "\\]"; return }
            if token == "{" { group += 1; return }
            if token == "}" { group = max(0,group-1); return }
            guard group == 0 else { return }
            if token == "\\documentclass" { preamble = true; return }
            if m.range(at:2).location != NSNotFound {
                let name = s.substring(with:m.range(at:2))
                if name == "document" { preamble = token.hasPrefix("\\end") }
                else if token.hasPrefix("\\begin") && protected.contains(String(name.prefix(while: { $0 != "*" }))) {
                    environment = name
                }
                return
            }
            guard !preamble, pos >= scope.location, next < end, let mark = token.first,
                  mark == "." || mark == "。" || mark == "．" else { return }
            if token.dropFirst().first.map({ ".。．".contains($0) }) == true { return }
            let following = s.character(at:next)
            guard ![10,13,37,125,93,126,0x2028,0x2029].contains(following) else { return }
            var split = next
            while split > pos && [32,9].contains(s.character(at:split-1)) { split -= 1 }
            if mark == "．", pos > 0, next == pos + 1 {
                let before = s.character(at:pos-1)
                if (48...57).contains(before) && (48...57).contains(following) ||
                    (0xff10...0xff19).contains(before) && (0xff10...0xff19).contains(following) { return }
            }
            if mark == "." {
                guard split < next, pos > lineStart else { return }
                if abbreviation(s,pos,lineStart) { return }
            }
            var indentEnd = lineStart
            while indentEnd < pos && [32,9].contains(s.character(at:indentEnd)) { indentEnd += 1 }
            let indent = s.substring(with:NSRange(location:lineStart,length:indentEnd-lineStart))
            output.append((NSRange(location:split,length:next-split), newline + indent))
        }
        return output
    }
}
