import SwiftUI
import PDFKit
import LumenTexCore

// Use the macOS 14 property wrapper even with SDKs that overload State as a macro.
private typealias ViewState<Value> = SwiftUI.State<Value>

private extension Font {
    static var heading: Font { Font(TexTypography.editorialHeading(sizeDelta: 5)) }
    static var manuscript: Font { Font(TexTypography.editorFont()) }
    static var interface: Font { Font(TexTypography.uiFont()) }
}

struct ManuscriptView: View {
    @ObservedObject var model: ManuscriptSession
    @Environment(\.colorScheme) private var scheme
    private var theme: EditorTheme {
        EditorTheme.resolve(AppSettings.shared.editorThemeID, systemIsDark: scheme == .dark)
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Picker(L("Manuscript"), selection: $model.page) {
                    ForEach(ManuscriptPage.allCases, id: \.self) { mode in
                        Text(mode == .review ? L("Review") + " (\(model.changes.count))" : L(mode.rawValue)).tag(mode)
                    }
                }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 650)
                Spacer()
                if model.busy { ProgressView().controlSize(.small) }
                Button(L("Milestone…")) { model.milestone() }.disabled(model.busy)
                Button { model.refresh() } label: { Image(systemName: "arrow.clockwise") }
                    .help(L("Refresh from disk")).disabled(model.busy)
            }.padding(14)
            Divider()
            Group {
                if model.current == nil {
                    ContentUnavailableView(L("Local history"), systemImage: "clock.arrow.circlepath",
                                           description: Text(model.busy ? L("Reading the saved project…") : L("Refresh to retry.")))
                } else {
                    switch model.page {
                    case .review: ReviewView(model: model)
                    case .history: HistoryView(model: model)
                    case .compare: ComparisonView(model: model)
                    case .references: ReferencesView(model: model)
                    case .inspector: InspectorView(model: model)
                    }
                }
            }
            .disabled(model.busy)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            HStack {
                Image(systemName: model.message.isEmpty ? "doc.text" : "exclamationmark.triangle")
                Text(!model.message.isEmpty ? model.message : model.stale ? L("Project updated. Refresh to see the latest saved files.") :
                    "Saved files only   ·   \(model.versions.count) versions   ·   \(model.current?.main ?? model.project)")
                    .lineLimit(3).textSelection(.enabled)
                Spacer()
                if model.stale { Button(L("Refresh")) { model.refresh() }.disabled(model.busy) }
            }.font(.callout).foregroundStyle(model.message.isEmpty ? Color.secondary : Color.orange)
                .padding(.horizontal, 16).padding(.vertical, 9)
        }
        .font(.interface)
        .background(Color(nsColor: theme.background))
        .environment(\.colorScheme, theme.isDark ? .dark : .light)
        .tint(Color(nsColor: theme.caret))
        .frame(minWidth: 780, minHeight: 450)
    }
}

private struct SplitList<Item: Identifiable, Detail: View>: View where Item.ID: Hashable {
    let rows: [Item]
    let empty: String
    let title: (Item) -> String
    let subtitle: (Item) -> String
    @ViewBuilder let detail: (Item) -> Detail
    @ViewState private var selection: Item.ID?
    private var active: Item? { rows.first { $0.id == selection } ?? rows.first }

    var body: some View {
        if let active {
            HSplitView {
                List(rows, selection: Binding(get: { active.id }, set: { selection = $0 })) { row in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title(row)).font(.interface.weight(.medium)).lineLimit(2)
                        Text(subtitle(row)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }.padding(.vertical, 4).tag(row.id)
                }.listStyle(.sidebar).frame(minWidth: 205, idealWidth: 260, maxWidth: 300)
                detail(active).id(active.id).frame(minWidth: 450, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        } else {
            ContentUnavailableView(empty, systemImage: "doc.text.magnifyingglass").frame(maxHeight: .infinity)
        }
    }
}

private struct ReviewView: View {
    @ObservedObject var model: ManuscriptSession
    @ViewState private var numbersOnly = false
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(L("Changes since review")).font(.heading)
                Spacer()
                Toggle(L("Numbers only"), isOn: $numbersOnly)
                Button(L("Accept all")) { model.accept(nil) }.disabled(model.changes.isEmpty || numbersOnly)
            }.padding(14)
            Divider()
            SplitList(rows: model.changes.filter { !numbersOnly || $0.numberChange != nil },
                      empty: numbersOnly ? L("No changed numbers") : L("All saved changes reviewed"),
                      title: { $0.path }, subtitle: { "\($0.category) · Line \($0.line)" + ($0.numberChange == nil ? "" : " · Numbers") }) { item in
                ChangeDetail(model: model, change: item)
            }
        }
    }
}

