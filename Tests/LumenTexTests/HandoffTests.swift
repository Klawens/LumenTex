import Foundation
import Testing
@testable import LumenTexCore

@Suite("Local conversation handoff")
struct HandoffTests {
    final class Store {
        let id = UUID().uuidString.lowercased()
        var archived = false
        var unrelatedArchived = false
        var child = false
        var attached = false
        var active = false
        var invalidID = false
        var changedTurn = false
        var wrongRestore = false
        var unavailable = false
        var calls = [String]()
        var link: CodexBinding { CodexBinding(threadID: "original", mode: .fork, branchID: id) }

        func rpc(_ method: String, _ args: [String:Any]) throws -> [String:Any] {
            calls.append(method)
            let record = ["id":id]
            switch method {
            case "thread/list":
                if args["ancestorThreadId"] != nil { return ["data":child ? [record] : []] }
                if args["parentThreadId"] != nil { return ["data":[]] }
                if args["attachedToThreadId"] != nil { return ["data":attached ? [record] : []] }
                #expect(args["includedThreadIds"] as? [String] == [id])
                if args["archived"] as? Bool == true && unrelatedArchived { return ["data":[["id":"other"]]] }
                return ["data":(args["archived"] as? Bool) == archived ? [record] : []]
            case "thread/read":
                #expect(args["threadId"] as? String == id)
                #expect(args["includeTurns"] as? Bool == false)
                return ["thread":["id":invalidID ? "incorrect" : id, "status":["type":"notLoaded"],
                                  "ephemeral":false, "cwd":"/paper", "name":"Paper"] as [String:Any]]
            case "thread/turns/list":
                #expect(args["itemsView"] as? String == "notLoaded")
                return ["data":[["id":changedTurn ? "new" : "t", "status":active ? "inProgress" : "completed"]]]
            case "thread/unarchive":
                #expect(args["threadId"] as? String == id)
                guard archived, !unavailable else { throw HandoffFailure.restoreRequired }
                archived = false
                return ["thread":["id":wrongRestore ? "other" : id]]
            default:
                Issue.record("Unexpected operation \(method)")
                throw HandoffFailure.unverified
            }
        }
    }

    @Test func verifyExactLocalLink() throws {
        let store = Store()
        let handoff = CodexHandoff(request:store.rpc)
        let target = try handoff.check(store.link)
        let uri = "codex://threads/" + store.id
        #expect(target.matches(uri))
        for bad in ["", "Paper", store.id, uri+"x", uri+"?target=else", uri+"#test",
                    "codex://threads/original", "codex://other/"+store.id] {
            #expect(!target.matches(bad))
        }
        store.changedTurn = true
        #expect(try handoff.check(store.link) != target)
        #expect(!store.calls.contains("thread/unarchive"))
    }

    @Test func failClosedAtPreflight() {
        for key in [\Store.archived, \Store.child, \Store.attached, \Store.active, \Store.invalidID] {
            let store = Store()
            store[keyPath:key] = true
            let handoff = CodexHandoff(request:store.rpc)
            #expect(throws:HandoffFailure.self) { _ = try handoff.check(store.link) }
            #expect(!store.calls.contains("thread/unarchive"))
        }
    }

    @Test func unrelatedArchiveDoesNotRestoreAnything() throws {
        let store = Store()
        let api = CodexHandoff(request:store.rpc)
        let target = try api.check(store.link)
        store.unrelatedArchived = true
        #expect(throws:HandoffFailure.self) { try api.restore(target) }
        #expect(!store.calls.contains("thread/unarchive"))
    }

    @Test func restoreOnlyAfterObservedTransition() throws {
        let store = Store()
        let api = CodexHandoff(request:store.rpc)
        let target = try api.check(store.link)
        #expect(try !api.archived(target))
        store.archived = true
        #expect(try api.archived(target))
        try api.restore(target)
        #expect(!store.archived)
        try api.restore(target)
        #expect(store.calls.filter { $0 == "thread/unarchive" }.count == 1)
    }

    @Test func incompleteRestoreRequiresRecovery() throws {
        let store = Store()
        let api = CodexHandoff(request:store.rpc)
        let target = try api.check(store.link)
        store.archived = true
        store.unavailable = true
        #expect(throws:HandoffFailure.self) { try api.restore(target) }
        #expect(store.archived)
        store.unavailable = false
        store.wrongRestore = true
        #expect(throws:HandoffFailure.self) { try api.restore(target) }
    }
}
