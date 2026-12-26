import Foundation
import CryptoKit

/// Per-main-file signatures are stored outside the mirrored source tree.
struct BibliographyCache {
    let stamp: URL
    let output: URL
    let inputs: Data?

    init(root: URL, work: URL, base: String, tool: String, control: URL) {
        let key = SHA256.hash(data: Data(control.path.utf8)).map { String(format: "%02x", $0) }.joined()
        stamp = root.deletingLastPathComponent().appendingPathComponent(key + ".bibstamp")
        output = work.appendingPathComponent(base + ".bbl")
        inputs = try? Self.signature(root: root, tool: tool, control: control)
    }

    private static func signature(root: URL, tool: String, control: URL) throws -> Data {
        var hash = SHA256()
        hash.update(data: Data(tool.utf8))
        guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else {
            throw CocoaError(.fileReadUnknown)
        }
        let dependencies = files.compactMap { $0 as? URL }.filter {
            ["bib", "bst", "bbx", "cbx", "dbx", "aux"].contains($0.pathExtension.lowercased())
        }.sorted { $0.path < $1.path }
        for file in [control] + dependencies.filter({ $0 != control }) {
            var data = try Data(contentsOf: file)
            if file.pathExtension == "aux" {
                let lines = String(decoding: data, as: UTF8.self).split(separator: "\n").filter {
                    $0.hasPrefix("\\citation{") || $0.hasPrefix("\\bibdata{") || $0.hasPrefix("\\bibstyle{") || $0.hasPrefix("\\@input{")
                }
                data = Data(lines.joined(separator: "\n").utf8)
            }
            hash.update(data: Data(file.path.utf8))
            hash.update(data: Data(SHA256.hash(data: data)))
        }
        return Data(hash.finalize())
    }

    private var signatureWithOutput: Data? {
        guard let inputs, let data = try? Data(contentsOf: output), !data.isEmpty else { return nil }
        return inputs + Data(SHA256.hash(data: data))
    }
    var isCurrent: Bool {
        guard let expected = signatureWithOutput else { return false }
        return (try? Data(contentsOf: stamp)) == expected
    }
    func record() { try? signatureWithOutput?.write(to: stamp, options: .atomic) }
}
