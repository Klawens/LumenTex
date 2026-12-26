import Foundation
import CoreGraphics

public struct SourceChange: Identifiable {
    public let id = UUID()
    public let path: String
    public let oldHash: String?
    public let newHash: String?
    private let oldLines: [String]
    private let newLines: [String]
    private let before: Range<Int>
    private let after: Range<Int>
    public var line: Int { after.lowerBound + 1 }
    public var originalLine: Int { before.lowerBound + 1 }
    public var original: String { oldLines[before].joined() }
    public var edited: String { newLines[after].joined() }
    public var wholeFile: Bool { oldLines.isEmpty && newLines.isEmpty }
    public var category: String {
        if oldHash == nil { return "Added file" }
        if newHash == nil { return "Removed file" }
        if wholeFile { return "Replaced file" }
        let pair = original + edited
        if pair.contains("&") && pair.contains("\\\\") { return "Table" }
        if pair.range(of: #"\\(?:sub)*section\*?\{"#, options: .regularExpression) != nil { return "Section" }
        if path.hasSuffix(".bib") { return "Citation" }
        if pair.contains("cite") {
            func citations(_ s: String) -> [String] {
                Self.citationPattern.matches(in: s, range: NSRange(location: 0, length: s.utf16.count)).map { (s as NSString).substring(with: $0.range) }
            }
            if citations(original) != citations(edited) { return "Citation" }
        }
        if pair.contains("\\includegraphics") { return "Figure" }
        if pair.range(of: #"\$|\\\[|\\\(|\\begin\{(?:equation|align|gather)"#, options: .regularExpression) != nil { return "Equation" }
        return "Text"
    }
    public var numberChange: String? {
        func values(_ s: String) -> [String] {
            let text = s as NSString
            return Self.numbers.matches(in: s, range: NSRange(location: 0, length: text.length)).map { text.substring(with: $0.range) }
        }
        let a = values(original), b = values(edited)
        return a == b ? nil : [a,b].map { $0.isEmpty ? "—" : $0.prefix(20).joined(separator: ", ") }.joined(separator: "  →  ")
    }
    private static let citationPattern = try! NSRegularExpression(pattern: #"\\[a-zA-Z]*cite[a-zA-Z]*\*?(?:\[[^\]]*\])*\{[^{}]*\}"#)
    private static let numbers = try! NSRegularExpression(pattern: #"(?<![\w])[-+]?\d+(?:,\d{3})*(?:\.\d+)?(?:[eE][-+]?\d+)?(?:\\?%)?"#)

    public var cells: [String] {
        guard category == "Table" else { return [] }
        var rows: [String] = []
        for (row, pair) in zip(oldLines[before], newLines[after]).enumerated() {
            let a = pair.0.components(separatedBy: "&"), b = pair.1.components(separatedBy: "&")
            guard a.count == b.count else { continue }
            for col in a.indices where a[col] != b[col] {
                rows.append("Line \(line + row) · Column \(col + 1)    \(a[col].trimmingCharacters(in: .whitespacesAndNewlines)) → \(b[col].trimmingCharacters(in: .whitespacesAndNewlines))")
            }
        }
        return rows
    }

    func applying(toOld: Bool) -> String? {
        guard !wholeFile else { return nil }
        var result = toOld ? oldLines : newLines
        result.replaceSubrange(toOld ? before : after, with: toOld ? newLines[after] : oldLines[before])
        return result.joined()
    }

    private static func lines(_ text: String) -> [String] {
        let ns = text as NSString
        var output = [String](), index = 0
        while index < ns.length {
            let range = ns.lineRange(for: NSRange(location: index, length: 0))
            output.append(ns.substring(with: range))
            index = NSMaxRange(range)
        }
        return output
    }

    public static func compare(_ base: ManuscriptVersion, _ current: ManuscriptVersion, history: ManuscriptHistory, only: String? = nil) throws -> [SourceChange] {
        var changes = [SourceChange]()
        for path in Set(base.files.keys).union(current.files.keys).sorted()
            where (only == nil || only == path) && path != current.output && path != base.output && base.files[path] != current.files[path] {
            let old = base.files[path], new = current.files[path]
            guard ManuscriptHistory.isText(path), let old, let new,
                  let a = String(data: try history.data(old), encoding: .utf8),
                  let b = String(data: try history.data(new), encoding: .utf8) else {
                changes.append(SourceChange(path: path, oldHash: old, newHash: new, oldLines: [], newLines: [], before: 0..<0, after: 0..<0))
                continue
            }
            let left = lines(a), right = lines(b)
            func add(_ first: Range<Int>, _ last: Range<Int>) {
                changes.append(SourceChange(path: path, oldHash: old, newHash: new, oldLines: left, newLines: right, before: first, after: last))
            }
            // Bound worst-case work for wholesale rewrites and large data files.
            guard left.count + right.count <= 30000, a.utf8.count + b.utf8.count < 4_000_000 else {
                add(0..<left.count, 0..<right.count)
                continue
            }
            let difference = right.map { Data($0.utf8) }.difference(from: left.map { Data($0.utf8) })
            var deleted = Set<Int>(), inserted = Set<Int>()
            for op in difference {
                switch op {
                case .remove(let i, _, _): deleted.insert(i)
                case .insert(let i, _, _): inserted.insert(i)
                }
            }
            var i = 0, j = 0
            while i < left.count || j < right.count {
                let start = i, end = j
                while deleted.contains(i) { i += 1 }
                while inserted.contains(j) { j += 1 }
                if i - start == j - end && i - start > 1 {
                    // A revised table or adjacent paragraphs need independent decisions.
                    var row = start
                    for k in start..<i {
                        let trimmed = right[k].trimmingCharacters(in: .whitespacesAndNewlines)
                        if trimmed.hasSuffix("\\par") || trimmed.hasSuffix("\\\\") || k == i - 1 {
                            add(row..<(k+1), (row-start+end)..<(k-start+end+1))
                            row = k + 1
                        }
                    }
                } else if start != i || end != j { add(start..<i, end..<j) }
                i += 1
                j += 1
            }
        }
        return changes
    }
}

public enum PDFComparison {
    public static func changedPages(_ a: Data, _ b: Data) throws -> [Int] {
        guard let lhs = CGDataProvider(data: a as CFData).flatMap({ CGPDFDocument($0) }),
              let rhs = CGDataProvider(data: b as CFData).flatMap({ CGPDFDocument($0) }),
              lhs.numberOfPages > 0, rhs.numberOfPages > 0 else {
            throw ManuscriptError("Both revisions need readable PDFs.")
        }
        if a == b { return [] }
        return try (1...max(lhs.numberOfPages, rhs.numberOfPages)).filter { i in
            guard i <= lhs.numberOfPages, i <= rhs.numberOfPages,
                  let x = lhs.page(at: i), let y = rhs.page(at: i) else { return true }
            if x.getBoxRect(.cropBox) != y.getBoxRect(.cropBox) || x.rotationAngle != y.rotationAngle { return true }
            return try autoreleasepool { try pixels(x) != pixels(y) }
        }
    }

    private static func pixels(_ page: CGPDFPage) throws -> Data {
        let side = 1500
        guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let buffer = ctx.data else { throw ManuscriptError("Could not render a PDF page.") }
        let rect = CGRect(x: 0, y: 0, width: side, height: side)
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(rect)
        ctx.concatenate(page.getDrawingTransform(.cropBox, rect: rect, rotate: 0, preserveAspectRatio: true))
        ctx.drawPDFPage(page)
        return Data(bytes: buffer, count: side * side * 4)
    }
}
