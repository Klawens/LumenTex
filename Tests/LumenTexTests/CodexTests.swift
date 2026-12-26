import Foundation
import Testing
import PDFKit
@testable import LumenTexCore

@Suite("Codex suggestions")
struct CodexTests {
    private func project(_ text: String, _ body: (URL,URL) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("LumenCodexTests-\(UUID())")
        defer { try? FileManager.default.removeItem(at:root) }
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        let file = root.appendingPathComponent("paper.tex")
        try text.write(to:file,atomically:true,encoding:.utf8)
        try body(root,file)
    }

    @Test func continueIsDefaultAndScopedToProject() throws {
        let suite = "LumenTexTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName:suite))
        defer { defaults.removePersistentDomain(forName:suite) }
        let a = URL(fileURLWithPath:"/paper-a"), b = URL(fileURLWithPath:"/paper-b")
        let link = CodexBinding(threadID:"original")
        #expect(link.mode == .resume)
        CodexBinding.store(link,root:a,defaults:defaults)
        #expect(CodexBinding.load(root:a,defaults:defaults) == link)
        #expect(CodexBinding.load(root:b,defaults:defaults) == nil)
        let fork = CodexBinding(threadID:"original",mode:.fork,branchID:"copy")
        #expect(fork.destination == "copy")
        CodexBinding.store(nil,root:a,defaults:defaults)
        #expect(CodexBinding.load(root:a,defaults:defaults) == nil)
    }

