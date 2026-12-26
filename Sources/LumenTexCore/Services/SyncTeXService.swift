import Foundation
import zlib

public struct SyncTeXSourceLocation: Equatable {
    public let fileURL: URL
    public let line: Int
    public let column: Int

    public init(fileURL: URL, line: Int, column: Int = 0) {
        self.fileURL = fileURL
        self.line = line
        self.column = column
    }
}

public struct SyncTeXPDFLocation: Equatable {
    /// 1-based page number
    public let page: Int
    /// Point in SyncTeX top-left PDF coordinates (72 dpi points)
    public let x: CGFloat
    public let y: CGFloat
    public let width: CGFloat
    public let height: CGFloat

    public init(page: Int, x: CGFloat, y: CGFloat, width: CGFloat = 120, height: CGFloat = 14) {
        self.page = page
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

public final class SyncTeXService {
    public static let shared = SyncTeXService()

    public init() {}

    /// Inverse search: PDF page (1-based) + top-left point (x, y) in PDF points -> real project source file & line.
    public func inverseSearch(
        page: Int,
        xTopLeft: CGFloat,
        yTopLeft: CGFloat,
        stagingPDFURL: URL,
        stagingRoot: URL,
        projectRoot: URL,
        customTeXBinPath: String? = nil
    ) -> SyncTeXSourceLocation? {
        // 1. Try `synctex` CLI if available (highest accuracy)
        if let synctexBin = TeXEnvironment.shared.findExecutable("synctex", customPath: customTeXBinPath) {
            if let cliResult = runSyncTeXEditCLI(
                synctexBin: synctexBin,
                page: page,
                x: xTopLeft,
                y: yTopLeft,
                stagingPDFURL: stagingPDFURL,
                stagingRoot: stagingRoot,
                projectRoot: projectRoot
            ) {
                return cliResult
            }
        }

        // 2. Fallback: native Swift `.synctex.gz` / `.synctex` parser
        guard let synctexURL = findSyncTeXFile(for: stagingPDFURL),
              let data = Self.loadSyncTeXData(at: synctexURL) else {
            return nil
        }
        return Self.parseInverseSearch(
            from: data,
            page: page,
            xTopLeft: xTopLeft,
            yTopLeft: yTopLeft,
            stagingRoot: stagingRoot,
            stagingWorkDir: stagingPDFURL.deletingLastPathComponent(),
            projectRoot: projectRoot
        )
    }

    /// Forward search: real project `.tex` file + 1-based line -> PDF page & top-left box.
    public func forwardSearch(
        realTexURL: URL,
        line: Int,
        column: Int = 1,
        stagingPDFURL: URL,
        stagingRoot: URL,
        projectRoot: URL,
        customTeXBinPath: String? = nil
    ) -> SyncTeXPDFLocation? {
        let stdRoot = projectRoot.standardizedFileURL.path
        let rootPrefix = stdRoot.hasSuffix("/") ? stdRoot : stdRoot + "/"
        let stdReal = realTexURL.standardizedFileURL.path
        guard stdReal.hasPrefix(rootPrefix) else { return nil }
        let relPath = String(stdReal.dropFirst(rootPrefix.count))
        let stagingTexURL = stagingRoot.appendingPathComponent(relPath).standardizedFileURL

        // 1. Try `synctex` CLI if available
        if let synctexBin = TeXEnvironment.shared.findExecutable("synctex", customPath: customTeXBinPath) {
            if let cliResult = runSyncTeXViewCLI(
                synctexBin: synctexBin,
                stagingTexURL: stagingTexURL,
                line: line,
                column: column,
                stagingPDFURL: stagingPDFURL
            ) {
                return cliResult
            }
        }

        // 2. Fallback: native Swift `.synctex.gz` / `.synctex` parser
        guard let synctexURL = findSyncTeXFile(for: stagingPDFURL),
              let data = Self.loadSyncTeXData(at: synctexURL) else {
            return nil
        }
        return Self.parseForwardSearch(
            from: data,
            targetRelativePath: relPath,
            targetStagingPath: stagingTexURL.path,
            line: line,
            stagingRoot: stagingRoot,
            stagingWorkDir: stagingPDFURL.deletingLastPathComponent()
        )
    }

    private func findSyncTeXFile(for stagingPDFURL: URL) -> URL? {
        let base = stagingPDFURL.deletingPathExtension()
        let gz = URL(fileURLWithPath: base.path + ".synctex.gz")
        if FileManager.default.fileExists(atPath: gz.path) { return gz }
        let plain = URL(fileURLWithPath: base.path + ".synctex")
        if FileManager.default.fileExists(atPath: plain.path) { return plain }
        return nil
    }

    // MARK: - CLI Wrappers

    private func runSyncTeXEditCLI(
        synctexBin: String,
        page: Int,
        x: CGFloat,
        y: CGFloat,
        stagingPDFURL: URL,
        stagingRoot: URL,
        projectRoot: URL
    ) -> SyncTeXSourceLocation? {
        let coord = String(format: "%d:%.2f:%.2f:%@", page, Double(x), Double(y), stagingPDFURL.path)
        guard let output = runCLI(synctexBin, args: ["edit", "-o", coord], cwd: stagingPDFURL.deletingLastPathComponent()) else {
            return nil
        }

        var inputPath: String?
        var line: Int?
        var column = 0

        for row in output.components(separatedBy: .newlines) {
            if row.hasPrefix("Input:") {
                inputPath = String(row.dropFirst("Input:".count)).trimmingCharacters(in: .whitespaces)
            } else if row.hasPrefix("Line:") {
                line = Int(String(row.dropFirst("Line:".count)).trimmingCharacters(in: .whitespaces))
            } else if row.hasPrefix("Column:") {
                column = Int(String(row.dropFirst("Column:".count)).trimmingCharacters(in: .whitespaces)) ?? 0
            }
        }

        guard let rawInput = inputPath, let lineNum = line, lineNum > 0 else { return nil }
        let remapped = ShadowBuildEngine.remapStagingPathToReal(
            rawInput,
            stagingRoot: stagingRoot,
            stagingWorkDir: stagingPDFURL.deletingLastPathComponent(),
            projectRoot: projectRoot,
            realWorkDir: projectRoot
        )
        return SyncTeXSourceLocation(fileURL: remapped.url, line: lineNum, column: max(0, column))
    }

    private func runSyncTeXViewCLI(
        synctexBin: String,
        stagingTexURL: URL,
        line: Int,
        column: Int,
        stagingPDFURL: URL
    ) -> SyncTeXPDFLocation? {
        let inputSpec = "\(line):\(max(1, column)):\(stagingTexURL.path)"
        guard let output = runCLI(synctexBin, args: ["view", "-i", inputSpec, "-o", stagingPDFURL.path], cwd: stagingPDFURL.deletingLastPathComponent()) else {
            return nil
        }

        var page: Int?
        var h: Double?
        var v: Double?
        var w: Double = 140
        var height: Double = 14

        for row in output.components(separatedBy: .newlines) {
            if row.hasPrefix("Page:") && page == nil {
                page = Int(String(row.dropFirst("Page:".count)).trimmingCharacters(in: .whitespaces))
            } else if row.hasPrefix("h:") && h == nil {
                h = Double(String(row.dropFirst("h:".count)).trimmingCharacters(in: .whitespaces))
            } else if row.hasPrefix("v:") && v == nil {
                v = Double(String(row.dropFirst("v:".count)).trimmingCharacters(in: .whitespaces))
            } else if row.hasPrefix("W:") {
                w = max(40, Double(String(row.dropFirst("W:".count)).trimmingCharacters(in: .whitespaces)) ?? 140)
            } else if row.hasPrefix("H:") {
                height = max(12, Double(String(row.dropFirst("H:".count)).trimmingCharacters(in: .whitespaces)) ?? 14)
            } else if row.hasPrefix("SyncTeX result end") {
                break
            }
        }

        guard let p = page, let hx = h, let vy = v else { return nil }
        return SyncTeXPDFLocation(page: p, x: CGFloat(hx), y: CGFloat(vy), width: CGFloat(w), height: CGFloat(height))
    }

    private func runCLI(_ executable: String, args: [String], cwd: URL) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = args
        process.currentDirectoryURL = cwd
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }

    // MARK: - Native Pure-Swift SyncTeX (.synctex / .synctex.gz) Parser

    public static func loadSyncTeXData(at url: URL) -> String? {
        if url.pathExtension.lowercased() == "gz" {
            guard let gz = gzopen(url.path, "rb") else { return nil }
            defer { gzclose(gz) }
            var result = Data()
            var buffer = [UInt8](repeating: 0, count: 65536)
            while true {
                let bytesRead = gzread(gz, &buffer, UInt32(buffer.count))
                if bytesRead > 0 {
                    result.append(buffer, count: Int(bytesRead))
                } else {
                    break
                }
            }
            return String(data: result, encoding: .utf8) ?? String(data: result, encoding: .isoLatin1)
        } else {
            return try? String(contentsOf: url, encoding: .utf8)
        }
    }

    private struct SyncRecord {
        let tag: Int
        let line: Int
        let page: Int
        let h: Double
        let v: Double
        let w: Double
        let height: Double
    }

    private static func parseRecords(from text: String) -> (inputs: [Int: String], records: [SyncRecord]) {
        var inputs: [Int: String] = [:]
        var records: [SyncRecord] = []

        var unit: Double = 1.0
        var mag: Double = 1000.0
        var xOffset: Double = 0.0
        var yOffset: Double = 0.0
        var currentPage = 0

        // Standard SyncTeX scale: raw * unit * mag / 1000 / 65536 * (72 / 72.27)
        func scaleFactor() -> Double {
            (unit * mag / 1000.0) / 65536.0 * (72.0 / 72.27)
        }

        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let line = String(rawLine)
            if line.hasPrefix("Input:") {
                let body = line.dropFirst(6)
                if let colon = body.firstIndex(of: ":") {
                    let tagStr = String(body[..<colon])
                    let path = String(body[body.index(after: colon)...])
                    if let tag = Int(tagStr) {
                        inputs[tag] = path
                    }
                }
                continue
            }
            if line.hasPrefix("Magnification:") {
                mag = Double(line.dropFirst(14)) ?? 1000.0
                continue
            }
            if line.hasPrefix("Unit:") {
                unit = Double(line.dropFirst(5)) ?? 1.0
                continue
            }
            if line.hasPrefix("X Offset:") {
                xOffset = Double(line.dropFirst(9)) ?? 0.0
                continue
            }
            if line.hasPrefix("Y Offset:") {
                yOffset = Double(line.dropFirst(9)) ?? 0.0
                continue
            }
            if line.hasPrefix("{") {
                if let p = Int(line.dropFirst()) {
                    currentPage = p
                }
                continue
            }
            if line.hasPrefix("}") {
                continue
            }
            guard currentPage > 0, let first = line.first else { continue }
            // Records with coordinates: h, v, x, k, g, $, (, [
            if first == "h" || first == "x" || first == "k" || first == "g" || first == "(" || first == "[" {
                let body = line.dropFirst()
                let parts = body.split(separator: ":", maxSplits: 2)
                guard parts.count >= 2 else { continue }
                let tagLine = parts[0].split(separator: ",")
                guard tagLine.count >= 2,
                      let tag = Int(tagLine[0]),
                      let srcLine = Int(tagLine[1]) else { continue }
                let hv = parts[1].split(separator: ",")
                guard hv.count >= 2,
                      let rawH = Double(hv[0]),
                      let rawV = Double(hv[1]) else { continue }
                let s = scaleFactor()
                var w = 120.0
                var h = 14.0
                if parts.count == 3 {
                    let whd = parts[2].split(separator: ",")
                    if whd.count >= 2, let rw = Double(whd[0]), let rh = Double(whd[1]) {
                        w = max(20.0, rw * s)
                        h = max(10.0, rh * s)
                    }
                }
                let ptX = (rawH + xOffset) * s
                let ptY = (rawV + yOffset) * s
                records.append(SyncRecord(tag: tag, line: srcLine, page: currentPage, h: ptX, v: ptY, w: w, height: h))
            }
        }
        return (inputs, records)
    }

