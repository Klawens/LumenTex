import Testing
import Foundation
@testable import LumenTexCore

@Suite struct DistributionTests {
    @Test func languages() {
        #expect(InterfaceLanguage.catalog.count > 300)
        for row in InterfaceLanguage.catalog.values {
            #expect(row.count == 5)
            #expect(!row.contains(""))
            for language in InterfaceLanguage.allCases {
                #expect(language.text(row[0]) == row[InterfaceLanguage.allCases.firstIndex(of: language)!])
            }
        }
        #expect(InterfaceLanguage.ja.text("Save") == "保存")
        #expect(InterfaceLanguage.ko.text("Save") == "저장")
        #expect(InterfaceLanguage.de.text("Save") == "Sichern")
    }

    @Test func releases() throws {
        let data = Data("fixture".utf8)
        let url = "https://github.com/Klawens/LumenTex/releases/download/v2.10.0/LumenTex-2.10.0-macOS-arm64.zip"
        func release(_ path: String, _ preview: Bool = false) -> Data {
            Data("""
            {"tag_name":"v2.10.0","prerelease":\(preview),"draft":false,"assets":[{"name":"LumenTex-2.10.0-macOS-arm64.zip","browser_download_url":"\(path)","size":7,"digest":"sha256:\(Distribution.hash(data))"}]}
            """.utf8)
        }
        #expect(Distribution.interval == 3600)
        #expect(try Distribution.check(release(url), current:"2.10.0") == nil)
        #expect(try Distribution.check(release(url), current:"3.0.0") == nil)
        #expect(try Distribution.check(release(url,true), current:"2.9.9") == nil)
        #expect(try Distribution.check(release("https://invalid.example"), current:"2.3.0")?.download == nil)
        let item = try #require(try Distribution.check(release(url), current:"2.9.9"))
        #expect(item.download?.absoluteString == url)
        #expect(item.verify(data))
        #expect(!item.verify(Data("changed".utf8)))
        #expect(Distribution.components("2.3.0-beta") == nil)
    }

    @Test func counts() throws {
        let valid = Data(#"{"total":3,"versions":{"2.3.0":2,"2.4.1":1}}"#.utf8)
        #expect(try OnlineCounts.parse(valid).total == 3)
        for invalid in [#"{"total":1,"versions":{}}"#, #"{"total":1,"versions":{"foo":1}}"#] {
            #expect(throws: Error.self) { try OnlineCounts.parse(Data(invalid.utf8)) }
        }
    }
}