private struct ChangeDetail: View {
    @ObservedObject var model: ManuscriptSession
    let change: SourceChange
    var historical = false
    @ViewState private var images = [Int:NSImage]()
    @ViewState private var mathError = false
    @ViewState private var sources = ["",""]
    @ViewState private var previewError = ""

    private func load() {
        for (i, hash) in [change.oldHash,change.newHash].enumerated() {
            guard let hash else { continue }
            if change.wholeFile {
                do {
                    let data = try model.history.data(hash)
                    if ManuscriptHistory.isText(change.path) {
                        sources[i] = String(data: data, encoding: .utf8) ?? L("Non-UTF-8 file")
                    } else {
                        images[i] = NSImage(data: data)
                        if images[i] == nil { sources[i] = "\(data.count) bytes" }
                    }
                } catch { previewError = error.localizedDescription }
            } else {
                sources[i] = i == 0 ? change.original : change.edited
            }
        }
    }

    private func renderMath() {
        for i in 0...1 {
            let source = sources[i]
            guard let token = source.range(of: #"\$|\\\[|\\\(|\\begin\{"#, options: .regularExpression),
                  let span = LaTeXIntelligence.shared.findMathSpan(in: source, at: NSRange(token, in: source).location + 1)
            else { mathError = true; continue }
            EquationPreviewService.shared.renderPreview(for: span, customMacros: "", isDarkTheme: false) { result in
                switch result {
                case .success(let image): images[i] = image
                case .failure: mathError = true
                }
            }
        }
    }

    private func highlighted(_ side: Int) -> AttributedString {
        let source = sources[side]
        guard !change.wholeFile, sources.allSatisfy({ $0.utf8.count < 6000 }) else {
            return AttributedString(String(source.prefix(30000)))
        }
        func tokens(_ s: String) -> [String] {
            let re = try! NSRegularExpression(pattern: #"\s+|[\p{L}\p{N}_]+|[^\s]"#)
            return re.matches(in: s, range: NSRange(location: 0, length: s.utf16.count)).map { (s as NSString).substring(with: $0.range) }
        }
        let parts = tokens(source)
        let changed = Set(parts.difference(from: tokens(sources[1-side])).insertions.compactMap { op -> Int? in
            if case .insert(let index, _, _) = op { return index }
            return nil
        })
        var text = AttributedString()
        for (index, part) in parts.enumerated() {
            var run = AttributedString(part)
            if changed.contains(index) { run.backgroundColor = (side == 0 ? Color.red : Color.green).opacity(0.22) }
            text.append(run)
        }
        return text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(change.path).font(.heading).lineLimit(2)
            if let numbers = change.numberChange {
                Label(numbers, systemImage: "number").font(.system(.body, design: .monospaced)).foregroundStyle(.orange)
            }
            if !previewError.isEmpty { Text(previewError) }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(change.cells.enumerated()), id: \.offset) { _, cell in Text(cell).textSelection(.enabled) }
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(0...1, id: \.self) { i in
                            VStack(alignment: .leading, spacing: 12) {
                                Text(i == 0 ? (historical ? L("Historical") : L("Reviewed")) + " · \(change.originalLine)" : "On disk · \(change.line)").font(.headline)
                                if let image = images[i] { Image(nsImage: image).resizable().scaledToFit().background(Color.white) }
                                if !sources[i].isEmpty {
                                    Text(highlighted(i)).font(.manuscript).lineSpacing(4).textSelection(.enabled)
                                    if sources[i].count > 30000 { Text(L("Preview limited to 30,000 characters.")).font(.caption) }
                                } else if images[i] == nil { Text("—").foregroundStyle(.secondary) }
                            }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
                                .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))
                        }
                    }
                    if change.category == L("Equation") {
                        Button(L("Render first equation on each side")) { renderMath() }
                        if mathError { Text(L("Use PDF comparison for partial equations or custom macros.")).font(.caption) }
                    }
                }
            }
            HStack {
                Button(L("Locate")) { model.locate(change.path, change.line, sync: change.path.hasSuffix(".tex")) }
                    .disabled(change.newHash == nil)
                Spacer()
                if historical {
                    Button(L("Restore this change…")) { model.reject(change, historical: true) }
                } else {
                    Button(change.oldHash == nil ? L("Move to Trash…") : L("Reject…")) { model.reject(change) }
                    Button(L("Accept")) { model.accept(change) }.buttonStyle(.borderedProminent)
                }
            }
        }.padding(18).onAppear(perform: load)
    }
}

