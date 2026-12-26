import Foundation

public struct TeXToolStatus {
    public let name: String
    public let path: String?
    public var isAvailable: Bool { path != nil }
}

public final class TeXEnvironment {
    public static let shared = TeXEnvironment()

    private let shellPathLock = NSLock()
    private var cachedLoginShellPaths: [String]?

    private init() {}

    /// Reads the user's login shell PATH once so GUI `.app` launches inherit `~/.zshrc` / `~/.zprofile`
    /// additions (such as `~/texlive/2026/bin/universal-darwin` or Homebrew/conda paths).
    private func loginShellPaths() -> [String] {
        shellPathLock.lock()
        if let cached = cachedLoginShellPaths {
            shellPathLock.unlock()
            return cached
        }
        shellPathLock.unlock()

        var discovered: [String] = []
        let shells = ["/bin/zsh", "/bin/bash"]
        for shell in shells {
            guard FileManager.default.isExecutableFile(atPath: shell) else { continue }
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: shell)
            proc.arguments = ["-lc", "printf %s \"$PATH\""]
            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = FileHandle.nullDevice
            proc.standardInput = FileHandle.nullDevice
            do {
                try proc.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                proc.waitUntilExit()
                if proc.terminationStatus == 0 {
                    if let str = String(data: data, encoding: .utf8), !str.isEmpty {
                        discovered.append(contentsOf: str.split(separator: ":").map(String.init))
                        break
                    }
                }
            } catch {
                continue
            }
        }

        shellPathLock.lock()
        cachedLoginShellPaths = discovered
        shellPathLock.unlock()
        return discovered
    }

    /// Scans a TeX Live root (e.g. `~/texlive` or `/usr/local/texlive`) for `<year>/bin/<arch>` directories,
    /// returning newest years first.
    private func scanTeXLiveRoot(_ rootPath: String) -> [String] {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(atPath: rootPath) else { return [] }
        var found: [String] = []
        for year in entries.sorted(by: >) {
            let binDir = "\(rootPath)/\(year)/bin"
            if let archs = try? fm.contentsOfDirectory(atPath: binDir) {
                for arch in archs.sorted() {
                    let candidate = "\(binDir)/\(arch)"
                    var isDir: ObjCBool = false
                    if fm.fileExists(atPath: candidate, isDirectory: &isDir), isDir.boolValue {
                        found.append(candidate)
                    }
                }
            }
        }
        return found
    }

    /// Ordered search paths for TeX binaries on macOS, prioritizing user-configured path,
    /// login shell PATH, TeX Live (both `~/texlive` and `/usr/local/texlive`), MacTeX, TinyTeX, and Homebrew.
    public func searchPaths(customPath: String? = nil) -> [String] {
        var rawPaths: [String] = []

        // 1. Explicit custom TeX bin directory from Settings
        let configured = (customPath ?? AppSettings.shared.customTeXBinPath)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !configured.isEmpty {
            let expanded = (configured as NSString).expandingTildeInPath
            for part in expanded.split(separator: ":").map(String.init) where !part.isEmpty {
                rawPaths.append(part)
            }
        }

        let home = FileManager.default.homeDirectoryForCurrentUser.path

        // 2. User-local & system TeX Live installations (e.g. ~/texlive/2026/bin/universal-darwin)
        rawPaths.append(contentsOf: scanTeXLiveRoot("\(home)/texlive"))
        rawPaths.append(contentsOf: scanTeXLiveRoot("\(home)/Library/texlive"))
        rawPaths.append(contentsOf: scanTeXLiveRoot("/usr/local/texlive"))
        rawPaths.append(contentsOf: scanTeXLiveRoot("/opt/texlive"))

        // 3. Standard macOS TeX distributions
        rawPaths.append(contentsOf: [
            "/Library/TeX/texbin",
            "/usr/texbin",
            "\(home)/Library/TinyTeX/bin/universal-darwin",
            "\(home)/Library/TinyTeX/bin/x86_64-darwin",
            "\(home)/.TinyTeX/bin/universal-darwin",
            "\(home)/bin",
            "\(home)/.local/bin",
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "\(home)/.cargo/bin",
            "/opt/local/bin"
        ])

        // 4. User's login shell PATH (~/.zshrc / ~/.zprofile)
        rawPaths.append(contentsOf: loginShellPaths())

        // 5. Current process PATH & standard system bins
        if let envPath = ProcessInfo.processInfo.environment["PATH"] {
            rawPaths.append(contentsOf: envPath.split(separator: ":").map(String.init))
        }
        rawPaths.append(contentsOf: ["/usr/bin", "/bin", "/usr/sbin", "/sbin"])

        var seen = Set<String>()
        var deduped: [String] = []
        for p in rawPaths {
            let expanded = (p as NSString).expandingTildeInPath
            let clean = (expanded as NSString).standardizingPath
            if !clean.isEmpty && !seen.contains(clean) {
                seen.insert(clean)
                deduped.append(clean)
            }
        }
        return deduped
    }

    public func findExecutable(_ name: String, customPath: String? = nil) -> String? {
        let fm = FileManager.default
        for dir in searchPaths(customPath: customPath) {
            let full = (dir as NSString).appendingPathComponent(name)
            if fm.isExecutableFile(atPath: full) {
                return full
            }
        }
        return nil
    }

    public func buildEnvironment(customPath: String? = nil) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let combined = searchPaths(customPath: customPath).joined(separator: ":")
        env["PATH"] = combined
        // Ensure TeX does not wrap log lines prematurely so log parser gets full file paths & messages
        env["max_print_line"] = "10000"
        env["error_line"] = "254"
        env["half_error_line"] = "238"
        return env
    }

    public func inspectToolchain(customPath: String? = nil) -> [TeXToolStatus] {
        let tools = ["pdflatex", "xelatex", "lualatex", "latexmk", "bibtex", "biber", "synctex", "tectonic"]
        return tools.map { name in
            TeXToolStatus(name: name, path: findExecutable(name, customPath: customPath))
        }
    }

    public func hasAnyTeXEngine(customPath: String? = nil) -> Bool {
        TeXEngine.allCases.contains { findExecutable($0.executableName, customPath: customPath) != nil }
    }
}
