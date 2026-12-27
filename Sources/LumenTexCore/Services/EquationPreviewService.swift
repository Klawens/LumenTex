import Foundation
import AppKit
import PDFKit
import CryptoKit

public final class EquationPreviewService {
    public static let shared = EquationPreviewService()

    private let imageCache = NSCache<NSString, NSImage>()
    private let renderQueue = DispatchQueue(label: "com.lumentex.mathpreview", qos: .userInitiated)
    private let workRoot = FileManager.default.temporaryDirectory

    private init() {
        imageCache.countLimit = 120
        imageCache.totalCostLimit = 32 * 1024 * 1024
    }

    /// Renders a LaTeX math span into a crisp Retina `NSImage` asynchronously (with in-memory caching).
    public func renderPreview(
        for span: MathSpan,
        customMacros: String,
        isDarkTheme: Bool,
        customTeXBinPath: String? = nil,
        isTable: Bool = false,
        completion: @escaping (Result<NSImage, Error>) -> Void
    ) {
        let selectedMacros = MathPreviewMacros.select(from: customMacros, for: span.latexBody)
        let keySource = "\(isTable)|\(span.isDisplay)|\(isDarkTheme)|\(selectedMacros)|\(span.latexBody)"
        let digest = SHA256.hash(data: Data(keySource.utf8))
        let hash = digest.prefix(12).map { String(format: "%02x", $0) }.joined()

        if let cached = imageCache.object(forKey:hash as NSString) {
            DispatchQueue.main.async { completion(.success(cached)) }
            return
        }

        renderQueue.async { [weak self] in
            guard let self = self else { return }
            if let cached = self.imageCache.object(forKey:hash as NSString) {
                DispatchQueue.main.async { completion(.success(cached)) }
                return
            }
            do {
                let image = try self.renderSynchronously(
                    span: span,
                    customMacros: selectedMacros,
                    isDarkTheme: isDarkTheme,
                    isTable: isTable,
                    customTeXBinPath: customTeXBinPath
                )
                let cost = image.representations.reduce(0) { $0 + $1.pixelsWide * $1.pixelsHigh * 4 }
                self.imageCache.setObject(image,forKey:hash as NSString,cost:cost)
                DispatchQueue.main.async { completion(.success(image)) }
            } catch {
                DispatchQueue.main.async { completion(.failure(error)) }
            }
        }
    }