private func versionTitle(_ v: ManuscriptVersion) -> String {
    v.date.formatted(date: .abbreviated, time: .standard) + " · " + v.title
}

private struct HistoryView: View {
    @ObservedObject var model: ManuscriptSession
    var body: some View {
        SplitList(rows: model.versions, empty: L("No saved versions"), title: { ($0.milestone ? "★  " : "") + $0.title },
                  subtitle: { $0.date.formatted(date: .abbreviated, time: .standard) + " · \($0.files.count) files" }) { revision in
            VersionDetail(model: model, version: revision)
        }
    }
}

private struct VersionDetail: View {
    @ObservedObject var model: ManuscriptSession
    let version: ManuscriptVersion
    @ViewState private var showEdits = false
    @ViewState private var selection: String?
    @ViewState private var bytes: Data?
    @ViewState private var error = ""
    private var path: String { selection ?? (version.pdf != nil ? version.output : version.main) ?? version.files.keys.sorted().first ?? "" }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(version.title).font(.heading)
            Text("\(version.engine) · \(version.main ?? "No main file") · \(version.build ? "Build inputs and output" : "Saved files on disk")")
                .foregroundStyle(.secondary)
            Picker(L("File"), selection: Binding(get: { path }, set: { selection = $0 })) {
                ForEach(version.files.keys.sorted(), id: \.self) { Text($0).tag($0) }
            }
            Group {
                if let bytes {
                    FilePreview(bytes: bytes, path: path)
                } else { Text(error) }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack {
                if ManuscriptHistory.isText(path), version.files[path] != model.current?.files[path], model.current?.files[path] != nil {
                    Button(L("Compare with disk…")) { showEdits = true }
                }
                Button(L("Restore file…")) { model.restore(version, paths: [path]) }
                    .disabled(version.files[path] == nil || version.files[path] == model.current?.files[path])
                Spacer()
                Button(L("Restore inputs…")) { model.restore(version, paths: version.inputs.keys.sorted()) }
            }
        }.padding(18).sheet(isPresented: $showEdits) {
            HistoryDiff(model: model, version: version, path: path)
        }.task(id: path) {
            bytes = nil
            guard let hash = version.files[path] else { error = L("Select a saved file."); return }
            do { bytes = try model.history.data(hash) } catch { self.error = error.localizedDescription }
        }
    }
}

private struct FilePreview: View {
    let bytes: Data
    let path: String
    var body: some View {
        if path.lowercased().hasSuffix(".pdf"), let doc = PDFDocument(data: bytes) {
            HistoryPDF(document: doc).id(path)
        } else if ManuscriptHistory.isText(path), let text = String(data: bytes, encoding: .utf8) {
            ScrollView { Text(text).textSelection(.enabled).font(.manuscript).frame(maxWidth: .infinity, alignment: .leading) }
        } else if let image = NSImage(data: bytes) {
            Image(nsImage: image).resizable().scaledToFit()
        } else { Text("No preview · \(bytes.count) bytes") }
    }
}

