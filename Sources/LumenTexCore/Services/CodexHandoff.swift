import Foundation

public enum HandoffFailure: LocalizedError, Equatable {
    case desktopUnavailable, unverified, busy, relatedThreads, notArchived, restoreRequired, cancelled

    public var errorDescription: String? {
        switch self {
        case .desktopUnavailable: return L("Open the official ChatGPT desktop app first.")
        case .unverified: return L("Could not verify this conversation. Handoff stopped.")
        case .busy: return L("Wait for the current Codex turn to finish before handing off.")
        case .relatedThreads: return L("This conversation has related threads or a managed worktree. Handoff stopped.")
        case .notArchived: return L("No archive was detected for this conversation. Nothing was sent.")
        case .restoreRequired: return L("Could not confirm restoration. Check Archived Chats or retry restoration.")
        case .cancelled: return L("Handoff cancelled. Nothing was sent.")
        }
    }
}

public struct HandoffTarget: Equatable {
    public let id: String
    public let title: String
    let lastTurn: String

    public var link: URL { URL(string: "codex://threads/" + id)! }

    // Match a complete local thread URI. Never trust titles, partial IDs or a
    // preexisting clipboard value. No query string, fragment or remote host.
    public func matches(_ link: String) -> Bool {
        link.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == self.link.absoluteString.lowercased()
    }
}

/// This helper has no prompt, editing or archive RPC. Only the owning desktop
/// client can archive. Restore a single verified ID after observing the transition.
public final class CodexHandoff {
    typealias Object = [String: Any]
    private let request: (String, Object) throws -> Object
    private let sources = ["cli", "vscode", "exec", "appServer", "subAgent", "subAgentReview",
                           "subAgentCompact", "subAgentThreadSpawn", "subAgentOther", "unknown"]

    public init(client: CodexClient) { request = client.handoffRequest }
    init(request: @escaping (String, Object) throws -> Object) { self.request = request }

    private func list(_ filter: Object, archived: Bool = false) throws -> [Object] {
        var args: Object = ["sourceKinds": sources, "modelProviders": [String](), "limit": 2,
                            "useStateDbOnly": true, "archived": archived]
        args.merge(filter) { _, value in value }
        let result = try request("thread/list", args)
        guard let data = result["data"] as? [Object],
              result["nextCursor"] == nil || result["nextCursor"] is NSNull else {
            throw HandoffFailure.unverified
        }
        return data
    }

    private func contains(_ id: String, archived: Bool) throws -> Bool {
        let data = try list(["includedThreadIds": [id]], archived: archived)
        if data.isEmpty { return false }
        guard data.count == 1, data.first?["id"] as? String == id else { throw HandoffFailure.unverified }
        return true
    }

    public func check(_ binding: CodexBinding) throws -> HandoffTarget {
        let id = binding.destination
        guard !binding.needsFork, UUID(uuidString: id) != nil,
              try contains(id, archived: false), try !contains(id, archived: true) else {
            throw HandoffFailure.unverified
        }
        let read = try request("thread/read", ["threadId": id, "includeTurns": false])
        guard let thread = read["thread"] as? Object, thread["id"] as? String == id,
              thread["ephemeral"] as? Bool == false, let cwd = thread["cwd"] as? String,
              let state = (thread["status"] as? Object)?["type"] as? String else {
            throw HandoffFailure.unverified
        }
        guard ["idle", "notLoaded"].contains(state) else { throw HandoffFailure.busy }
        guard !cwd.contains("/worktrees/"), thread["parentThreadId"] as? String == nil,
              thread["attachedToThreadId"] as? String == nil else { throw HandoffFailure.relatedThreads }
        for filter in ["ancestorThreadId", "parentThreadId", "attachedToThreadId"] {
            guard try list([filter: id]).isEmpty else { throw HandoffFailure.relatedThreads }
        }
        let recent = try request("thread/turns/list", ["threadId": id, "sortDirection": "desc",
                                                       "itemsView": "notLoaded", "limit": 1])
        guard let turns = recent["data"] as? [Object], turns.count == 1,
              let turn = turns.first, let last = turn["id"] as? String, !last.isEmpty,
              let status = turn["status"] as? String else { throw HandoffFailure.unverified }
        guard ["completed", "failed", "interrupted"].contains(status) else { throw HandoffFailure.busy }
        let name = (thread["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return HandoffTarget(id: id, title: name.isEmpty ? String(id.suffix(8)) : String(name.prefix(50)),
                             lastTurn: last)
    }

    public func archived(_ target: HandoffTarget) throws -> Bool {
        try contains(target.id, archived: true)
    }

    public func restore(_ target: HandoffTarget) throws {
        // A reply can be lost after a successful unarchive. In that case
        // verify the active ID again instead of looping through another archive.
        if try archived(target) {
            let result = try request("thread/unarchive", ["threadId": target.id])
            guard let thread = result["thread"] as? Object, thread["id"] as? String == target.id else {
                throw HandoffFailure.restoreRequired
            }
        }
        guard try contains(target.id, archived: false), try !archived(target) else {
            throw HandoffFailure.restoreRequired
        }
    }
}
