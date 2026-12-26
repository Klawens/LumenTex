import Foundation
import Testing
@testable import LumenTexCore

struct SidebarLayoutTests {
    @Test func appearanceDefaultAndExplicitOverrides() throws {
        let suite = "LumenTexTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        #expect(settings.editorThemeID == .oneDarkPro)
        #expect(EditorTheme.resolve(settings.editorThemeID, systemIsDark: false).isDark)
        for id in [EditorThemeID.paperLight, .autoSystem, .nordDark] {
            settings.editorThemeID = id
            #expect(AppSettings(defaults: defaults).editorThemeID == id)
        }
    }

    @Test func adaptToContentAndWindow() {
        for preferFiles in [false,true] {
            func layout(_ width: CGFloat, _ height: CGFloat, files: Int = 6, row: CGFloat = 30) -> SidebarLayout {
                SidebarLayout(width: width, height: height, files: files, headings: 5, rowHeight: row, preferFiles: preferFiles)
            }
            for small in [layout(115,800), layout(240,510), layout(240,800,files:24), layout(240,720,row:37)] {
                #expect(small.filesVisible == preferFiles)
                #expect(small.outlineVisible != preferFiles)
            }
            let large = layout(240,800)
            #expect(large.filesVisible && large.outlineVisible)
            #expect(large.splitHeight >= 6*31 + 12)
            #expect(layout(240,1400,files:24).outlineVisible)
            #expect(layout(240,1400,files:24).filesVisible)
        }
    }
}