private struct HistoryPDF: View {
    let document: PDFDocument
    @ViewState private var page = 1
    var body: some View {
        VStack {
            PageView(document: document, page: page)
            Stepper("Page \(page) of \(document.pageCount)", value: $page, in: 1...max(1,document.pageCount))
        }
    }
}

private struct PageView: NSViewRepresentable {
    let document: PDFDocument
    let page: Int
    func makeNSView(context: Context) -> PDFView {
        let pdf = PDFView()
        pdf.displayMode = .singlePage
        pdf.autoScales = true
        return pdf
    }
    func updateNSView(_ view: PDFView, context: Context) {
        if view.document !== document { view.document = document }
        if page <= document.pageCount, let p = document.page(at: page-1) { view.go(to: p) }
    }
}

private struct ComparisonView: View {
    @ObservedObject var model: ManuscriptSession
    @ViewState private var first = ""
    @ViewState private var second = ""
    @ViewState private var page = 1
    private var copies: [ManuscriptVersion] {
        var hashes = Set<String>()
        return model.versions.filter { item in
            guard let hash = item.pdf, item.main == model.current?.main else { return false }
            return hashes.insert(hash).inserted
        }
    }
    var body: some View {
        VStack(spacing: 14) {
            if copies.count < 2 {
                ContentUnavailableView(L("Two PDF versions needed"), systemImage: "doc.on.doc",
                                       description: Text(L("Build the same manuscript after a visible edit to compare pages.")))
            } else {
                HStack {
                    ForEach(0...1, id: \.self) { i in
                        Picker(i == 0 ? L("Earlier") : L("Later version"), selection: i == 0 ? $first : $second) {
                            ForEach(copies) { version in Text(versionTitle(version)).tag(version.pdf ?? "") }
                        }.frame(maxWidth: .infinity)
                    }
                }
                if model.comparing { ProgressView(L("Comparing pages…")).frame(maxHeight: .infinity) }
                else if let (a,b,changes) = model.comparison {
                    let limit = max(a.pageCount,b.pageCount)
                    HStack {
                        if changes.isEmpty { Text(L("No visible changes detected")) }
                        else {
                            Menu("\(changes.count) changed pages") {
                                ForEach(changes, id: \.self) { n in Button("Page \(n)") { page = n } }
                            }.fixedSize()
                            Button(L("Next change")) { page = changes.first(where: { $0 > page }) ?? changes[0] }
                        }
                        Spacer()
                        Stepper("Page \(page) of \(limit)", value: $page, in: 1...max(1,limit))
                    }
                    HStack {
                        ForEach([a,b].indices, id: \.self) { i in
                            let doc = [a,b][i]
                            if page <= doc.pageCount { PageView(document: doc, page: page).frame(maxWidth: .infinity) }
                            else { Text(L("Page absent")).frame(maxWidth: .infinity) }
                        }
                    }
                } else { Text(model.pdfError).frame(maxHeight: .infinity) }
            }
        }.padding(16)
        .onChange(of: copies.map(\.id), initial: true) {
            guard copies.count > 1 else { return }
            first = copies[1].pdf ?? ""
            second = copies[0].pdf ?? ""
        }.onChange(of: [first,second]) {
            if !first.isEmpty && !second.isEmpty { page = 1; model.compare(first, second) }
        }.onChange(of: model.comparison?.2) { page = model.comparison?.2.first ?? 1 }
    }
}

private struct Locations: View {
    @ObservedObject var model: ManuscriptSession
    let places: [SourceLocation]
    var body: some View {
        ForEach(places) { place in
            VStack(alignment: .leading, spacing: 6) {
                Button("\(place.path) · Line \(place.line)") { model.locate(place.path, place.line) }.buttonStyle(.link)
                Text(place.context).font(.manuscript).textSelection(.enabled).lineSpacing(4)
                Divider()
            }.padding(.vertical, 4)
        }
    }
}

