import Foundation

/// Zero-based UTF-16 offsets shared by the text view, diagnostics and ruler.
public struct SourceLineIndex {
    public private(set) var starts: [Int] = [0]
    public private(set) var length = 0

    public init(_ text: String = "") {
        var cr = false
        for unit in text.utf16 {
            length += 1
            switch unit {
            case 10 where cr: starts[starts.count - 1] = length
            case 10, 13, 0x85, 0x2028, 0x2029: starts.append(length)
            default: break
            }
            cr = unit == 13
        }
    }

    public func row(at offset: Int) -> Int {
        var lo = 0, hi = starts.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if starts[mid] <= offset { lo = mid + 1 } else { hi = mid }
        }
        return max(0, lo - 1)
    }

    public func range(row: Int) -> NSRange? {
        guard starts.indices.contains(row) else { return nil }
        let end = row + 1 < starts.count ? starts[row+1] : length
        return NSRange(location: starts[row], length: end - starts[row])
    }

    /// NSTextStorage supplies the post-edit range. Include neighbors to catch CRLF joins/splits.
    public mutating func update(_ text: NSString, edited: NSRange, delta: Int) {
        guard length + delta == text.length, edited.location >= 0, edited.location <= text.length,
              edited.length <= text.length - edited.location, edited.length >= delta else {
            self = Self(text as String)
            return
        }
        let lower = max(0, row(at: edited.location) - 1)
        let upper = row(at: NSMaxRange(edited) - delta) + 2
        let end = upper < starts.count ? starts[upper] + delta : text.length
        let start = starts[lower]
        guard end >= start, end <= text.length else { self = Self(text as String); return }
        let fragment = Self(text.substring(with: NSRange(location: start, length: end - start)))
        if upper < starts.count && fragment.starts.last != end - start {
            self = Self(text as String)
            return
        }
        let tail = min(upper + 1, starts.count)
        if delta != 0 {
            for i in tail..<starts.count { starts[i] += delta }
        }
        starts.replaceSubrange((lower+1)..<tail, with: fragment.starts.dropFirst().map { $0 + start })
        length = text.length
    }
}
