import AppKit
import LumenTexCore

public final class AutocompletePopupController: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    private let panel: NSPanel
    private let scrollView = NSScrollView()
    private let tableView = NSTableView()

    public private(set) var items: [CompletionItem] = []
    public private(set) var replaceRange: NSRange = NSRange(location: 0, length: 0)
    public var onSelect: ((CompletionItem, NSRange) -> Void)?

    public var isVisible: Bool { panel.isVisible }

    public override init() {
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 390, height: 210),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = true
        super.init()
        setupUI()
    }

    private func setupUI() {
        let effect = NSVisualEffectView(frame: panel.contentView!.bounds)
        effect.autoresizingMask = [.width, .height]
        effect.material = .popover
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 8
        effect.layer?.masksToBounds = true
        effect.layer?.borderWidth = 0.75
        effect.layer?.borderColor = NSColor.separatorColor.cgColor

        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("item"))
        col.width = 374
        tableView.addTableColumn(col)
        tableView.headerView = nil
        tableView.rowHeight = 26
        tableView.backgroundColor = .clear
        tableView.selectionHighlightStyle = .regular
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.action = #selector(handleRowClick)

        scrollView.documentView = tableView
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        effect.addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: effect.topAnchor, constant: 4),
            scrollView.bottomAnchor.constraint(equalTo: effect.bottomAnchor, constant: -4),
            scrollView.leadingAnchor.constraint(equalTo: effect.leadingAnchor, constant: 4),
            scrollView.trailingAnchor.constraint(equalTo: effect.trailingAnchor, constant: -4)
        ])

        panel.contentView = effect
    }

    public func show(
        items: [CompletionItem],
        replaceRange: NSRange,
        atScreenRect caretScreenRect: NSRect,
        parentWindow: NSWindow
    ) {
        guard !items.isEmpty else {
            dismiss()
            return
        }
        self.items = items
        self.replaceRange = replaceRange
        tableView.reloadData()
        tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        tableView.scrollRowToVisible(0)

        let visibleRows = min(items.count, 8)
        let height = CGFloat(visibleRows) * 26 + 10
        let width: CGFloat = 390

        var origin = NSPoint(x: caretScreenRect.minX, y: caretScreenRect.minY - height - 4)
        if let screen = parentWindow.screen?.visibleFrame {
            if origin.y < screen.minY + 12 {
                origin.y = caretScreenRect.maxY + 4
            }
            if origin.x + width > screen.maxX - 12 {
                origin.x = screen.maxX - width - 12
            }
            if origin.x < screen.minX + 12 {
                origin.x = screen.minX + 12
            }
        }

        panel.setFrame(NSRect(origin: origin, size: NSSize(width: width, height: height)), display: true)
        if panel.parent !== parentWindow {
            parentWindow.addChildWindow(panel, ordered: .above)
        }
        panel.orderFront(nil)
    }

    public func dismiss() {
        guard panel.isVisible else { return }
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
    }

    public func moveSelection(delta: Int) -> Bool {
        guard isVisible, !items.isEmpty else { return false }
        let cur = tableView.selectedRow >= 0 ? tableView.selectedRow : 0
        let next = (cur + delta + items.count) % items.count
        tableView.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
        tableView.scrollRowToVisible(next)
        return true
    }

    public func commitSelected() -> Bool {
        guard isVisible, !items.isEmpty else { return false }
        let row = tableView.selectedRow >= 0 ? tableView.selectedRow : 0
        guard items.indices.contains(row) else { return false }
        let chosen = items[row]
        let range = replaceRange
        dismiss()
        onSelect?(chosen, range)
        return true
    }

    @objc private func handleRowClick() {
        _ = commitSelected()
    }

    // MARK: - NSTableViewDataSource & Delegate

    public func numberOfRows(in tableView: NSTableView) -> Int {
        items.count
    }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard items.indices.contains(row) else { return nil }
        let item = items[row]

        let cell = NSView()
        let badge = NSTextField(labelWithString: badgeText(for: item.kind))
        badge.font = NSFont.monospacedSystemFont(ofSize: 9.5, weight: .bold)
        badge.alignment = .center
        badge.wantsLayer = true
        badge.layer?.cornerRadius = 3
        let tint = badgeColor(for: item.kind)
        badge.textColor = tint
        badge.layer?.backgroundColor = tint.withAlphaComponent(0.14).cgColor
        badge.translatesAutoresizingMaskIntoConstraints = false

        let title = NSTextField(labelWithString: item.title)
        title.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold)
        title.textColor = .labelColor
        title.lineBreakMode = .byTruncatingTail
        title.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)

        let detail = NSTextField(labelWithString: item.detail)
        detail.font = NSFont.systemFont(ofSize: 11)
        detail.textColor = .secondaryLabelColor
        detail.lineBreakMode = .byTruncatingTail
        detail.setContentHuggingPriority(.defaultLow, for: .horizontal)
        detail.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let rowStack = NSStackView(views: [badge, title, detail])
        rowStack.orientation = .horizontal
        rowStack.alignment = .centerY
        rowStack.spacing = 7
        rowStack.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(rowStack)

        NSLayoutConstraint.activate([
            badge.widthAnchor.constraint(equalToConstant: 32),
            badge.heightAnchor.constraint(equalToConstant: 16),
            rowStack.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 6),
            rowStack.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6),
            rowStack.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
        ])
        return cell
    }

    private func badgeText(for kind: CompletionItem.Kind) -> String {
        switch kind {
        case .command: return "cmd"
        case .environment: return "env"
        case .citation: return "bib"
        case .label: return "ref"
        case .file: return "file"
        }
    }

    private func badgeColor(for kind: CompletionItem.Kind) -> NSColor {
        switch kind {
        case .command: return .systemBlue
        case .environment: return .systemPurple
        case .citation: return .systemOrange
        case .label: return .systemTeal
        case .file: return .systemGreen
        }
    }
}
