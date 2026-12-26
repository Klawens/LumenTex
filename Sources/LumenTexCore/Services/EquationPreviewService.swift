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
        completion: @escaping (Result<NSImage, Error>) -> Void
    ) {
        let keySource = "\(span.isDisplay)|\(isDarkTheme)|\(customMacros)|\(span.latexBody)"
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
                    customMacros: customMacros,
                    isDarkTheme: isDarkTheme,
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

    private func renderSynchronously(
        span: MathSpan,
        customMacros: String,
        isDarkTheme: Bool,
        customTeXBinPath: String?
    ) throws -> NSImage {
        let env = TeXEnvironment.shared
        guard let pdflatex = env.findExecutable("pdflatex", customPath: customTeXBinPath)
            ?? env.findExecutable("xelatex", customPath: customTeXBinPath)
            ?? env.findExecutable("lualatex", customPath: customTeXBinPath) else {
            throw NSError(domain: "LumenTex.MathPreview", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "No TeX compiler found to render equation preview."
            ])
        }

        let dir = workRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer { try? FileManager.default.removeItem(at: dir) }

        let body: String
        let trimmed = span.latexBody.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("\\begin{") {
            // Replace numbered environments with starred versions inside standalone preview to avoid awkward "(1)"
            let unnumbered = trimmed
                .replacingOccurrences(of: "\\begin{equation}", with: "\\begin{equation*}")
                .replacingOccurrences(of: "\\end{equation}", with: "\\end{equation*}")
                .replacingOccurrences(of: "\\begin{align}", with: "\\begin{align*}")
                .replacingOccurrences(of: "\\end{align}", with: "\\end{align*}")
                .replacingOccurrences(of: "\\begin{gather}", with: "\\begin{gather*}")
                .replacingOccurrences(of: "\\end{gather}", with: "\\end{gather*}")
            body = unnumbered
        } else if span.isDisplay {
            body = "\\[\n\(trimmed)\n\\]"
        } else {
            body = "$\\displaystyle \(trimmed)$"
        }

        let textColorCmd = isDarkTheme ? "\\definecolor{fg}{HTML}{ECEFF4}\\color{fg}" : "\\definecolor{fg}{HTML}{1F2328}\\color{fg}"
        let texSource = """
        \\documentclass[preview,border=6pt,varwidth=540pt]{standalone}
        \\usepackage{amsmath,amssymb,amsfonts,mathtools,bm,xcolor}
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
        proc.environment = env.buildEnvironment(customPath: customTeXBinPath)
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        proc.standardInput = FileHandle.nullDevice
        try proc.run()
        proc.waitUntilExit()

        let pdfURL = dir.appendingPathComponent("eq.pdf")
        guard proc.terminationStatus == 0,
              let pdfDoc = PDFDocument(url: pdfURL),
              let page = pdfDoc.page(at: 0) else {
            throw NSError(domain: "LumenTex.MathPreview", code: 2, userInfo: [
                NSLocalizedDescriptionKey: "Could not render equation (check LaTeX math syntax)."
            ])
        }

        let bounds = page.bounds(for: .cropBox)
        let displayScale: CGFloat = 1.65
        let renderScale: CGFloat = 3.0 // Crisp Retina rendering
        let targetPt = NSSize(
            width: min(max(bounds.width * displayScale, 24), 560),
            height: min(max(bounds.height * displayScale, 20), 260)
        )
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
            page.draw(with: .cropBox, to: ctx)
            ctx.restoreGState()
        }
        NSGraphicsContext.restoreGraphicsState()

        let img = NSImage(size: targetPt)
        img.addRepresentation(rep)
        return img
    }
}
