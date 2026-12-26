import AppKit
import LumenTexCore

extension NSView {
    // Only visit fixed interface controls. Exclude document, tab, log and table contents.
    func refreshLabels(from old: InterfaceLanguage) {
        if let tip = toolTip { toolTip = old.translatedLabel(tip) }
        needsDisplay = true
        if let field = self as? NSTextField {
            if let hint = field.placeholderString { field.placeholderString = old.translatedLabel(hint) }
            if !field.isEditable { field.stringValue = old.translatedLabel(field.stringValue) }
            return
        }
        if let table = self as? NSTableView {
            for col in table.tableColumns { col.title = old.translatedLabel(col.title) }
            table.reloadData()
            return
        }
        if self is NSTextView || self is NSPopUpButton { return }
        if let button = self as? NSButton {
            let newTitle = old.translatedLabel(button.title)
            if newTitle != button.title { button.title = newTitle }
            return
        }
        if let control = self as? NSSegmentedControl {
            for i in 0..<control.segmentCount {
                if let label = control.label(forSegment: i) { control.setLabel(old.translatedLabel(label), forSegment: i) }
            }
        }
        for child in subviews { child.refreshLabels(from: old) }
    }
}
