import AppKit
import SwiftUI
import LumenTexCore

@MainActor
final class ProjectSearchPreview: ObservableObject {
    struct Hit: Identifiable {
        let id: Int
        let row: Int
        let range: NSRange
        let replacement: String
    }
    struct Group: Identifiable {
        let id: Int
        let name: String
        let text: NSString
        let hits: [Hit]
    }

    let groups: [Group]
    let count: Int
    @Published var selected: Set<Int>
    private(set) var destination: (URL, NSRange)?
    private let files: [SourceSearch.File]
    private let panel = NSAlert()

    init(_ files: [SourceSearch.File], root: URL) {
        self.files = files
        var serial = 0
        groups = files.enumerated().map { index, file in
            let lines = SourceLineIndex(file.original)
            let hits = file.edits.map { range, value in
                defer { serial += 1 }
                return Hit(id: serial, row: lines.row(at: range.location) + 1, range: range, replacement: value)
            }
            let name = file.url.pathComponents.dropFirst(root.standardizedFileURL.pathComponents.count).joined(separator: "/")
            return Group(id: index, name: name.isEmpty ? file.url.lastPathComponent : name,
                         text: file.original as NSString, hits: hits)
        }
        count = serial
        selected = Set(0..<serial)
    }

    func locate(_ hit: Hit, in group: Group) {
        destination = (files[group.id].url, hit.range)
        NSApp.stopModal(withCode: .cancel)
    }

    func review() -> Bool {
        panel.icon = NSImage(systemSymbolName: "doc.text.magnifyingglass", accessibilityDescription: nil)
        panel.messageText = L("Project · %@ matches in %@ files", String(count), String(groups.count))
        panel.informativeText = L("Only checked matches will change. Save All writes the changes to disk.")
        let view = NSHostingView(rootView: ProjectSearchList(model: self))
        view.frame.size = CGSize(width: 596, height: 370)
        panel.accessoryView = view
        panel.addButton(withTitle: L("Cancel"))
        panel.addButton(withTitle: L("Replace selected"))
        return panel.runModal() == .alertSecondButtonReturn && !selected.isEmpty
    }
}

private struct ProjectSearchList: View {
    @ObservedObject var model: ProjectSearchPreview

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Toggle(L("Select all"), isOn: Binding(
                    get: { model.selected.count == model.count },
                    set: { model.selected = $0 ? Set(0..<model.count) : [] }))
                Spacer()
                Text("\(model.selected.count) / \(model.count)").monospacedDigit()
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 9) {
                    ForEach(model.groups) { group in
                        HStack {
                            Toggle(isOn: Binding(
                                get: { group.hits.allSatisfy { model.selected.contains($0.id) } },
                                set: { on in
                                    if on { model.selected.formUnion(group.hits.map(\.id)) }
                                    else { model.selected.subtract(group.hits.map(\.id)) }
                                })) {
                                Text(verbatim: group.name).bold().lineLimit(1).truncationMode(.middle)
                            }
                            Spacer()
                            Text("\(group.hits.count)").foregroundStyle(.secondary)
                        }.padding(.top, 6)
                        ForEach(group.hits) { hit in
                            HStack(alignment: .firstTextBaseline, spacing: 9) {
                                Toggle("", isOn: Binding(
                                    get: { model.selected.contains(hit.id) },
                                    set: { on in
                                        if on { model.selected.insert(hit.id) }
                                        else { model.selected.remove(hit.id) }
                                    })).labelsHidden()
                                Button("L\(hit.row)") { model.locate(hit, in: group) }.buttonStyle(.link)
                                preview(hit, group.text).font(.system(.body, design: .monospaced))
                                    .fixedSize(horizontal: false, vertical: true)
                            }.padding(.leading, 18)
                        }
                        Divider()
                    }
                }.padding(8)
            }.background(.background)
        }.toggleStyle(.checkbox).frame(width: 596, height: 370)
    }

    private func preview(_ hit: ProjectSearchPreview.Hit, _ text: NSString) -> Text {
        let start = hit.range.location, end = NSMaxRange(hit.range)
        let left = max(0, start - 22), right = min(text.length, end + 26)
        func slice(_ a: Int, _ b: Int) -> String {
            text.substring(with: NSRange(location: a, length: b-a)).replacingOccurrences(of: "\n", with: "↵")
        }
        let before = start == end ? "│" : slice(start, end)
        let after = hit.replacement.isEmpty ? "∅" : hit.replacement
        var line = AttributedString(slice(left, start))
        var old = AttributedString(before)
        old.foregroundColor = .red
        var new = AttributedString(after)
        new.foregroundColor = .green
        line += old
        line += AttributedString(" → ")
        line += new
        line += AttributedString(slice(end, right))
        return Text(line)
    }
}