private struct ReferencesView: View {
    @ObservedObject var model: ManuscriptSession
    @ViewState private var query = ""
    @ViewState private var filter = "All"
    @ViewState private var showImport = false
    private var refs: [PaperReference] { model.inspector?.references ?? [] }
    private var matches: [PaperReference] {
        refs.filter { item in
            let fits = filter == "All" || (filter == "Cited" && !item.uses.isEmpty) ||
                (filter == "Duplicates" && item.flags.contains { $0.hasPrefix("Duplicate") || $0.hasPrefix("Same DOI") }) ||
                item.flags.contains(filter)
            return fits && (query.isEmpty || [item.key,item.title,item.author,item.year,item.doi,item.venue].contains { $0.localizedCaseInsensitiveContains(query) })
        }
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                TextField(L("Search") + " (\(refs.count))", text: $query).textFieldStyle(.roundedBorder)
                Picker(L("Show"), selection: $filter) {
                    ForEach(["All","Cited","Unused","Missing","Duplicates","Incomplete"], id:\.self) { Text(L($0)).tag($0) }
                }.labelsHidden().frame(width: 145)
                Button(L("Import DOI…")) { showImport = true }
            }.padding(14)
            Divider()
            SplitList(rows: matches, empty: L("No matching references"), title: { $0.key },
                      subtitle: { "\($0.uses.count) uses · " + ($0.flags.isEmpty ? $0.title : $0.flags.joined(separator: " · ")) }) { item in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(item.title.isEmpty ? item.key : item.title).font(.heading).textSelection(.enabled)
                        Text([item.author,item.venue,item.year,item.doi].filter { !$0.isEmpty }.joined(separator: " · ")).textSelection(.enabled)
                        if !item.flags.isEmpty { Text(item.flags.joined(separator: " · ")).foregroundStyle(.orange) }
                        HStack {
                            Button(L("Copy citation")) {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString("\\cite{\(item.key)}", forType: .string)
                            }
                            Button(L("Rename key…")) { model.rename(item) }.disabled(item.definitions.count != 1)
                        }
                        Text(L("Definitions")).font(.headline)
                        Locations(model: model, places: item.definitions)
                        Text("Citation contexts (\(item.uses.count))").font(.headline)
                        Locations(model: model, places: item.uses)
                    }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }.sheet(isPresented: $showImport) { DOIImport(model: model) }
    }
}

private struct DOIImport: View {
    @ObservedObject var model: ManuscriptSession
    @Environment(\.dismiss) private var dismiss
    @ViewState private var input = ""
    @ViewState private var bib = ""
    @ViewState private var entry = ""
    @ViewState private var error = ""
    @ViewState private var loading = false
    private var options: [String] { model.current?.files.keys.filter { $0.lowercased().hasSuffix(".bib") }.sorted() ?? [] }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("Import a reference")).font(.heading)
            Text(L("Lookup sends only the DOI to Crossref. You can also paste a BibTeX entry below.")).foregroundStyle(.secondary)
            HStack {
                TextField("10.…", text: $input)
                Button(loading ? L("Looking up…") : L("Look up DOI")) {
                    Task { await lookup() }
                }.disabled(loading || input.isEmpty)
            }
            TextEditor(text: $entry).font(.system(.body, design: .monospaced)).frame(height: 190)
            if options.isEmpty { Text(L("Add a .bib file to this project first.")) }
            else { Picker(L("Append to"), selection: $bib) { ForEach(options, id:\.self) { Text($0) } } }
            if !error.isEmpty { Text(error).foregroundStyle(.orange) }
            HStack {
                Spacer()
                Button(L("Cancel")) { dismiss() }
                Button(L("Add reference")) {
                    do { try model.addEntry(entry, to: bib); dismiss() }
                    catch { self.error = error.localizedDescription }
                }.disabled(bib.isEmpty || entry.isEmpty || loading)
            }
        }.padding(22).frame(width: 570).onAppear { bib = options.first ?? "" }
    }
    @MainActor private func lookup() async {
        let doi = input.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "https://doi.org/", with: "")
        guard doi.range(of: #"^10\.\d{4,9}/[^\s]+$"#, options: .regularExpression) != nil,
              let escaped = doi.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
              let url = URL(string: "https://api.crossref.org/works/\(escaped)/transform/application/x-bibtex")
        else { error = L("Enter a valid DOI."); return }
        loading = true
        error = ""
        defer { loading = false }
        do {
            let (data,response) = try await URLSession.shared.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200, let body = String(data: data, encoding: .utf8),
                  body.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("@") else {
                throw ManuscriptError("Crossref did not return a BibTeX entry.")
            }
            entry = body
        } catch { self.error = error.localizedDescription }
    }
}

