import Foundation

/// Lightweight, inode-aware disk snapshot used to detect external modifications
/// (including atomic saves from other editors, Git checkouts, iCloud Drive, and Google Drive).
public struct FileFingerprint: Equatable {
    public let modificationDate: Date?
    public let fileSize: Int?
    public let inode: UInt64?

    public init(modificationDate: Date?, fileSize: Int?, inode: UInt64?) {
        self.modificationDate = modificationDate
        self.fileSize = fileSize
        self.inode = inode
    }

    public static func capture(at url: URL) -> FileFingerprint? {
        let std = url.standardizedFileURL
        guard FileManager.default.fileExists(atPath: std.path) else { return nil }
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: std.path) else { return nil }
        let modDate = attrs[.modificationDate] as? Date
        let size = (attrs[.size] as? NSNumber)?.intValue
        let inode = (attrs[.systemFileNumber] as? NSNumber)?.uint64Value
        return FileFingerprint(modificationDate: modDate, fileSize: size, inode: inode)
    }
}

public enum ExternalChangeAction: Equatable {
    case unchanged
    case reloadSilently(newContent: String, fingerprint: FileFingerprint)
    case promptConflict(newContent: String, fingerprint: FileFingerprint)
}

public enum ExternalChangeEvaluator {
    /// Decides how an open editor tab should react when checking its backing file on disk.
    public static func evaluate(
        url: URL,
        lastKnownFingerprint: FileFingerprint?,
        lastPromptedFingerprint: FileFingerprint?,
        savedContent: String,
        isDirty: Bool
    ) -> ExternalChangeAction {
        guard let currentFP = FileFingerprint.capture(at: url) else {
            return .unchanged
        }
        if currentFP == lastKnownFingerprint {
            return .unchanged
        }
        // Read content from disk (UTF-8 with Latin-1 fallback)
        let diskContent: String
        if let str = try? String(contentsOf: url, encoding: .utf8) {
            diskContent = str
        } else if let str = try? String(contentsOf: url, encoding: .isoLatin1) {
            diskContent = str
        } else {
            return .unchanged
        }

        // Ignore timestamp-only metadata touches when content didn't actually change
        if diskContent.utf8.elementsEqual(savedContent.utf8) {
            return .unchanged
        }

        if isDirty {
            if currentFP == lastPromptedFingerprint {
                return .unchanged
            }
            return .promptConflict(newContent: diskContent, fingerprint: currentFP)
        } else {
            return .reloadSilently(newContent: diskContent, fingerprint: currentFP)
        }
    }
}

public enum DocumentWriter {
    public enum Conflict: Error { case changed }

    /// Compare the actual text inside the coordinated write, including metadata-preserving edits.
    public static func save(_ text: String, to url: URL, expecting baseline: String) throws {
        var coordinationError: NSError?
        var failure: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { target in
            do {
                let data = try Data(contentsOf: target)
                let disk = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
                guard let disk, disk.utf8.elementsEqual(baseline.utf8) || disk.utf8.elementsEqual(text.utf8)
                else { throw Conflict.changed }
                try text.write(to: target, atomically: true, encoding: .utf8)
            } catch { failure = error }
        }
        if let failure { throw failure }
        if let coordinationError { throw coordinationError }
    }
}