    @Test func selectionIsExactAndDoesNotDiscloseRest() throws {
        let source = "Outside α\n😀 一段文字。 Outside ω\n"
        try project(source) { root, file in
            let range = (source as NSString).range(of:"一段文字。")
            let draft = try CodexDraft(root:root,main:file,active:file,selection:range,scope:.selection,buffers:[:])
            let prompt = try draft.prompt(instruction:"Polish")
            #expect(!prompt.contains("Outside"))
            #expect(prompt.contains("一段文字。"))
            let result = try Proposal(draft:draft,changes:[.init(file:0,before:"文字",after:"正文")])
            #expect(result.text(file:0,including:[0]) == "Outside α\n😀 一段正文。 Outside ω\n")
            #expect(throws: ManuscriptError.self) {
                _ = try Proposal(draft:draft,changes:[.init(file:0,before:"Outside",after:"inside")])
            }
        }
    }

    @Test func paragraphAndNestedSection() throws {
        let source = "\\section{One}\r\nOld.\\par\r\nFirst line.\r\nSecond line.\r\n\r\n\\subsection{Child}\r\nBody.\r\n\\section{Two}\r\nLast."
        let ns = source as NSString
        let cursor = NSRange(location:ns.range(of:"First").location,length:0)
        let paragraph = try CodexDraft.span(.paragraph,text:source,selection:cursor)
        #expect(ns.substring(with:paragraph) == "First line.\r\nSecond line.")
        let section = try CodexDraft.span(.section,text:source,selection:cursor)
        #expect(ns.substring(with:section).contains("Child"))
        #expect(!ns.substring(with:section).contains("Two"))
        #expect(throws: ManuscriptError.self) { _ = try CodexDraft.span(.selection,text:source,selection:cursor) }
    }

    @Test func followsOnlyReachableTeXAndUsesUnsavedEdits() throws {
        try project("\\input{part}\n% \\input{unrelated}\n\\include{part}") { root, file in
            let child = root.appendingPathComponent("part.tex")
            try "old".write(to:child,atomically:true,encoding:.utf8)
            try "secret".write(to:root.appendingPathComponent("unrelated.tex"),atomically:true,encoding:.utf8)
            let draft = try CodexDraft(root:root,main:file,active:child,selection:NSRange(),scope:.paper,buffers:[child:"new \\input{paper}"])
            #expect(draft.documents.map(\.path) == ["paper.tex","part.tex"])
            #expect(draft.documents[1].text.hasPrefix("new"))
            #expect(try !draft.prompt(instruction:"Review").contains("secret"))
            #expect(throws: ManuscriptError.self) {
                _ = try CodexDraft(root:root,main:file,active:file,selection:NSRange(),scope:.paper,buffers:[file:"\\input{../outside}"])
            }
        }
    }

    @Test func validatesEditsAndRejectsStaleSources() throws {
        try project("Alpha alpha beta beta.") { root, file in
            let draft = try CodexDraft(root:root,main:file,active:file,selection:NSRange(),scope:.file,buffers:[:])
            for changes: [CodexReply.Edit] in [
                [.init(file:1,before:"Alpha",after:"x")],
                [.init(file:0,before:"beta",after:"x")],
                [.init(file:0,before:"",after:"x")],
                [.init(file:0,before:"Alpha",after:"x"),.init(file:0,before:"Alpha alpha",after:"y")]
            ] {
                #expect(throws: ManuscriptError.self) { _ = try Proposal(draft:draft,changes:changes) }
            }
            let proposal = try Proposal(draft:draft,changes:[.init(file:0,before:"Alpha",after:"New")])
            #expect(throws: ManuscriptError.self) { try proposal.validate(files:[0],buffers:[file:"not the same"]) }
            try "external".write(to:file,atomically:true,encoding:.utf8)
            #expect(throws: ManuscriptError.self) { try proposal.validate(files:[0],buffers:[file:"Alpha alpha beta beta."]) }
            #expect(try String(contentsOf:file,encoding:.utf8) == "external")
        }
    }

    @Test func partialAcceptanceAndFollowupKeepScope() throws {
        let source = "prefix one 10 dB three suffix"
        try project(source) { root, file in
            let selection = (source as NSString).range(of:"one 10 dB three")
            let draft = try CodexDraft(root:root,main:file,active:file,selection:selection,scope:.selection,buffers:[:])
            var result = try Proposal(draft:draft,changes:[
                .init(file:0,before:"one",after:"a longer phrase"),.init(file:0,before:"10",after:"12"),
                .init(file:0,before:"three",after:"last")
            ])
            result.accept([0])
            result.reject([2])
            #expect(result.remaining.count == 1)
            #expect(result.edits[1].numbersChanged)
            let newRange = result.rangeInEditor(result.edits[1])
            #expect((result.text(file:0) as NSString).substring(with:newRange) == "10")
            let newDraft = try draft.rebased(on:result)
            #expect(newDraft.documents[0].excerpt == "a longer phrase 10 dB three")
            #expect(result.text(file:0,including:[1,2]) == "prefix a longer phrase 12 dB three suffix")
            #expect(try String(contentsOf:file,encoding:.utf8) == source)
        }
    }

    @Test func streamingShowsOnlyProse() {
        #expect(CodexReply.streamingText(#"{"reply":"first\nline \"sample\""#) == "first\nline \"sample\"")
        #expect(CodexReply.streamingText(#"{"reply":"好","edits":[{"before":"hidden"}]}"#) == "好")
        #expect(CodexReply.streamingText(#"{"edits":[]"#) == nil)
    }

    @Test func privatePreviewDoesNotTouchPublishedFiles() throws {
        guard let exe = TeXEnvironment.shared.findExecutable("pdflatex") else { return }
        let source = "\\documentclass{article}\\begin{document}Original\\end{document}"
        try project(source) { root, file in
            let pdf = root.appendingPathComponent("paper.pdf")
            try Data("previous".utf8).write(to:pdf)
            let path = URL(fileURLWithPath:exe).deletingLastPathComponent().path
            var folder: URL?
            let data = try ShadowBuildEngine.preview(root:root,main:file,buffers:[file:source.replacingOccurrences(of:"Original",with:"Candidate")],engine:.pdflatex,customPath:path) { folder = $0.cacheBaseURL }
            #expect(PDFDocument(data:data)?.string?.contains("Candidate") == true)
            #expect(try String(contentsOf:pdf,encoding:.utf8) == "previous")
            #expect(try String(contentsOf:file,encoding:.utf8) == source)
            #expect(!FileManager.default.fileExists(atPath:folder!.path))
            #expect(throws: ManuscriptError.self) {
                _ = try ShadowBuildEngine.preview(root:root,main:file,buffers:[file:"\\badcontrol"],engine:.pdflatex,customPath:path)
            }
            #expect(try String(contentsOf:pdf,encoding:.utf8) == "previous")
        }
    }
}

