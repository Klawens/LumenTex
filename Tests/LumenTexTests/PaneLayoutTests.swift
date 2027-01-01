import Testing
@testable import LumenTexCore

@Test func paneLayoutCycles() {
    for start in [PaneLayout.sourceLeft, .previewLeft, .sourceTop, .previewTop] {
        let swapped = start.next(sideBySide: start.sideBySide)
        #expect(swapped.previewFirst != start.previewFirst)
        #expect(swapped.next(sideBySide: start.sideBySide) == start)
        let rotated = start.next(sideBySide: !start.sideBySide)
        #expect(!rotated.previewFirst)
        #expect(rotated.sideBySide != start.sideBySide)
    }
}
