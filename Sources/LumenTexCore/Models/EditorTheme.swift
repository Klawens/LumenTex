import AppKit

public enum EditorThemeID: String, CaseIterable, Codable {
    case autoSystem = "auto"
    // Light themes
    case paperLight = "paper_light"
    case githubLight = "github_light"
    case solarizedLight = "solarized_light"
    case catppuccinLatte = "catppuccin_latte"
    // Dark themes
    case oneDarkPro = "one_dark_pro"
    case tokyoNight = "tokyo_night"
    case catppuccinMocha = "catppuccin_mocha"
    case nordDark = "nord_dark"

    public var displayName: String {
        switch self {
        case .autoSystem: return "Auto (Follow macOS)"
        case .paperLight: return "Nature Editorial (Light)"
        case .githubLight: return "Apple Crisp White"
        case .solarizedLight: return "Solarized Ivory"
        case .catppuccinLatte: return "Catppuccin Latte"
        case .oneDarkPro: return "Nature Observatory (Dark)"
        case .tokyoNight: return "Tokyo Night"
        case .catppuccinMocha: return "Catppuccin Mocha"
        case .nordDark: return "Nord Polar"
        }
    }

    public var categoryLabel: String {
        switch self {
        case .autoSystem: return "System"
        case .paperLight, .githubLight, .solarizedLight, .catppuccinLatte: return "Light"
        case .oneDarkPro, .tokyoNight, .catppuccinMocha, .nordDark: return "Dark"
        }
    }

    public static var lightThemes: [EditorThemeID] {
        [.paperLight, .githubLight, .solarizedLight, .catppuccinLatte]
    }

    public static var darkThemes: [EditorThemeID] {
        [.oneDarkPro, .tokyoNight, .catppuccinMocha, .nordDark]
    }
}

public struct EditorTheme {
    public let id: EditorThemeID
    public let isDark: Bool

    // Editor chrome
    public let background: NSColor
    public let text: NSColor
    public let caret: NSColor
    public let selection: NSColor
    public let activeLine: NSColor
    public let gutterBackground: NSColor
    public let gutterBorder: NSColor
    public let gutterText: NSColor
    public let gutterActiveText: NSColor

    // Syntax colors
    public let keyword: NSColor
    public let section: NSColor
    public let environment: NSColor
    public let math: NSColor
    public let string: NSColor
    public let reference: NSColor
    public let comment: NSColor
    public let brace: NSColor
    public let error: NSColor
    public let warning: NSColor

    // Search highlights
    public let findMatch: NSColor
    public let findActiveMatch: NSColor

    public static func resolve(_ id: EditorThemeID, systemIsDark: Bool) -> EditorTheme {
        let effective: EditorThemeID
        if id == .autoSystem {
            effective = systemIsDark ? .oneDarkPro : .paperLight
        } else {
            effective = id
        }
        return theme(for: effective)
    }