extension CodexTests {
    // Offline stdio fixture exercises the same framing and request IDs as a local app-server.
    private func transport(_ scenario: String, keepOpen: Bool = false, _ run: (CodexClient) throws -> Void) throws {
        try project("source") { root,_ in
            let fixture = root.appendingPathComponent("server.sh")
            let script = #"""
            scenario="$1"
            while IFS= read -r line; do
              id=$(printf '%s' "$line" | sed -En 's/.*"id":([0-9]+).*/\1/p')
              test -n "$id" || continue
              case "$line" in
                *'"initialize"'*) result='{}' ;;
                *'"thread\/list"'*) result='{"data":[{"id":"a","name":"Paper","cwd":"/project","status":{"type":"idle"}}],"nextCursor":"next"}' ;;
                *'"model\/list"'*) result='{"data":[{"model":"available","isDefault":true,"defaultReasoningEffort":"medium","supportedReasoningEfforts":[{"reasoningEffort":"low"},{"reasoningEffort":"medium"},{"reasoningEffort":"high"},{"reasoningEffort":"ultra"}]}]}' ;;
                *'"thread\/read"'*) result='{"thread":{"id":"a","model":"unsupported","status":{"type":"idle"}}}'
                  if test "$scenario" = gone; then
                    case "$line" in *'"threadId":"deleted"'*)
                      printf '{"id":%s,"error":{"code":-32600,"message":"thread not loaded: deleted"}}\n' "$id"
                      continue ;;
                    esac
                  fi
                  if test "$scenario" = priority; then result='{"thread":{"id":"a","model":"available","reasoningEffort":"high","status":{"type":"idle"}}}'; fi
                  if test "$scenario" = busy; then result='{"thread":{"id":"a","status":{"type":"active"}}}'; fi ;;
                *'"thread\/fork"'*) test "$scenario" = fork || exit 2
                  result='{"thread":{"id":"child"},"sandbox":{"type":"readOnly"},"approvalPolicy":"never"}' ;;
                *'"thread\/resume"'*)
                  resumes=$((resumes+1))
                  if test "$scenario" = priority && test "$resumes" -ne 1; then exit 10; fi
                  if test "$scenario" = writer || { test "$scenario" = releasing && test "$resumes" -lt 2; }; then
                    test "$resumes" -le 3 || exit 6
                    printf '{"id":%s,"error":{"code":-32600,"message":"thread a already has an active writer"}}\n' "$id"
                    continue
                  fi
                  if test "$scenario" = priority; then
                    case "$line" in *'"model":'*) exit 12 ;; esac
                  else
                    case "$line" in *'"model":"available"'*) ;; *) exit 4 ;; esac
                  fi
                  result='{"thread":{"id":"a"},"sandbox":{"type":"readOnly"},"approvalPolicy":"never"}'
                  if test "$scenario" = unsafe; then result='{"thread":{"id":"a"},"sandbox":{"type":"workspaceWrite"},"approvalPolicy":"never"}'; fi ;;
                *'"turn\/start"'*)
                  if test "$scenario" = priority; then
                    turns=$((turns+1))
                    case "$turns:$line" in
                      1:*'"effort":"high"'*|2:*'"effort":"ultra"'*|3:*'"effort":"ultra"'*) ;;
                      *) exit 11 ;;
                    esac
                  fi
                  if test "$scenario" = turnFailure; then
                    if test -n "$started"; then exit 7; fi
                    started=yes
                    printf '{"id":%s,"error":{"code":-32600,"message":"thread a already has an active writer"}}\n' "$id"
                    continue
                  fi
                  thread=a
                  if test "$scenario" = fork; then thread=child; fi
                  echo '{"method":"item/agentMessage/delta","params":{"turnId":"t","threadId":"unrelated","itemId":"other","delta":"{\"reply\":\"secret"}}'
                  echo '{"id":'"$id"',"result":{"turn":{"id":"t"}}}'
                  echo '{"method":"item/agentMessage/delta","params":{"turnId":"t","threadId":"'"$thread"'","itemId":"m","delta":"{\"reply\":\"short"}}'
                  echo '{"method":"item/completed","params":{"turnId":"t","threadId":"'"$thread"'","item":{"type":"agentMessage","text":"{\"reply\":\"shorter\",\"edits\":[]}"}}}'
                  echo '{"method":"turn/completed","params":{"threadId":"'"$thread"'","turn":{"id":"t","status":"completed"}}}'
                  continue ;;
                *) exit 5 ;;
              esac
              printf '{"id":%s,"result":%s}\n' "$id" "$result"
            done
            """#
            try script.replacingOccurrences(of:"echo '",with:"printf '%s\\n' '").write(to:fixture,atomically:true,encoding:.utf8)
            let client = CodexClient(executable:URL(fileURLWithPath:"/bin/sh"),workingDirectory:root,
                                     extraArguments:[fixture.path,scenario],timeout:3,keepOpen:keepOpen)
            try run(client)
        }
    }

    @Test func listAndResumeWithFilteredStream() throws {
        try transport("list") { client in
            let (rows,cursor) = try client.list()
            #expect(rows.first?.title == "Paper")
            #expect(cursor == "next")
        }
        for scenario in ["resume","fork"] {
            try transport(scenario) { client in
                let request = CodexBinding(threadID:"a",mode:scenario == "resume" ? .resume : .fork)
                var linked: CodexBinding?, messages = [String]()
                let reply = try client.send("local",binding:request,root:URL(fileURLWithPath:"/project"),
                                            onThread:{linked = $0},onText:{messages.append($0)})
                #expect(linked?.destination == (scenario == "resume" ? "a" : "child"))
                #expect(messages == ["short","shorter"])
                #expect(reply.edits.isEmpty)
            }
        }
    }

    @Test func retainWriterAndChangeEffortBetweenTurns() throws {
        try transport("priority", keepOpen: true) { client in
            defer { client.disconnect() }
            let target = CodexBinding(threadID:"a")
            let project = URL(fileURLWithPath:"/project")
            let profile = try client.prepare(binding: target, root: project)
            #expect(profile.connected)
            #expect(profile.levels == ["low","medium","high","ultra"])
            #expect(profile.effort == "high")
            for level in [nil, "ultra", nil] as [String?] {
                let answer = try client.send("sample", binding: target, root: project, effort: level,
                                             onThread: { linked in #expect(linked == target) }, onText: { _ in })
                #expect(answer.reply == "shorter")
            }
            #expect(client.info?.effort == "ultra")
            client.disconnect()
            #expect(client.info == nil)
        }
    }

    @Test func waitingKeepsReasoningChoicesWithoutSubmitting() throws {
        try transport("writer", keepOpen: true) { client in
            defer { client.disconnect() }
            let binding = CodexBinding(threadID: "a")
            do {
                _ = try client.prepare(binding: binding, root: URL(fileURLWithPath: "/project"))
                Issue.record("Expected writer conflict")
            } catch let error as CodexThreadConflict {
                #expect(error == .activeWriter)
                #expect(client.info?.connected == false)
                #expect(client.info?.levels.contains("ultra") == true)
            }
        }
    }

    @Test func missingBranchDoesNotRedirectDraft() throws {
        try transport("gone", keepOpen: true) { client in
            let stale = CodexBinding(threadID: "a", mode: .fork, branchID: "deleted")
            do {
                _ = try client.prepare(binding: stale, root: URL(fileURLWithPath: "/project"))
                Issue.record("No silent rebind after deletion")
            } catch let missing as CodexUnavailableThread {
                #expect(missing.original?.id == "a")
                #expect(client.info == nil)
            }
        }
    }

    @Test func effortValidationAndDeferredFork() throws {
        try transport("fork", keepOpen: true) { client in
            let target = CodexBinding(threadID:"a", mode:.fork)
            let profile = try client.prepare(binding: target, root: URL(fileURLWithPath:"/project"))
            #expect(!profile.connected)
            #expect(profile.effort == "medium")
            client.disconnect()
        }
        try transport("resume", keepOpen: true) { client in
            do {
                _ = try client.send("sample", binding: CodexBinding(threadID:"a"),
                                    root: URL(fileURLWithPath:"/project"), effort: "unsupported",
                                    onThread: { _ in Issue.record("Should not submit") }, onText: { _ in })
                Issue.record("Expected unsupported effort failure")
            } catch {
                #expect(error is ManuscriptError)
                #expect(client.info == nil)
            }
        }
    }

    @Test func transientWriterReleasesWithoutForking() throws {
        try transport("releasing") { client in
            var opened = [CodexBinding]()
            let target = CodexBinding(threadID: "a")
            let reply = try client.send("sample", binding: target, root: URL(fileURLWithPath: "/project"),
                                        onThread: { opened.append($0) }, onText: { _ in })
            #expect(opened == [target])
            #expect(reply.reply == "shorter")
        }
    }

    @Test func persistentWriterLeavesChoiceToUser() throws {
        try transport("writer") { client in
            let target = CodexBinding(threadID: "parent", mode: .fork, branchID: "a")
            do {
                _ = try client.send("unsent", binding: target, root: URL(fileURLWithPath: "/project"),
                                    onThread: { _ in Issue.record("Should not bind") },
                                    onText: { _ in Issue.record("Should not send") })
                Issue.record("Expected writer conflict")
            } catch {
                #expect((error as? CodexThreadConflict) == .activeWriter)
                #expect(!error.localizedDescription.contains("thread/resume"))
                #expect(!error.localizedDescription.contains("active writer"))
            }
            #expect(target.branchFromCurrent() == CodexBinding(threadID: "a", mode: .fork))
            #expect(target.destination == "a")
        }
    }

    @Test func turnStartErrorsAreNeverRetried() throws {
        try transport("turnFailure") { client in
            do {
                _ = try client.send("sample", binding: CodexBinding(threadID: "a"), root: URL(fileURLWithPath: "/project"),
                                    onThread: { _ in Issue.record("Should not acknowledge a failed turn") },
                                    onText: { _ in Issue.record("Should not stream") })
                Issue.record("Expected a turn error")
            } catch {
                #expect(error is ManuscriptError)
                #expect(error.localizedDescription.contains("turn/start"))
            }
        }
    }

    @Test func blocksUnsafeOrBusyConversations() throws {
        for scenario in ["busy","unsafe"] {
            try transport(scenario) { client in
                do {
                    _ = try client.send("private",binding:CodexBinding(threadID:"a"),root:URL(fileURLWithPath:"/project"),
                                       onThread:{ _ in Issue.record("Should not bind") },onText:{ _ in Issue.record("Should not send") })
                    Issue.record("Expected refusal")
                } catch {
                    if scenario == "busy" {
                        #expect((error as? CodexThreadConflict) == .busy)
                    } else {
                        #expect(error.localizedDescription.contains("read-only"))
                    }
                }
            }
        }
    }
}