    public static func parseInverseSearch(
        from text: String,
        page: Int,
        xTopLeft: CGFloat,
        yTopLeft: CGFloat,
        stagingRoot: URL,
        stagingWorkDir: URL,
        projectRoot: URL
    ) -> SyncTeXSourceLocation? {
        let (inputs, records) = parseRecords(from: text)
        let pageRecords = records.filter { $0.page == page }
        guard !pageRecords.isEmpty else { return nil }

        let tx = Double(xTopLeft)
        let ty = Double(yTopLeft)

        var best: SyncRecord?
        var bestDist = Double.greatestFiniteMagnitude
        for rec in pageRecords {
            // Weight vertical distance higher since lines stack vertically
            let dx = rec.h - tx
            let dy = (rec.v - ty) * 3.0
            let d = dx * dx + dy * dy
            if d < bestDist {
                bestDist = d
                best = rec
            }
        }

        guard let winner = best, let rawPath = inputs[winner.tag] else { return nil }
        let remapped = ShadowBuildEngine.remapStagingPathToReal(
            rawPath,
            stagingRoot: stagingRoot,
            stagingWorkDir: stagingWorkDir,
            projectRoot: projectRoot,
            realWorkDir: projectRoot
        )
        return SyncTeXSourceLocation(fileURL: remapped.url, line: max(1, winner.line))
    }