    static func previewError(in log: String) -> String {
        // Report the first compiler error only. Never put the source line or full log in a popover.
        let lines = log.components(separatedBy: .newlines)
        guard let i = lines.firstIndex(where: { $0.hasPrefix("! ") }) else {
            return L("Equation preview unavailable. Check the build log.")
        }
        let line = lines[i]
        if let file = line.range(of: #"[A-Za-z0-9_.-]+\.(?:sty|cls)\b"#, options: .regularExpression),
           line.contains("not found") {
            return L("Missing preview dependency: %@", String(line[file]))
        }
        if line.contains("Undefined control sequence") {
            for context in lines.dropFirst(i + 1).prefix(3) {
                if let name = context.range(of: #"\\[A-Za-z@]+[ \t]*$"#, options: .regularExpression) {
                    return L("Unknown command in preview: %@", String(context[name]).trimmingCharacters(in: .whitespaces))
                }
            }
            return L("Unknown command in equation preview.")
        }
        return String(line.dropFirst(2).prefix(120))
    }

    private func renderSynchronously(
        span: MathSpan,
        customMacros: String,
        isDarkTheme: Bool,
        isTable: Bool,
        customTeXBinPath: String?
    ) throws -> NSImage {
        let env = TeXEnvironment.shared
        guard let pdflatex = env.findExecutable("pdflatex", customPath: customTeXBinPath)
            ?? env.findExecutable("xelatex", customPath: customTeXBinPath)
            ?? env.findExecutable("lualatex", customPath: customTeXBinPath) else {
            throw NSError(domain: "LumenTex.MathPreview", code: 1, userInfo: [
                NSLocalizedDescriptionKey: L("No TeX compiler found for equation preview.")
            ])
        }

        let dir = workRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer { try? FileManager.default.removeItem(at: dir) }

        let body: String
        let trimmed = span.latexBody.trimmingCharacters(in: .whitespacesAndNewlines)
        let environment = span.isDisplay && trimmed.range(
            of: #"^\\begin\{(?:equation|align|gather|multline)\*?\}"#, options: .regularExpression
        ) != nil
        if isTable {
            body = trimmed
        } else if environment {
            // Replace numbered environments with starred versions inside standalone preview to avoid awkward "(1)"
            let unnumbered = trimmed
                .replacingOccurrences(of: "\\begin{equation}", with: "\\begin{equation*}")
                .replacingOccurrences(of: "\\end{equation}", with: "\\end{equation*}")
                .replacingOccurrences(of: "\\begin{align}", with: "\\begin{align*}")
                .replacingOccurrences(of: "\\end{align}", with: "\\end{align*}")
                .replacingOccurrences(of: "\\begin{gather}", with: "\\begin{gather*}")
                .replacingOccurrences(of: "\\end{gather}", with: "\\end{gather*}")
                .replacingOccurrences(of: "\\begin{multline}", with: "\\begin{multline*}")
                .replacingOccurrences(of: "\\end{multline}", with: "\\end{multline*}")
            body = unnumbered
        } else if span.isDisplay {
            body = "\\[\n\(trimmed)\n\\]"
        } else {
            body = "$\\displaystyle \(trimmed)$"
        }

        let textColorCmd = isDarkTheme ? "\\definecolor{fg}{HTML}{ECEFF4}\\color{fg}" : "\\definecolor{fg}{HTML}{1F2328}\\color{fg}"
        // varwidth forces even a single inline glyph into a page-width box.
        let options = span.isDisplay ? "preview,border=6pt,varwidth=540pt" : "border=4pt"
        let tablePackages = isTable ? #"\usepackage{array,booktabs,tabularx,graphicx}\IfFileExists{multirow.sty}{\usepackage{multirow}}{}"# : ""
        let texSource = """
        \\documentclass[\(options)]{standalone}
        \\usepackage{amsmath,amssymb,amsfonts,mathtools,bm,xcolor}
        \(tablePackages)
        \(customMacros)
        \\begin{document}
        \(textColorCmd)
        \(body)
        \\end{document}
        """

        let texFile = dir.appendingPathComponent("eq.tex")
        try texSource.write(to: texFile, atomically: true, encoding: .utf8)

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: pdflatex)
        proc.arguments = ["-no-shell-escape", "-interaction=nonstopmode", "-halt-on-error", "eq.tex"]
        proc.currentDirectoryURL = dir
        var environmentValues = env.buildEnvironment(customPath: customTeXBinPath)
        environmentValues["openin_any"] = "p"
        environmentValues["openout_any"] = "p"
        proc.environment = environmentValues
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        proc.standardInput = FileHandle.nullDevice
        let finished = DispatchSemaphore(value: 0)
        proc.terminationHandler = { _ in finished.signal() }
        try proc.run()
        if finished.wait(timeout: .now() + 8) == .timedOut {
            if proc.isRunning { proc.terminate() }
            if finished.wait(timeout: .now() + 1) == .timedOut && proc.isRunning {
                kill(proc.processIdentifier, SIGKILL)
            }
            throw ManuscriptError(L("Equation preview unavailable. Check the build log."))
        }

        let pdfURL = dir.appendingPathComponent("eq.pdf")
        guard proc.terminationStatus == 0,
              let pdfDoc = PDFDocument(url: pdfURL),
              let page = pdfDoc.page(at: 0), let pdfPage = page.pageRef else {
            let logURL = dir.appendingPathComponent("eq.log")
            let log = (try? String(contentsOf: logURL, encoding: .utf8)) ?? ""
            throw NSError(domain: "LumenTex.MathPreview", code: 2, userInfo: [
                NSLocalizedDescriptionKey: Self.previewError(in: log)
            ])
        }

        let bounds = page.bounds(for: .cropBox)
        let displayScale: CGFloat = 1.65
        let renderScale: CGFloat = 3.0 // Crisp Retina rendering
        let scale = min(displayScale, 560 / max(1, bounds.width), 260 / max(1, bounds.height))
        let targetPt = NSSize(width: bounds.width * scale, height: bounds.height * scale)
        let pxW = max(1, Int(ceil(targetPt.width * renderScale)))
        let pxH = max(1, Int(ceil(targetPt.height * renderScale)))

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pxW,
            pixelsHigh: pxH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .calibratedRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            throw NSError(domain: "LumenTex.MathPreview", code: 3, userInfo: [
                NSLocalizedDescriptionKey: "Bitmap allocation failed."
            ])
        }
        rep.size = targetPt

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        if let ctx = NSGraphicsContext.current?.cgContext {
            ctx.clear(CGRect(origin: .zero, size: targetPt))
            let sx = targetPt.width / max(bounds.width, 1)
            let sy = targetPt.height / max(bounds.height, 1)
            let s = min(sx, sy)
            ctx.saveGState()
            ctx.scaleBy(x: s, y: s)
            ctx.translateBy(x: -bounds.minX, y: -bounds.minY)
            // Drawing PDFKit's page background would hide pale glyphs on the dark theme.
            ctx.drawPDFPage(pdfPage)
            ctx.restoreGState()
        }
        NSGraphicsContext.restoreGraphicsState()

        let img = NSImage(size: targetPt)
        img.addRepresentation(rep)
        return img
    }
}
