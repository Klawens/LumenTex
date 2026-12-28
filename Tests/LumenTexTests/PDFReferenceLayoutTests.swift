import Foundation
import Testing
@testable import LumenTexCore

@Suite struct PDFReferenceLayoutTests {
    private func line(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ text: String) -> PDFReferenceLayout.Line {
        .init(CGRect(x: x, y: y, width: width, height: 9), text)
    }

    @Test func anchorsBetweenRowsAndSplitNumbers() {
        let lines = [line(72, 610, 206, "previous entry."), line(72, 590, 12, "[2]"),
                     line(88, 590, 210, "Title"), line(88, 578, 200, "journal"),
                     line(88, 566, 80, "2026."), line(72, 554, 200, "[3] Next")]
        let result = PDFReferenceLayout.entry(at: CGPoint(x: 72, y: 607), in: lines)
        #expect(result == [lines[1].rect.union(lines[2].rect), lines[3].rect, lines[4].rect])
    }

    @Test func adjacentColumnsAndHangingIndent() {
        let lines = [line(72, 655, 227, "1. Left"), line(88, 643, 210, "Left"),
                     line(310, 655, 226, "Author, 2026"), line(325, 643, 206, "Title"),
                     line(310, 631, 200, "Other author")]
        #expect(PDFReferenceLayout.entry(at: CGPoint(x: 310, y: 667), in: lines) == [lines[2].rect, lines[3].rect])
        #expect(PDFReferenceLayout.entry(at: CGPoint(x: 72, y: 667), in: lines) == [lines[0].rect, lines[1].rect])
        #expect(PDFReferenceLayout.entry(at: CGPoint(x: 72, y: 760), in: lines).isEmpty)
    }
}