    public static func parseForwardSearch(
        from text: String,
        targetRelativePath: String,
        targetStagingPath: String,
        line: Int,
        stagingRoot: URL,
        stagingWorkDir: URL
    ) -> SyncTeXPDFLocation? {
        let (inputs, records) = parseRecords(from: text)
        let stdRoot = stagingRoot.standardizedFileURL.path
        let rootPrefix = stdRoot.hasSuffix("/") ? stdRoot : stdRoot + "/"

        var matchingTags = Set<Int>()
        for (tag, rawPath) in inputs {
            let normalized: String
            if rawPath.hasPrefix("./") {
                normalized = stagingWorkDir.appendingPathComponent(String(rawPath.dropFirst(2))).standardizedFileURL.path
            } else if rawPath.hasPrefix("/") {
                normalized = URL(fileURLWithPath: rawPath).standardizedFileURL.path
            } else {
                normalized = stagingWorkDir.appendingPathComponent(rawPath).standardizedFileURL.path
            }
            let rel = normalized.hasPrefix(rootPrefix) ? String(normalized.dropFirst(rootPrefix.count)) : rawPath
            if normalized == targetStagingPath || rel == targetRelativePath || (rawPath as NSString).lastPathComponent == (targetRelativePath as NSString).lastPathComponent {
                matchingTags.insert(tag)
            }
        }

        let candidates = records.filter { matchingTags.contains($0.tag) }
        guard !candidates.isEmpty else { return nil }

        let best = candidates.min { abs($0.line - line) < abs($1.line - line) }
        guard let rec = best else { return nil }
        return SyncTeXPDFLocation(
            page: rec.page,
            x: CGFloat(rec.h),
            y: CGFloat(rec.v),
            width: CGFloat(rec.w),
            height: CGFloat(rec.height)
        )
    }
}
