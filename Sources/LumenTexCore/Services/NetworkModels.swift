import Foundation
import CryptoKit

public enum Distribution {
    public static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "3.0.3"
    public static let metadata = URL(string: "https://api.github.com/repos/Klawens/LumenTex/releases?per_page=30")!
    public static let interval: TimeInterval = 3600

    public static func components(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        let values = parts.compactMap { Int($0) }
        guard values.count == 3, values.allSatisfy({ (0...9999).contains($0) }),
              values.map(String.init).joined(separator: ".") == version else { return nil }
        return values
    }

    public static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public struct Update {
        public let version: String
        public let releaseNotes: URL
        public let download: URL
        public let digest: String
        public let size: Int
        public func verify(_ data: Data) -> Bool {
            data.count == size && digest == "sha256:" + Distribution.hash(data)
        }
    }

    public static func check(_ data: Data, current: String = version) throws -> Update? {
        struct Release: Decodable {
            struct Asset: Decodable {
                let name: String
                let browser_download_url: String
                let digest: String?
                let size: Int
            }
            let tag_name: String
            let draft: Bool
            let prerelease: Bool
            let assets: [Asset]
        }
        guard var highest = components(current) else { throw URLError(.cannotParseResponse) }
        let releases = try JSONDecoder().decode([Release].self, from: data)
        var result: Update?
        for release in releases where !release.draft && !release.prerelease {
            let tag = release.tag_name
            guard tag.hasPrefix("v") else { continue }
            let next = String(tag.dropFirst())
            guard let candidate = components(next), highest.lexicographicallyPrecedes(candidate) else { continue }
            let name = "LumenTex-\(next)-macOS-arm64.zip"
            let base = "https://github.com/Klawens/LumenTex/releases"
            let url = "\(base)/download/\(tag)/\(name)"
            guard let asset = release.assets.first(where: { $0.name == name && $0.browser_download_url == url }),
                  (1...64_000_000).contains(asset.size),
                  let digest = asset.digest, digest.range(of: "^sha256:[0-9a-f]{64}$", options: .regularExpression) != nil,
                  let download = URL(string: url), let notes = URL(string: "\(base)/tag/\(tag)") else { continue }
            highest = candidate
            result = Update(version: next, releaseNotes: notes, download: download, digest: digest, size: asset.size)
        }
        return result
    }
}

public struct OnlineCounts: Decodable {
    public let total: Int
    public let versions: [String:Int]
    public let platforms: [String:Int]?

    public var platformSummary: String {
        guard let platforms else { return "" }
        let unknown = platforms["unknown", default: 0]
        let known = "Mac \(platforms["mac", default: 0]) · Windows \(platforms["windows", default: 0])"
        return unknown == 0 ? known : known + " · \(InterfaceLanguage.current.text("Unknown platform")) \(unknown)"
    }

    public static func parse(_ data: Data) throws -> OnlineCounts {
        let value = try JSONDecoder().decode(Self.self, from: data)
        guard value.versions.count <= 128, (0...50000).contains(value.total),
              value.versions.allSatisfy({ Distribution.components($0.key) != nil && (1...50000).contains($0.value) }),
              value.versions.values.reduce(0,+) == value.total else { throw URLError(.badServerResponse) }
        if let groups = value.platforms {
            guard groups["mac"] != nil, groups["windows"] != nil,
                  groups.keys.allSatisfy({ ["mac", "windows", "unknown"].contains($0) }),
                  groups.values.allSatisfy({ (0...50000).contains($0) }),
                  groups.values.reduce(0,+) == value.total else { throw URLError(.badServerResponse) }
        }
        return value
    }
}

/// Heartbeats normally arrive three times per server TTL. After an interruption
/// retry sooner, without allowing repeated failures to generate a request storm.
public struct PresenceSchedule {
    private var delay: TimeInterval = 0
    public init() {}
    public var isRetrying: Bool { delay != 0 }

    public mutating func nextDelay(success: Bool) -> TimeInterval {
        delay = success ? 0 : min(30, max(5, delay * 2))
        return success ? 30 : delay
    }
}
