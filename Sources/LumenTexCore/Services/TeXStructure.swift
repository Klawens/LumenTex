import Foundation

/// A single command scan for both navigation and folding.
public struct TeXStructure {
    public private(set) var outline: [OutlineItem] = []
    public private(set) var folds: [FoldRegion] = []

    private static let commands = try! NSRegularExpression(pattern:
        #"\\(begin|end|part|chapter|section|subsection|subsubsection|paragraph)\*?[ \t]*(?:\[[^\]\r\n]*\][ \t]*)?\{"#)
    private static let levels = ["part","chapter","section","subsection","subsubsection","paragraph"]
    static let literal = Set(["comment","verbatim","verbatim*","lstlisting","minted"])

    static func escaped(_ s: NSString, at position: Int) -> Bool {
        var i = position
        while i > 0 && s.character(at: i-1) == 92 { i -= 1 }
        return (position - i) % 2 == 1
    }

    static func commented(_ s: NSString, at position: Int, start: Int) -> Bool {
        var cursor = start
        while cursor < position {
            let percent = s.range(of:"%", options:.literal, range:NSRange(location:cursor,length:position-cursor)).location
            if percent == NSNotFound { return false }
            if !escaped(s,at:percent) { return true }
            cursor = percent+1
        }
        return false
    }

    public init(_ text: String, includeFolds: Bool = true) {
        let source = text as NSString
        let lines = SourceLineIndex(text)
        let all = NSRange(location:0,length:source.length)
        var environments = [(String,Int)](), sections = [(String,Int,Int)]()
        var used = Set<Int>()
        var literalName: String?
        var last = lines.starts.count - 1
        var skipUntil = 0
        func contentEnd(_ row: Int) -> Int {
            let r = lines.range(row:row)!
            var end = NSMaxRange(r)
            while end > r.location && (CharacterSet.newlines as NSCharacterSet).characterIsMember(source.character(at:end-1)) { end -= 1 }
            return end
        }
        func addFold(_ start: Int, _ end: Int, _ label: String) {
            guard end > start, used.insert(start).inserted else { return }
            let from = contentEnd(start), to = contentEnd(end)
            guard to > from else { return }
            folds.append(FoldRegion(startLine:start+1,endLine:end+1,
                hiddenCharRange:NSRange(location:from,length:to-from),label:label))
        }
        func finishSections(level: Int, before end: Int) {
            while let header = sections.last, header.2 >= level {
                sections.removeLast()
                var row = end - 1
                while row > header.1, let r = lines.range(row:row),
                      source.substring(with:r).trimmingCharacters(in:.whitespacesAndNewlines).isEmpty { row -= 1 }
                addFold(header.1,row,header.0)
            }
        }
        for match in Self.commands.matches(in:text,range:all) {
            let pos = match.range.location
            guard pos >= skipUntil, !Self.escaped(source,at:pos) else { continue }
            let row = lines.row(at:pos)
            guard !Self.commented(source,at:pos,start:lines.starts[row]) else { continue }
            let command = source.substring(with:match.range(at:1))
            let from = NSMaxRange(match.range)
            var depth = 1, i = from
            let limit = min(source.length, from + 8192)
            while i < limit {
                let char = source.character(at:i)
                if char == 37 && !Self.escaped(source,at:i) { break }
                if char == 123 && !Self.escaped(source,at:i) { depth += 1 }
                if char == 125 && !Self.escaped(source,at:i) {
                    depth -= 1
                    if depth == 0 { break }
                }
                i += 1
            }
            guard depth == 0, i > from else { continue }
            let name = source.substring(with:NSRange(location:from,length:i-from))
                .trimmingCharacters(in:.whitespacesAndNewlines)
            if let literalName, command != "end" || name != literalName { continue }
            skipUntil = i+1
            if command == "begin" {
                if Self.literal.contains(name) { literalName = name }
                if includeFolds { environments.append((name,row)) }
            } else if command == "end" {
                literalName = nil
                if name == "document" { last = row - 1; break }
                if includeFolds, let idx = environments.lastIndex(where:{ $0.0 == name }) {
                    let open = environments.remove(at:idx)
                    addFold(open.1,row,name)
                }
            } else if let level = Self.levels.firstIndex(of:command) {
                outline.append(OutlineItem(title:name,level:max(0,level-1),lineNumber:row+1,command:command))
                if includeFolds && command != "paragraph" {
                    finishSections(level:level,before:row)
                    sections.append((name,row,level))
                }
            }
        }
        finishSections(level:0,before:last+1)
        folds.sort { $0.startLine < $1.startLine }
    }
}
