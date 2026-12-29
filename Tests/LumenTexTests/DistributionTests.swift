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
            [{"tag_name":"v2.10.0","prerelease":\(preview),"draft":false,"assets":[{"name":"LumenTex-2.10.0-macOS-arm64.zip","browser_download_url":"\(path)","size":7,"digest":"sha256:\(Distribution.hash(data))"}]}]
            """.utf8)
        }
        #expect(Distribution.interval == 3600)
        #expect(try Distribution.check(release(url), current:"2.10.0") == nil)
        #expect(try Distribution.check(release(url), current:"3.0.0") == nil)
        #expect(try Distribution.check(release(url,true), current:"2.9.9") == nil)
        #expect(try Distribution.check(release("https://invalid.example"), current:"2.3.0") == nil)
        let item = try #require(try Distribution.check(release(url), current:"2.9.9"))
        #expect(item.download.absoluteString == url)
        #expect(item.releaseNotes.absoluteString == "https://github.com/Klawens/LumenTex/releases/tag/v2.10.0")
        let mac = String(decoding: release(url), as: UTF8.self)
        let win = mac.replacingOccurrences(of: "macOS-arm64", with: "Windows-x64")
                     .replacingOccurrences(of: "2.10.0", with: "3.0.1")
        #expect(try Distribution.check(Data(win.utf8), current: "3.0.0") == nil)
        let combined = Data((win.dropLast() + "," + mac.dropFirst()).utf8)
        #expect(try Distribution.check(combined, current: "2.9.9")?.version == "2.10.0")
        #expect(item.verify(data))
        #expect(!item.verify(Data("changed".utf8)))
        #expect(Distribution.components("2.3.0-beta") == nil)
    }

    // An unbundled Swift test process does not enforce the release app's ATS policy.
    @Test func packagedTrustPolicyIsScopedToPresence() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let build = try String(contentsOf: root.appendingPathComponent("scripts/build_app.sh"), encoding: .utf8)
        let start = try #require(build.range(of: "<?xml version=")?.lowerBound)
        let end = try #require(build.range(of: "</plist>", range: start..<build.endIndex)?.upperBound)
        let data = Data(build[start..<end].utf8)
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        let policy = try #require(plist?["NSAppTransportSecurity"] as? [String: Any])
        #expect(Array(policy.keys) == ["NSExceptionDomains"])
        let domains = try #require(policy["NSExceptionDomains"] as? [String: [String: Bool]])
        #expect(domains == ["hk.wwszxc.tax": ["NSExceptionAllowsInsecureHTTPLoads": true]])
    }

    @Test func retryAndRecovery() {
        var schedule = PresenceSchedule()
        #expect(!schedule.isRetrying)
        let times = (0..<6).map { _ in schedule.nextDelay(success: false) }
        #expect(times == [5,10,20,30,30,30])
        #expect(schedule.isRetrying)
        let recovered = schedule.nextDelay(success: true)
        #expect(recovered == 30)
        #expect(!schedule.isRetrying)
        let nextFailure = schedule.nextDelay(success: false)
        #expect(nextFailure == 5)
    }

    @Test func counts() throws {
        let valid = Data(#"{"total":3,"versions":{"2.3.0":2,"2.4.1":1}}"#.utf8)
        #expect(try OnlineCounts.parse(valid).total == 3)
        let split = Data(#"{"total":3,"versions":{"3.0.1":3},"platforms":{"mac":2,"windows":1,"unknown":0}}"#.utf8)
        #expect(try OnlineCounts.parse(split).platformSummary == "Mac 2 · Windows 1")
        for invalid in [
            #"{"total":1,"versions":{"3.0.1":1},"platforms":{"mac":1,"windows":1}}"#,
            #"{"total":1,"versions":{"3.0.1":1},"platforms":{"mac":2,"windows":-1}}"#,
            #"{"total":1,"versions":{}}"#, #"{"total":1,"versions":{"foo":1}}"#] {
            #expect(throws: Error.self) { try OnlineCounts.parse(Data(invalid.utf8)) }
        }
    }
}
