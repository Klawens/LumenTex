import Foundation

// Text fragments in PDF coordinates (origin at bottom left), in reading order.
public enum PDFReferenceLayout {
    public struct Line {
        public let rect: CGRect
        public let text: String
        public init(_ rect: CGRect, _ text: String) {
            self.rect = rect
            self.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    private static func startsEntry(_ text: String) -> Bool {
        text.range(of: #"^(?:\[[^\]]{1,60}\]|\(\d+\)|\d+[.)](?:\s|$))"#, options: .regularExpression) != nil
    }

    public static func entry(at point: CGPoint, in fragments: [Line]) -> [CGRect] {
        // A bibliography number and its first line may be separate selections.
        var lines: [Line] = []
        for part in fragments where !part.rect.isEmpty && !part.text.isEmpty {
            if let last = lines.last, abs(last.rect.midY - part.rect.midY) < last.rect.height * 0.45,
               part.rect.minX >= last.rect.minX, part.rect.minX - last.rect.maxX < 12,
               !startsEntry(part.text) {
                lines[lines.count - 1] = Line(last.rect.union(part.rect), last.text + " " + part.text)
            } else {
                lines.append(part)
            }
        }
        // A hyperref anchor normally sits in the gap just above the entry.
        func score(_ line: Line) -> CGFloat {
            let r = line.rect
            let dy = point.y - r.midY
            guard dy >= -2, dy < max(32, r.height * 3), point.x >= r.minX - 48,
                  point.x <= r.maxX + 3 else { return .infinity }
            return max(0, dy) + abs(r.minX - point.x) * 0.32
        }
        guard let i = lines.indices.min(by: { score(lines[$0]) < score(lines[$1]) }),
              score(lines[i]).isFinite else { return [] }
        let first = lines[i]
        var result = [first.rect]
        let numbered = startsEntry(first.text)
        for next in lines.dropFirst(i + 1) {
            let r = next.rect
            let indent = r.minX - first.rect.minX
            let gap = result.last!.midY - r.midY
            guard gap > 0, gap < max(17, first.rect.height * 1.92),
                  indent >= -2, indent <= 55, numbered || indent > 3,
                  !(startsEntry(next.text) && indent < 4) else { break }
            result.append(r)
        }
        return result
    }
}