private struct InspectorView: View {
    @ObservedObject var model: ManuscriptSession
    @ViewState private var mode = 0
    @ViewState private var pages = [InspectionItem]()
    @ViewState private var pdfStatus = ""
    private var numeric: Bool { mode == 1 }
    @ViewState private var query = ""
    private var items: [InspectionItem] {
        let rows = mode == 2 ? pages : (numeric ? model.inspector?.numbers : model.inspector?.issues)
        return (rows ?? []).filter { query.isEmpty || ($0.group + " " + $0.title).localizedCaseInsensitiveContains(query) }
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker(L("Checks"), selection: $mode) {
                    Text(L("Checks") + " (\(model.inspector?.issues.count ?? 0))").tag(0)
                    Text(L("Numbers") + " (\(model.inspector?.numbers.count ?? 0))").tag(1)
                    Text("PDF").tag(2)
                }.pickerStyle(.segmented).labelsHidden().frame(width: 320)
                TextField(L("Filter findings"), text: $query).textFieldStyle(.roundedBorder)
            }.padding(14)
            Divider()
            SplitList(rows: items, empty: mode == 2 ? pdfStatus : (numeric ? L("No recognized metrics or sample counts") : L("No matching issues")),
                      title: { $0.title }, subtitle: { $0.group == "PDF" ? L("Page resources") : $0.group + " · \($0.places.count) locations" }) { item in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(item.title).font(.heading).textSelection(.enabled)
                        Text(mode == 2 ? L("From the saved PDF. Pixel dimensions describe image resources, not their printed size.") : numeric ? L("Check that these values refer to the same experiment, metric and split before comparing them.") :
                                item.group == "Layout" ? L("From the last build log. Recompile to check the current layout.") :
                                L("Project-wide scan of saved sources. Check macros and inactive files before editing."))
                            .foregroundStyle(.secondary)
                        Locations(model: model, places: item.places)
                    }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }.onChange(of: mode) { query = "" }
        .task(id: mode == 2 ? model.current?.pdf : nil) {
            guard mode == 2 else { return }
            pages = []
            guard let hash = model.current?.pdf else { pdfStatus = L("Compile the manuscript first"); return }
            pdfStatus = L("Inspecting PDF resources…")
            let archive = model.history
            do {
                let result = try await Task.detached { try PDFInspection.pages(archive.data(hash)) }.value
                if !Task.isCancelled { pages = result; pdfStatus = L("No matching pages") }
            } catch { pdfStatus = error.localizedDescription }
        }
    }
}

private struct HistoryDiff: View {
    @ObservedObject var model: ManuscriptSession
    let version: ManuscriptVersion
    let path: String
    @Environment(\.dismiss) private var dismiss
    @ViewState private var edits: [SourceChange]?
    @ViewState private var problem = ""

    var body: some View {
        VStack {
            HStack {
                Text(versionTitle(version)).font(.heading)
                Spacer()
                Button(L("Done")) { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding(12)
            Divider()
            if let edits {
                SplitList(rows: edits, empty: L("This file matches the historical version"),
                          title: { "Line \($0.line) · \($0.category)" },
                          subtitle: { String($0.edited.prefix(60)) }) { item in
                    ChangeDetail(model: model, change: item, historical: true)
                }
            } else if !problem.isEmpty { Text(problem) }
            else { ProgressView().frame(maxHeight: .infinity) }
            if !model.message.isEmpty { Text(model.message).foregroundStyle(.orange).padding() }
        }.frame(width: 810, height: 495)
        .task(id: model.current?.id) {
            guard let current = model.current else { return }
            edits = nil
            do {
                let archive = model.history, version = version, path = path
                let result = try await Task.detached {
                    try SourceChange.compare(version, current, history: archive, only: path)
                }.value
                if !Task.isCancelled { edits = result }
            } catch { problem = error.localizedDescription }
        }
    }
}