    public static func theme(for id: EditorThemeID) -> EditorTheme {
        switch id {
        case .autoSystem, .paperLight:
            return EditorTheme(
                id: .paperLight,
                isDark: false,
                background: hex(0xFAF8F4),
                text: hex(0x1E2126),
                caret: hex(0xB81D24),
                selection: hex(0xD8E6F8),
                activeLine: hex(0xF2EFE8),
                gutterBackground: hex(0xF4F1EA),
                gutterBorder: hex(0xE4DFD5),
                gutterText: hex(0x9E988D),
                gutterActiveText: hex(0x2D3036),
                keyword: hex(0x1C4E80),
                section: hex(0xB81D24),
                environment: hex(0x68369A),
                math: hex(0x0E6B56),
                string: hex(0xA84A10),
                reference: hex(0x8C5808),
                comment: hex(0x808780),
                brace: hex(0x636A75),
                error: hex(0xC62828),
                warning: hex(0xB06800),
                findMatch: hex(0xFBE18D, alpha: 0.72),
                findActiveMatch: hex(0xF59E42, alpha: 0.78)
            )

        case .githubLight:
            return EditorTheme(
                id: .githubLight,
                isDark: false,
                background: hex(0xFFFFFF),
                text: hex(0x24292F),
                caret: hex(0x0969DA),
                selection: hex(0xB6E3FF),
                activeLine: hex(0xF6F8FA),
                gutterBackground: hex(0xF6F8FA),
                gutterBorder: hex(0xD8DEE4),
                gutterText: hex(0x8C959F),
                gutterActiveText: hex(0x24292F),
                keyword: hex(0x0550AE),
                section: hex(0xCF222E),
                environment: hex(0x8250DF),
                math: hex(0x116329),
                string: hex(0x953800),
                reference: hex(0x9A6700),
                comment: hex(0x6E7781),
                brace: hex(0x57606A),
                error: hex(0xCF222E),
                warning: hex(0x9A6700),
                findMatch: hex(0xFFF08A, alpha: 0.8),
                findActiveMatch: hex(0xFF9F43, alpha: 0.8)
            )

        case .solarizedLight:
            return EditorTheme(
                id: .solarizedLight,
                isDark: false,
                background: hex(0xFDF6E3),
                text: hex(0x586E75),
                caret: hex(0x268BD2),
                selection: hex(0xEEE8D5),
                activeLine: hex(0xF5EEDB),
                gutterBackground: hex(0xF5EEDB),
                gutterBorder: hex(0xE6DFCB),
                gutterText: hex(0x93A1A1),
                gutterActiveText: hex(0x586E75),
                keyword: hex(0x268BD2),
                section: hex(0xD33682),
                environment: hex(0x6C71C4),
                math: hex(0x2AA198),
                string: hex(0xCB4B16),
                reference: hex(0xB58900),
                comment: hex(0x93A1A1),
                brace: hex(0x657B83),
                error: hex(0xDC322F),
                warning: hex(0xB58900),
                findMatch: hex(0xF7D97E, alpha: 0.65),
                findActiveMatch: hex(0xCB4B16, alpha: 0.48)
            )

        case .catppuccinLatte:
            return EditorTheme(
                id: .catppuccinLatte,
                isDark: false,
                background: hex(0xEFF1F5),
                text: hex(0x4C4F69),
                caret: hex(0xDC8A78),
                selection: hex(0xCCD0DA),
                activeLine: hex(0xE6E9EF),
                gutterBackground: hex(0xE6E9EF),
                gutterBorder: hex(0xCCD0DA),
                gutterText: hex(0x8C8FA1),
                gutterActiveText: hex(0x4C4F69),
                keyword: hex(0x1E66F5),
                section: hex(0xD20F39),
                environment: hex(0x8839EF),
                math: hex(0x179299),
                string: hex(0xFE640B),
                reference: hex(0xDF8E1D),
                comment: hex(0x8C8FA1),
                brace: hex(0x6C6F85),
                error: hex(0xD20F39),
                warning: hex(0xDF8E1D),
                findMatch: hex(0xDF8E1D, alpha: 0.30),
                findActiveMatch: hex(0xFE640B, alpha: 0.45)
            )

        case .oneDarkPro:
            return EditorTheme(
                id: .oneDarkPro,
                isDark: true,
                background: hex(0x181A1F),
                text: hex(0xE8E5DF),
                caret: hex(0xE85D68),
                selection: hex(0x2E3B52),
                activeLine: hex(0x21242B),
                gutterBackground: hex(0x14161A),
                gutterBorder: hex(0x282C35),
                gutterText: hex(0x626875),
                gutterActiveText: hex(0xC9C6BE),
                keyword: hex(0x72A8F2),
                section: hex(0xEB6471),
                environment: hex(0xC48BF0),
                math: hex(0x56C2B5),
                string: hex(0x98C97F),
                reference: hex(0xE6C078),
                comment: hex(0x777E8C),
                brace: hex(0xA5ABB8),
                error: hex(0xF45B69),
                warning: hex(0xE6C078),
                findMatch: hex(0xE6C078, alpha: 0.30),
                findActiveMatch: hex(0xE8824B, alpha: 0.62)
            )

        case .tokyoNight:
            return EditorTheme(
                id: .tokyoNight,
                isDark: true,
                background: hex(0x1A1B26),
                text: hex(0xC0CAF5),
                caret: hex(0x7AA2F7),
                selection: hex(0x33467C),
                activeLine: hex(0x24283B),
                gutterBackground: hex(0x16161E),
                gutterBorder: hex(0x292E42),
                gutterText: hex(0x565F89),
                gutterActiveText: hex(0xA9B1D6),
                keyword: hex(0x7AA2F7),
                section: hex(0xF7768E),
                environment: hex(0xBB9AF7),
                math: hex(0x7DCFFF),
                string: hex(0x9ECE6A),
                reference: hex(0xE0AF68),
                comment: hex(0x636DA6),
                brace: hex(0x89DDFF),
                error: hex(0xF7768E),
                warning: hex(0xE0AF68),
                findMatch: hex(0xE0AF68, alpha: 0.30),
                findActiveMatch: hex(0xFF9E64, alpha: 0.62)
            )

        case .catppuccinMocha:
            return EditorTheme(
                id: .catppuccinMocha,
                isDark: true,
                background: hex(0x1E1E2E),
                text: hex(0xCDD6F4),
                caret: hex(0xF5E0DC),
                selection: hex(0x45475A),
                activeLine: hex(0x2A2B3C),
                gutterBackground: hex(0x181825),
                gutterBorder: hex(0x313244),
                gutterText: hex(0x6C7086),
                gutterActiveText: hex(0xBAC2DE),
                keyword: hex(0x89B4FA),
                section: hex(0xF38BA8),
                environment: hex(0xCBA6F7),
                math: hex(0x94E2D5),
                string: hex(0xA6E3A1),
                reference: hex(0xF9E2AF),
                comment: hex(0x7F849C),
                brace: hex(0x9399B2),
                error: hex(0xF38BA8),
                warning: hex(0xFAB387),
                findMatch: hex(0xF9E2AF, alpha: 0.30),
                findActiveMatch: hex(0xFAB387, alpha: 0.60)
            )

        case .nordDark:
            return EditorTheme(
                id: .nordDark,
                isDark: true,
                background: hex(0x2E3440),
                text: hex(0xECEFF4),
                caret: hex(0x88C0D0),
                selection: hex(0x434C5E),
                activeLine: hex(0x3B4252),
                gutterBackground: hex(0x272C36),
                gutterBorder: hex(0x3B4252),
                gutterText: hex(0x616E88),
                gutterActiveText: hex(0xD8DEE9),
                keyword: hex(0x81A1C1),
                section: hex(0xBF616A),
                environment: hex(0xB48EAD),
                math: hex(0x88C0D0),
                string: hex(0xA3BE8C),
                reference: hex(0xEBCB8B),
                comment: hex(0x7B88A1),
                brace: hex(0xD8DEE9),
                error: hex(0xBF616A),
                warning: hex(0xEBCB8B),
                findMatch: hex(0xEBCB8B, alpha: 0.32),
                findActiveMatch: hex(0xD08770, alpha: 0.62)
            )
        }
    }

    private static func hex(_ rgb: UInt32, alpha: CGFloat = 1.0) -> NSColor {
        let r = CGFloat((rgb >> 16) & 0xFF) / 255.0
        let g = CGFloat((rgb >> 8) & 0xFF) / 255.0
        let b = CGFloat(rgb & 0xFF) / 255.0
        return NSColor(srgbRed: r, green: g, blue: b, alpha: alpha)
    }
}
