import SwiftUI
import LumenTexCore

struct CodexPanelView: View {
    @ObservedObject var model: CodexSession
    @FocusState private var composing: Bool

    var body: some View {
        VStack(alignment:.leading,spacing:11) {
            if model.choosing { connection } else { editor }
        }.padding(14).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        .tint(Color(nsColor: .systemRed))
        .sheet(isPresented:$model.sourcePreview) {
            VStack(alignment:.leading,spacing:12) {
                HStack {
                    Text("Source for this request").font(.headline)
                    Spacer()
                    Button("Done") { model.sourcePreview = false }.keyboardShortcut(.cancelAction)
                }
                Text("The prompt also includes your instruction and the existing Codex conversation context.")
                    .font(.callout).foregroundStyle(.secondary)
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:12) {
                        ForEach(model.draft?.documents ?? [],id: \.path) { document in
                            Text(document.path).bold()
                            Text(document.excerpt).textSelection(.enabled).font(.system(size:12,design:.monospaced))
                            Divider()
                        }
                    }.frame(maxWidth:.infinity,alignment:.leading)
                }
            }.padding(18).frame(width:490,height:375)
        }
        .onChange(of:model.focus,initial:true) { composing = !model.choosing }
    }

    private var connection: some View {
        VStack(alignment:.leading,spacing:9) {
            HStack {
                Text("Connect conversation").font(Font(TexTypography.editorialHeading(sizeDelta:4)))
                Spacer()
                if !model.conversation.isEmpty { Button("Back") { model.back() } }
            }
            Picker("Mode",selection:$model.mode) {
                ForEach(CodexMode.allCases,id:\.self) { mode in Text(mode.rawValue).tag(mode) }
            }.pickerStyle(.segmented).labelsHidden()
            Text(model.mode == .resume
                 ? "Continue appends your request to the original conversation. Use an idle thread. Its read-only settings may carry over."
                 : "Branch copies the existing context once, then keeps using the new conversation.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            HStack {
                TextField("Search conversations or paste an ID",text:$model.search).textFieldStyle(.roundedBorder)
                    .onSubmit { model.list() }
                Button("Search") { model.list() }
            }
            ScrollView {
                LazyVStack(alignment:.leading,spacing:0) {
                    ForEach(model.threads) { thread in
                        Button { model.bind(thread) } label: {
                            HStack {
                                VStack(alignment:.leading,spacing:3) {
                                    Text(thread.title).font(.system(size:13,weight:.medium)).lineLimit(1)
                                    Text((thread.folder as NSString).lastPathComponent + "    ·    " + thread.id.prefix(8))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if thread.busy { Text("Busy").font(.caption) }
                                if thread.id == model.binding?.threadID { Image(systemName:"checkmark") }
                                else { Image(systemName:"chevron.right").foregroundStyle(.tertiary) }
                            }.padding(.vertical,8).padding(.horizontal,5).contentShape(Rectangle())
                        }.buttonStyle(.plain).disabled(thread.busy && model.mode == .resume)
                            .help(thread.folder + "\n" + thread.id)
                        Divider()
                    }
                    if model.loading { ProgressView().controlSize(.small).padding() }
                    else if model.hasMore { Button("Load more") { model.list(more:true) }.padding(8) }
                    else if model.threads.isEmpty { Text("No matching conversations.").foregroundStyle(.secondary).padding(8) }
                }
            }
            if !model.notice.isEmpty { notice }
            Toggle("Remember for this project",isOn:$model.remember)
            HStack {
                Button("Choose CLI…") { model.selectCLI() }.help(model.cli?.path ?? "Select a Codex executable")
                if model.binding != nil { Button("Unlink") { model.unlink() } }
                Spacer()
                Button("New conversation") { model.bind(nil) }.disabled(model.cli == nil)
            }
        }
    }

    private var notice: some View {
        Text(model.notice).font(.caption).foregroundStyle(.secondary).lineLimit(4)
            .textSelection(.enabled).help(model.notice).fixedSize(horizontal:false,vertical:true)
    }

    private var editor: some View {
        VStack(alignment:.leading,spacing:9) {
            HStack(spacing:7) {
                Image(systemName:"bubble.left.and.text.bubble.right").foregroundStyle(.red)
                Button { model.choose() } label: {
                    HStack(spacing:4) {
                        Text(model.mode.rawValue).fontWeight(.semibold)
                        Text("· " + model.conversation).lineLimit(1).truncationMode(.middle)
                        Image(systemName:"chevron.down").font(.caption2)
                    }
                }.buttonStyle(.plain).disabled(model.busy || model.previewing)
                    .help(model.binding?.destination ?? "Choose a conversation")
                Spacer()
                Button { model.captureSelection() } label: { Image(systemName:"arrow.clockwise") }
                    .help("Use the current editor selection").disabled(model.busy || model.previewing)
            }
            HStack {
                Picker("Scope",selection:Binding(get:{model.scope},set:{model.setScope($0)})) {
                    ForEach(CodexScope.allCases,id:\.self) { scope in
                        if scope != .selection || model.hasSelection { Text(scope.rawValue).tag(scope) }
                    }
                }.labelsHidden().frame(width:129).disabled(model.busy || model.previewing)
                if let draft = model.draft {
                    let files = draft.documents
                    Text(files.count > 1 ? "\(files.count) sources" : (files.first?.path ?? ""))
                        .lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button { model.sourcePreview = true } label: {
                        Label("\(draft.characters) characters",systemImage:"eye").monospacedDigit()
                    }.buttonStyle(.plain).help("Inspect exactly which source text will be sent")
                }
            }.font(.callout).foregroundStyle(.secondary)
            if !model.exchanges.isEmpty {
                Divider()
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVStack(alignment:.leading,spacing:10) {
                            ForEach(model.exchanges) { turn in
                                Text(turn.request).textSelection(.enabled).padding(8)
                                    .background(.primary.opacity(0.06),in:RoundedRectangle(cornerRadius:8))
                                if !turn.answer.isEmpty {
                                    Text(turn.answer).textSelection(.enabled).lineSpacing(3)
                                }
                            }
                            if model.busy { HStack { ProgressView().controlSize(.small); Text("Waiting for Codex…").foregroundStyle(.secondary) } }
                            Color.clear.frame(height:1).id("bottom")
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    }.frame(minHeight:45,maxHeight:model.selected == nil ? .infinity : 145)
                        .onChange(of:model.exchanges.last?.answer) { reader.scrollTo("bottom",anchor:.bottom) }
                }
            }
            if let item = model.selected {
                Divider()
                reviewer(item).disabled(model.busy || model.previewing)
            }
            if !model.notice.isEmpty { notice }
            ZStack(alignment:.topLeading) {
                if model.instruction.isEmpty {
                    Text(model.selected == nil ? "Ask a question or describe the revision…" : "Refine this proposal…")
                        .foregroundStyle(.tertiary).padding(.horizontal,10).padding(.vertical,7)
                }
                TextEditor(text:$model.instruction).scrollContentBackground(.hidden).focused($composing)
                    .font(.system(size:13)).padding(5)
            }.frame(minHeight:48,idealHeight:65,maxHeight:100)
                .background(.primary.opacity(0.045),in:RoundedRectangle(cornerRadius:8))
                .overlay(RoundedRectangle(cornerRadius:8).stroke(.primary.opacity(0.12)))
            HStack {
                Text(model.previewing ? "Compiling a private copy…" : "Only accepted edits enter your editor.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                if model.busy || model.previewing { Button("Stop") { model.stop() } }
                else {
                    Button("Send   ⌘↩") { model.send() }.keyboardShortcut(.return,modifiers:.command)
                        .buttonStyle(.borderedProminent)
                        .disabled(model.draft == nil || model.instruction.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func reviewer(_ edit: ProposedEdit) -> some View {
        VStack(alignment:.leading,spacing:7) {
            HStack {
                Button("\(edit.path) · L\(edit.line)") { model.locate() }.buttonStyle(.link).lineLimit(1)
                if edit.numbersChanged { Label("Numbers",systemImage:"number").foregroundStyle(.orange).font(.caption) }
                Spacer()
                Button { model.index -= 1; model.locate() } label:{Image(systemName:"chevron.left")}.disabled(model.index == 0)
                Text("\(model.index + 1) / \(model.remaining.count)").monospacedDigit().font(.caption)
                Button { model.index += 1; model.locate() } label:{Image(systemName:"chevron.right")}
                    .disabled(model.index + 1 >= model.remaining.count)
            }
            ScrollView {
                VStack(alignment:.leading,spacing:5) {
                    passage(edit.before,other:edit.after,added:false)
                    passage(edit.after,other:edit.before,added:true)
                }
            }.id(edit.id).frame(minHeight:82,maxHeight:.infinity)
            HStack {
                Button("Preview PDF") { model.preview() }
                Spacer()
                Menu("All") {
                    Button("Accept all") { model.decide(accept:true,all:true) }
                    Button("Reject all") { model.decide(accept:false,all:true) }
                }.fixedSize().disabled(model.remaining.count < 2)
                Button("Reject") { model.decide(accept:false,all:false) }
                Button("Accept") { model.decide(accept:true,all:false) }.buttonStyle(.borderedProminent).tint(.green)
            }
        }
    }

    private func passage(_ source:String,other:String,added:Bool) -> some View {
        let tint: Color = added ? .green : .red
        return HStack(alignment:.firstTextBaseline,spacing:7) {
            Text(added ? "+" : "−").bold().foregroundStyle(tint)
            Text(diffText(source,other:other,tint:tint)).font(Font(TexTypography.editorFont()))
                .lineSpacing(3).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
        }.padding(8).background(tint.opacity(0.07),in:RoundedRectangle(cornerRadius:7))
    }

    private func diffText(_ source:String,other:String,tint:Color) -> AttributedString {
        if source.isEmpty { return AttributedString("∅") }
        guard source.utf8.count + other.utf8.count < 9000 else { return AttributedString(source) }
        func tokens(_ text:String) -> [String] {
            let pattern = try! NSRegularExpression(pattern:#"\s+|[a-zA-Z0-9_]+|[^\s]"#)
            return pattern.matches(in:text,range:NSRange(location:0,length:text.utf16.count)).map { (text as NSString).substring(with:$0.range) }
        }
        let parts = tokens(source)
        let changed = Set(parts.difference(from:tokens(other)).insertions.compactMap { change -> Int? in
            if case .insert(let i,_,_) = change { return i }
            return nil
        })
        var result = AttributedString()
        for (i, token) in parts.enumerated() {
            var run = AttributedString(token)
            if changed.contains(i) { run.backgroundColor = tint.opacity(0.18) }
            result.append(run)
        }
        return result
    }
}
