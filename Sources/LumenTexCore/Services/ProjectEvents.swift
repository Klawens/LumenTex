import Foundation
import CoreServices

/// Delivered on the main queue. The callback object stays alive until the stream releases it.
public final class ProjectEvents {
    private final class Handler {
        let receive: ([URL], Bool) -> Void
        init(_ receive: @escaping ([URL], Bool) -> Void) { self.receive = receive }
    }
    private let stream: FSEventStreamRef
    public init?(root: URL, receive: @escaping ([URL], Bool) -> Void) {
        let box = Handler(receive)
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(box).toOpaque(),
            retain: { ptr in _ = Unmanaged<Handler>.fromOpaque(ptr!).retain(); return ptr },
            release: { ptr in Unmanaged<Handler>.fromOpaque(ptr!).release() }, copyDescription: nil)
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagMarkSelf)
        guard let source = FSEventStreamCreate(nil, { _, info, _, paths, flags, _ in
            guard let info, let items = unsafeBitCast(paths, to: NSArray.self) as? [String] else { return }
            let dropped = items.indices.contains { flags[$0] & UInt32(kFSEventStreamEventFlagMustScanSubDirs) != 0 }
            let changes = items.indices.compactMap { index -> URL? in
                guard ProjectEvents.isChange(flags[index]) else { return nil }
                return URL(fileURLWithPath: items[index])
            }
            Unmanaged<Handler>.fromOpaque(info).takeUnretainedValue().receive(changes, dropped)
        }, &context, [root.path] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.25, flags)
        else { return nil }
        stream = source
        FSEventStreamSetDispatchQueue(source, .main)
        guard FSEventStreamStart(source) else { return nil }
    }
    deinit {
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }

    static func isChange(_ flags: FSEventStreamEventFlags) -> Bool {
        // APFS can report the source of our staging copy as created or modified.
        // An external clone is still a real input change.
        let ownClone = UInt32(kFSEventStreamEventFlagOwnEvent | kFSEventStreamEventFlagItemCloned)
        guard flags & ownClone != ownClone else { return false }
        let edits = kFSEventStreamEventFlagItemCreated | kFSEventStreamEventFlagItemRemoved |
            kFSEventStreamEventFlagItemRenamed | kFSEventStreamEventFlagItemModified
        return flags & UInt32(edits) != 0
    }

    public static func isInput(_ url: URL, root: URL, main: URL?) -> Bool {
        let path = url.standardizedFileURL.path
        let prefix = root.standardizedFileURL.path + "/"
        guard path.hasPrefix(prefix),
              !path.dropFirst(prefix.count).split(separator: "/").contains(where: { $0.hasPrefix(".") || $0 == "node_modules" }),
              path != main?.deletingPathExtension().appendingPathExtension("pdf").standardizedFileURL.path else { return false }
        switch FileKind.detect(for: url) {
        case .latex, .bibtex, .image, .pdf: return true
        default: return false
        }
    }
}
