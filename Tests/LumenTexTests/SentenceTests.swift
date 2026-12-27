import Testing
import Foundation
@testable import LumenTexCore

@Suite struct SentenceTests {
    @Test func sentenceCases() throws {
        let url = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/sentences.json")
        let cases = try JSONDecoder().decode([[String]].self, from: Data(contentsOf:url))
        for row in cases {
            let sel = row.count == 4 ? (row[1] as NSString).range(of: row[3]) : NSRange(location:0,length:0)
            let edits = SentenceFormatter.edits(in: row[1], selection: sel)
            let formatted = NSMutableString(string:row[1])
            for (range, replacement) in edits.reversed() {
                formatted.replaceCharacters(in:range,with:replacement)
            }
            #expect((formatted as String).utf8.elementsEqual(row[2].utf8), "\(row[0]): \(formatted)")
            if row.count == 3 {
                #expect(SentenceFormatter.edits(in:formatted as String, selection:sel).isEmpty, "\(row[0])")
            }
        }
    }

    @Test func gutterLogicalRows() {
        let source = "中文🙂\r\n\r\nLast"
        let lines = SourceLineIndex(source)
        #expect(lines.range(row:0) == NSRange(location:0,length:6))
        #expect(lines.range(row:1) == NSRange(location:6,length:2))
        #expect(lines.range(row:2) == NSRange(location:8,length:4))
        #expect(lines.range(row:3) == nil)
        #expect(SourceLineIndex("a\n").range(row:1) == NSRange(location:2,length:0))
    }
}
