import Foundation
import Testing
@testable import LumenTexCore

@Suite struct HoverPreviewTests {
    private let viewport = CGRect(x: 32, y: 480, width: 480, height: 420)

    @Test func hoverNearEdgesAndResize() throws {
        for x in [35, 420] {
            for y in [487, 655, 860] {
                let source = CGRect(x:x, y:y, width:75, height:21)
                for size in [CGSize(width:210,height:48), CGSize(width:584,height:298)] {
                    let rect = try #require(HoverPreviewLayout.frame(anchor:source, visible:viewport, preferred:size))
                    #expect(viewport.contains(rect))
                    #expect(!source.intersects(rect))
                    #expect(rect.height > 0 && rect.width > 0)
                }
            }
        }
    }

    @Test func hoverIgnoresScrolledOutAnchor() {
        #expect(HoverPreviewLayout.frame(anchor:CGRect(x:80,y:40,width:100,height:15),
                                         visible:viewport,preferred:CGSize(width:200,height:96)) == nil)
    }
}
