import Foundation

/// A standalone preview should not depend on unrelated document commands.
/// Read ordinary math declarations, not an entire package or document preamble.
enum MathPreviewMacros {
    private static let declaration = try! NSRegularExpression(
        pattern: #"(?m)(?:^|(?<=\}))[ \t]*\\(?:newcommand|renewcommand|providecommand|DeclareMathOperator|def)\*?\s*(?:\{\s*(\\[A-Za-z@]+)\s*\}|(\\[A-Za-z@]+))\s*(?:(?:\[[^\]\r\n]*\]\s*){0,2}|(?:#[1-9]\s*)+)\{"#)
    private static let command = try! NSRegularExpression(pattern: #"\\(?:[A-Za-z@]+|.)"#)

    private static func commands(_ text: String) -> [String] {
        let source = text as NSString
        return command.matches(in: text, range: NSRange(location: 0, length: source.length))
            .map { source.substring(with: $0.range) }
    }

    static func select(from source: String, for formula: String? = nil) -> String {
        guard !source.isEmpty else { return "" }
        let ns = source as NSString
        var definitions = [(name: String, source: String)]()
        var seen = Set<String>()
        var end = 0
        for match in declaration.matches(in: source, range: NSRange(location: 0, length: ns.length)) {
            guard match.range.location >= end else { continue }
            let nameRange = match.range(at: 1).location == NSNotFound ? match.range(at: 2) : match.range(at: 1)
            let name = ns.substring(with: nameRange)
            var i = NSMaxRange(match.range)
            var depth = 1
            while i < ns.length && depth > 0 {
                switch ns.character(at: i) {
                case 92: i += 1 // Escaped brace or backslash.
                case 123: depth += 1
                case 125: depth -= 1
                default: break
                }
                i += 1
            }
            guard depth == 0 else { continue }
            end = i
            let definition = ns.substring(with: NSRange(location: match.range.location, length: i - match.range.location))
                .trimmingCharacters(in: .whitespaces)
            if seen.insert(definition).inserted { definitions.append((name, definition)) }
        }
        if let formula {
            let byName = Dictionary(grouping: definitions, by: \.name)
            var pending = commands(formula)
            var used = Set<String>()
            while let name = pending.popLast() {
                guard used.insert(name).inserted, let matches = byName[name] else { continue }
                for definition in matches { pending += commands(definition.source) }
            }
            definitions.removeAll { !used.contains($0.name) }
        }
        return definitions.map(\.source).joined(separator: "\n")
    }
}
