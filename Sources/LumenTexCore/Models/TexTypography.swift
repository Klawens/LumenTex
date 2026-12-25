import AppKit

/// Unified Claude / Nature Editorial + Apple typography helpers.
public enum TexTypography {
    public static func editorFont(family: EditorFontFamily? = nil, size: CGFloat? = nil) -> NSFont {
        let fam = family ?? AppSettings.shared.editorFontFamily
        let sz = size ?? AppSettings.shared.editorFontSize

        switch fam {
        case .charterSerif:
            return NSFont(name: "Charter-Roman", size: sz)
                ?? NSFont(name: "Georgia", size: sz)
                ?? systemSerif(size: sz, weight: .regular)
        case .newYorkSerif:
            return systemSerif(size: sz, weight: .regular)
        case .georgiaSerif:
            return NSFont(name: "Georgia", size: sz) ?? systemSerif(size: sz, weight: .regular)
        case .sfMono:
            return NSFont.monospacedSystemFont(ofSize: sz, weight: .regular)
        case .menlo:
            return NSFont(name: "Menlo-Regular", size: sz) ?? NSFont.monospacedSystemFont(ofSize: sz, weight: .regular)
        case .ptMono:
            return NSFont(name: "PTMono-Regular", size: sz) ?? NSFont.monospacedSystemFont(ofSize: sz, weight: .regular)
        }
    }

    public static func uiFont(sizeDelta: CGFloat = 0, weight: NSFont.Weight = .regular) -> NSFont {
        let base = AppSettings.shared.uiFontSize + sizeDelta
        let sz = max(9.5, base)
        switch AppSettings.shared.uiFontStyle {
        case .claudeEditorial:
            return systemSerif(size: sz, weight: weight)
        case .appleClean:
            return NSFont.systemFont(ofSize: sz, weight: weight)
        }
    }

    /// Always-editorial serif for Nature-style mastheads & section headings.
    public static func editorialHeading(sizeDelta: CGFloat = 1.5, weight: NSFont.Weight = .semibold) -> NSFont {
        let sz = max(11, AppSettings.shared.uiFontSize + sizeDelta)
        return systemSerif(size: sz, weight: weight)
    }

    public static func uiMono(sizeDelta: CGFloat = -1.0, weight: NSFont.Weight = .regular) -> NSFont {
        let sz = max(9.5, AppSettings.shared.uiFontSize + sizeDelta)
        return NSFont.monospacedDigitSystemFont(ofSize: sz, weight: weight)
    }

    public static func systemSerif(size: CGFloat, weight: NSFont.Weight) -> NSFont {
        let sys = NSFont.systemFont(ofSize: size, weight: weight)
        if let desc = sys.fontDescriptor.withDesign(.serif),
           let serif = NSFont(descriptor: desc, size: size) {
            return serif
        }
        return NSFont(name: weight == .semibold || weight == .bold ? "Charter-Bold" : "Charter-Roman", size: size) ?? sys
    }
}
