import AppKit
import Testing
@testable import LumenTexCore

@Suite("Equation popovers")
struct EquationPreviewTests {
    private func preview(_ source: String, macros: String, dark: Bool) async throws -> NSImage {
        let index = (source as NSString).range(of: "\\").location
        let span = try #require(LaTeXIntelligence.shared.findMathSpan(in: source, at: index))
        return try await withCheckedThrowingContinuation { result in
            EquationPreviewService.shared.renderPreview(for: span, customMacros: macros, isDarkTheme: dark) {
                result.resume(with: $0)
            }
        }
    }

    @Test func declarationsAndDependencies() {
        let source = #"""
        % \newcommand{\ignored}{1}
        \newcommand{\unit}{1} % a trailing comment
        \newcommand{\pair}[1]{\left\{#1,\unit\right\}}\DeclareMathOperator{\rot}{rot}
        \def\other#1{\unknown{#1}}
        \begin{document}
        \newcommand{\later}{2}
        """#
        let macros = LaTeXIntelligence.shared.extractCustomMathMacros(from: source)
        #expect(!macros.contains("later") && !macros.contains("ignored"))
        #expect(MathPreviewMacros.select(from: macros, for: #"\pm1"#).isEmpty)
        let selected = MathPreviewMacros.select(from: macros, for: #"\rot\pair{x}"#)
        #expect(selected.contains(#"\DeclareMathOperator{\rot}{rot}"#))
        #expect(selected.contains(#"\newcommand{\unit}{1}"#))
        #expect(selected.contains(#"\newcommand{\pair}[1]{\left\{#1,\unit\right\}}"#))
        #expect(!selected.contains("other"))
    }

    @Test func diagnosticMessages() {
        let missing = "! LaTeX Error: File ‘standalone.cls’ not found."
        #expect(EquationPreviewService.previewError(in: missing).contains("standalone.cls"))
        let undefined = "! Undefined control sequence.\nl.8 $\\displaystyle \\notDefined\n  x$"
        #expect(EquationPreviewService.previewError(in: undefined).contains(#"\notDefined"#))
    }

    @Test func realTeXDisplayAndNestedMath() async throws {
        guard TeXEnvironment.shared.findExecutable("pdflatex") != nil else { return }
        for source in [#"\[\frac{1}{2}\]"#, #"\begin{align}x&=1\\y&=2\end{align}"#,
                       #"$\begin{pmatrix}1&2\\3&4\end{pmatrix}$"#] {
            let image = try await preview(source, macros: "", dark: false)
            #expect(image.size.height > 20)
        }
    }

    @Test @MainActor func realTeXInlinePlusMinus() async throws {
        guard TeXEnvironment.shared.findExecutable("pdflatex") != nil else { return }
        let macros = #"\newcommand{\paperVector}[1]{\mathbf{#1}}"#
        for dark in [true, false] {
            let image = try await preview(#"At $\pm1$ digital number (DN)"#,
                                          macros: macros + "\n" + macros, dark: dark)
            #expect(image.size.width < 90)
            let rep = try #require(image.representations.first as? NSBitmapImageRep)
            let pixels = try #require(rep.bitmapData)
            var ink = 0
            var clear = 0
            for y in 0..<rep.pixelsHigh {
                for x in 0..<rep.pixelsWide {
                    let offset = y * rep.bytesPerRow + x * 4
                    if pixels[offset + 3] < 12 { clear += 1 }
                    if pixels[offset + 3] > 220 && (dark ? pixels[offset] > 180 : pixels[offset] < 80) {
                        ink += 1
                    }
                }
            }
            #expect(clear > rep.pixelsHigh * rep.pixelsWide / 2)
            #expect(ink > 30)
        }
    }

    @Test func realTeXMacroDependency() async throws {
        guard TeXEnvironment.shared.findExecutable("pdflatex") != nil else { return }
        let source = #"""
        \newcommand{\normvec}[1]{%
            \left\lVert\paperVector{#1}\right\rVert}
        \newcommand{\paperVector}[1]{\mathbf{#1}}
        \newcommand{\pm}{unrelated conflict}
        \begin{document}
        """#
        let macros = LaTeXIntelligence.shared.extractCustomMathMacros(from: source)
        let image = try await preview(#"$\normvec{x}$"#, macros: macros + "\n" + macros, dark: false)
        #expect(image.size.width < 120)
    }
}
