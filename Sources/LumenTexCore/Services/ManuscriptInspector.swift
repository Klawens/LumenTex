import Foundation

public struct SourceLocation: Identifiable, Hashable {
    public var id: String { "\(path):\(offset)" }
    public let path: String
    public let line: Int
    public let context: String
    let offset: Int
    let length: Int
    init(_ path: String, _ ns: NSString, _ range: NSRange, _ starts: [Int]) {
        self.path = path
        var low = 0, high = starts.count
        while low < high {
            let mid = low + (high - low) / 2
            if starts[mid] <= range.location { low = mid + 1 } else { high = mid }
        }
        self.line = low
        self.context = ns.substring(with: ns.lineRange(for: range)).trimmingCharacters(in: .whitespacesAndNewlines)
        self.offset = range.location
        self.length = range.length
    }
}

public struct PaperReference: Identifiable {
    public var id: String { key }
    public let key: String
    public var definitions = [SourceLocation]()
    public var uses = [SourceLocation]()
    public var title = "", author = "", year = "", venue = "", doi = ""
    public var flags = [String]()
}

public struct InspectionItem: Identifiable {
    public let id = UUID()
    public let group: String
    public let title: String
    public let places: [SourceLocation]
}

public struct ManuscriptInspector {
    public private(set) var references = [PaperReference]()
    public private(set) var issues = [InspectionItem]()
    public private(set) var numbers = [InspectionItem]()
    private let files: [String: String]
    private static let bibHeader = try! NSRegularExpression(pattern: #"(?im)^[\t ]*@([a-z]+)\s*[\{\(]\s*([^,\s{}]+)\s*,"#)
    private static let field = try! NSRegularExpression(pattern: #"(?i)\b(title|author|year|date|doi|journal|booktitle|publisher)\s*=\s*(\{(?:[^{}]|\{[^{}]*\})*\}|"(?:\\.|[^"])*"|[\w-]+)"#)
    private static let commands = try! NSRegularExpression(pattern: #"\\([a-zA-Z]*[Cc]ite[a-zA-Z]*|label|[cC]ref|eqref|ref|pageref|autoref|[vV]ref|includegraphics|input|include|bibitem|bibliography|addbibresource)\*?\s*(?:\[[^\]]*\]\s*)*\{([^{}]+)\}"#)
    private static let metrics = try! NSRegularExpression(pattern: #"(?i)\b(PSNR|SSIM|LPIPS|DISTS|mAP(?:50(?::95)?)?|accuracy|F1|recall|precision)\b"#)
    private static let value = try! NSRegularExpression(pattern: #"(?<![\w:])\d+(?:,\d{3})*(?:\.\d+)?(?:\\?%)?"#)
    private static let precedingValue = try! NSRegularExpression(pattern: #"(?i)(\d+(?:\.\d+)?(?:\\?%)?)\s*(?:dB\s*)?$"#)
    private static let placeholders = try! NSRegularExpression(pattern: #"(?i)\\(?:todo|fixme)\b|\b(?:TODO|FIXME|TBD|XXX)\b|\?\?"#)
    private static let datasets = try! NSRegularExpression(pattern: #"(?i)\b(\d+(?:,\d{3})*)\s+(images|samples|bursts|scenes|captures|subjects|instances)\b"#)
    private static let ignores = try! NSRegularExpression(pattern: #"(?s)\\begin\{(verbatim\*?|lstlisting|minted|comment)\}.*?\\end\{\1\}|\\verb\*?([^\sA-Za-z]).*?\2"#)

    static func masked(_ source: String) -> String {
        let s = NSMutableString(string: source)
        func blank(_ r: NSRange) {
            let units = s.substring(with: r).utf16.map { ($0 == 10 || $0 == 13) ? $0 : UInt16(32) }
            s.replaceCharacters(in: r, with: String(decoding: units, as: UTF16.self))
        }
        for m in ignores.matches(in: source, range: NSRange(location: 0, length: s.length)) { blank(m.range) }
        var i = 0, slashes = 0
        while i < s.length {
            let c = s.character(at: i)
            if c == 37 && slashes % 2 == 0 {
                let end = NSMaxRange(s.lineRange(for: NSRange(location: i, length: 0)))
                blank(NSRange(location: i, length: end - i))
                i = end
            } else { i += 1 }
            slashes = c == 92 ? slashes + 1 : 0
        }
        return s as String
    }

    public init(texts: [String: String], paths: Set<String>, main: String? = nil, log: String = "") {
        files = texts
        var refs = [String: PaperReference]()
        var labels = [String: [SourceLocation]](), links = [String: [SourceLocation]]()
        var quantities = [String: [(String,SourceLocation)]]()
        var allCited = false
        func flag(_ group: String, _ message: String, _ places: [SourceLocation]) {
            issues.append(InspectionItem(group: group, title: message, places: places))
        }
        for path in texts.keys.sorted() where path.lowercased().hasSuffix(".bib") {
            let raw = texts[path]!, ns = raw as NSString
            let siteAt = Self.locations(path, ns)
            let entries = Self.bibHeader.matches(in: raw, range: NSRange(location: 0, length: ns.length))
            for (i, m) in entries.enumerated() {
                guard !["comment","preamble","string"].contains(ns.substring(with: m.range(at: 1)).lowercased()) else { continue }
                let key = ns.substring(with: m.range(at: 2))
                let start = NSMaxRange(m.range), end = i + 1 < entries.count ? entries[i+1].range.location : ns.length
                var fields = [String: String]()
                for field in Self.field.matches(in: raw, range: NSRange(location: start, length: end - start)) {
                    let name = ns.substring(with: field.range(at: 1)).lowercased()
                    let literal = ns.substring(with: field.range(at: 2))
                    let wrapped = literal.first == "{" || literal.first == "\""
                    fields[name] = (wrapped ? String(literal.dropFirst().dropLast()) : literal)
                        .replacingOccurrences(of: "\n", with: " ")
                }
                var ref = refs[key] ?? PaperReference(key: key)
                ref.definitions.append(siteAt(m.range(at: 2)))
                ref.author = fields["author"] ?? ""
                ref.title = fields["title"] ?? ""
                ref.year = fields["year"] ?? String((fields["date"] ?? "").prefix(4))
                ref.doi = fields["doi"] ?? ""
                ref.venue = fields["journal"] ?? fields["booktitle"] ?? fields["publisher"] ?? ""
                refs[key] = ref
            }
        }
        let mainDir = ((main ?? "") as NSString).deletingLastPathComponent
        let graphics = main.flatMap { texts[$0] }.map { ProjectMarkers.graphicsPaths(in: Self.masked($0)) } ?? []
        let project = URL(fileURLWithPath: "/project")
        for path in texts.keys.sorted() where ["tex","ltx"].contains((path as NSString).pathExtension.lowercased()) {
            let source = texts[path]!, ns = source as NSString
            let siteAt = Self.locations(path, ns)
            let masked = Self.masked(source), code = masked as NSString
            let full = NSRange(location: 0, length: ns.length)
            for m in Self.commands.matches(in: masked, range: full) {
                let command = code.substring(with: m.range(at: 1)).lowercased()
                let range = m.range(at: 2)
                if ["includegraphics","input","include","addbibresource","bibliography"].contains(command) {
                    let ext = command == "includegraphics" ? ["","pdf","png","jpg","jpeg","eps","svg"] :
                        (command == "bibliography" || command == "addbibresource" ? ["","bib"] : ["","tex"])
                    for part in code.substring(with: range).components(separatedBy: ",") {
                        let key = part.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !key.contains("\\"), !key.isEmpty else { continue }
                        var dirs = [mainDir,(path as NSString).deletingLastPathComponent,""]
                        if command == "includegraphics" {
                            dirs += graphics.map { (mainDir as NSString).appendingPathComponent($0) }
                        }
                        let exists = dirs.contains { dir in
                            let url = project.appendingPathComponent(dir).appendingPathComponent(key).standardizedFileURL
                            guard url.path.hasPrefix("/project/") else { return false }
                            let rel = String(url.path.dropFirst(9))
                            return ext.contains { paths.contains($0.isEmpty ? rel : rel + "." + $0) }
                        }
                        if !exists { flag("Files", "Check path · \(key)", [siteAt(range)]) }
                    }
                    continue
                }
                let keys = code.substring(with: range)
                for keyMatch in Self.keyTokens.matches(in: keys, range: NSRange(location: 0, length: range.length)) {
                    let r = NSRange(location: range.location + keyMatch.range.location, length: keyMatch.range.length)
                    let key = ns.substring(with: r)
                    let site = siteAt(r)
                    if command == "label" { labels[key,default:[]].append(site) }
                    else if command == "bibitem" { refs[key,default:PaperReference(key: key)].definitions.append(site) }
                    else if command.contains("cite") {
                        if key == "*" { allCited = true }
                        else { refs[key,default:PaperReference(key: key)].uses.append(site) }
                    } else { links[key,default:[]].append(site) }
                }
            }
            for m in Self.placeholders.matches(in: masked, range: full) {
                flag("Text", "Placeholder · " + ns.substring(with: m.range), [siteAt(m.range)])
            }
            for m in Self.datasets.matches(in: masked, range: full) {
                let unit = code.substring(with: m.range(at: 2)).lowercased()
                quantities[unit,default:[]].append((code.substring(with: m.range(at: 1)), siteAt(m.range)))
            }
            var pos = 0, headers = [Int: String]()
            while pos < code.length {
                let row = code.lineRange(for: NSRange(location: pos, length: 0))
                pos = NSMaxRange(row)
                let line = code.substring(with: row)
                if line.contains("\\end{tabular") || line.contains("\\begin{tabular") { headers.removeAll() }
                let columns = line.components(separatedBy: "&")
                var start = row.location
                for (col, cell) in columns.enumerated() {
                    let span = NSRange(location: start, length: cell.utf16.count)
                    start += span.length + 1
                    let metrics = Self.metrics.matches(in: masked, range: span)
                    if columns.count > 1, let first = metrics.first {
                        headers[col] = code.substring(with: first.range).uppercased()
                    }
                    func record(_ metric: String, _ r: NSRange) {
                        quantities[metric,default:[]].append((code.substring(with:r), siteAt(r)))
                    }
                    if metrics.isEmpty, columns.count > 1, let metric = headers[col],
                       let v = Self.value.firstMatch(in: masked, range: span) { record(metric, v.range) }
                    for (i, m) in metrics.enumerated() {
                        let begin = NSMaxRange(m.range), end = i + 1 < metrics.count ? metrics[i+1].range.location : NSMaxRange(span)
                        let tail = NSRange(location: begin, length: min(48,end - begin))
                        let prefix = NSRange(location: span.location, length: m.range.location - span.location)
                        if let prior = Self.precedingValue.firstMatch(in: masked, range: prefix) {
                            record(code.substring(with: m.range).uppercased(), prior.range(at: 1))
                        } else if let v = Self.value.firstMatch(in: masked, range: tail) {
                            record(code.substring(with: m.range).uppercased(), v.range)
                        }
                    }
                }
            }
        }
        for (key, sites) in labels where sites.count > 1 { flag("Labels", "Duplicate label · " + key, sites) }
        for (key, sites) in links where labels[key] == nil { flag("Labels", "Unresolved reference · " + key, sites) }
        let byDOI = Dictionary(grouping: refs.values.filter { !$0.doi.isEmpty }) {
            $0.doi.lowercased().replacingOccurrences(of: "https://doi.org/", with: "")
        }
        for var ref in refs.values.sorted(by: { $0.key < $1.key }) {
            if ref.definitions.isEmpty { ref.flags.append("Missing") }
            if ref.definitions.count > 1 { ref.flags.append("Duplicate key") }
            if ref.uses.isEmpty && !allCited { ref.flags.append("Unused") }
            if ref.definitions.contains(where: { $0.path.hasSuffix(".bib") }) && (ref.title.isEmpty || ref.author.isEmpty || ref.year.isEmpty) { ref.flags.append("Incomplete") }
            let normalized = ref.doi.lowercased().replacingOccurrences(of: "https://doi.org/", with: "")
            if let twins = byDOI[normalized], twins.count > 1 {
                ref.flags.append("Same DOI as " + twins.map(\.key).filter { $0 != ref.key }.sorted().joined(separator: ", "))
            }
            for problem in ref.flags { flag("Citations", "\(problem) · \(ref.key)", ref.definitions + ref.uses) }
            references.append(ref)
        }
        for (metric, hits) in quantities.sorted(by: { $0.key < $1.key }) {
            let values = Set(hits.map { $0.0.replacingOccurrences(of: ",", with: "") })
            let label = values.count > 1 ? "Compare" : "Values"
            numbers.append(InspectionItem(group: label, title: metric + " · " + values.sorted().joined(separator: ", "), places: hits.map(\.1)))
        }
        for line in log.components(separatedBy: .newlines) where line.hasPrefix("Overfull") || line.hasPrefix("Underfull") {
            flag("Layout", line, [])
        }
        issues.sort { ($0.group, $0.title) < ($1.group, $1.title) }
    }

    private static func locations(_ path: String, _ source: NSString) -> (NSRange) -> SourceLocation {
        var starts = [Int](), pos = 0
        while pos < source.length {
            starts.append(pos)
            pos = NSMaxRange(source.lineRange(for: NSRange(location: pos, length: 0)))
        }
        return { SourceLocation(path, source, $0, starts) }
    }

    private static let keyTokens = try! NSRegularExpression(pattern: #"[^,\s]+"#)
    public func renamed(_ key: String, to new: String) throws -> [String: Data] {
        guard let ref = references.first(where: { $0.key == key }), ref.definitions.count == 1,
              new.range(of: #"^[A-Za-z0-9][A-Za-z0-9:._+-]*$"#, options: .regularExpression) != nil,
              !references.contains(where: { $0.key == new }) else {
            throw ManuscriptError("Choose a unique, valid citation key with one definition.")
        }
        var edits = [String: Data]()
        for (path, sites) in Dictionary(grouping: ref.definitions + ref.uses, by: \.path) {
            guard let file = files[path] else { throw ManuscriptError("Source unavailable.") }
            let result = NSMutableString(string: file)
            for site in sites.sorted(by: { $0.offset > $1.offset }) {
                let range = NSRange(location: site.offset, length: site.length)
                guard result.substring(with: range) == key else { throw ManuscriptError("Citation changed.") }
                result.replaceCharacters(in: range, with: new)
            }
            edits[path] = Data((result as String).utf8)
        }
        return edits
    }
}
