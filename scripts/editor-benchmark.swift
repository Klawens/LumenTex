// Standalone AppKit benchmark. Uses a new temporary project and isolated runner preferences.
import AppKit
import LumenTexCore

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let root = FileManager.default.temporaryDirectory.appendingPathComponent("LumenBench-\(UUID())")
try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
defer { try? FileManager.default.removeItem(at:root) }
let file = root.appendingPathComponent("study.tex")
let section = "\\section{Measurements}\n" +
    String(repeating:"The measurements are consistent across the visible region of the sensor.\n",count:49)
let source = String(repeating:section,count:100)
try source.write(to:file,atomically:true,encoding:.utf8)
let window = MainWindowController()
AppSettings.shared.spellCheckEnabled = false
AppSettings.shared.compileOnSave = false
window.window?.setContentSize(NSSize(width:1200,height:700))
window.openProjectFolder(root)
window.window?.orderFrontRegardless()
let editor = window.editorVC.textView!
let end = source.utf16.count
editor.setSelectedRange(NSRange(location:end,length:0))
RunLoop.main.run(until:Date().addingTimeInterval(0.6))
var insertion = [Double](), movement = [Double]()
for i in 0..<65 {
    let start = DispatchTime.now().uptimeNanoseconds
    editor.insertText("a", replacementRange:NSRange(location:NSNotFound,length:0))
    let finish = DispatchTime.now().uptimeNanoseconds
    if i >= 5 { insertion.append(Double(finish-start)/1e6) }
}
precondition(editor.string == source + String(repeating:"a",count:65))
RunLoop.main.run(until:Date().addingTimeInterval(0.6))
for i in 0..<65 {
    let start = DispatchTime.now().uptimeNanoseconds
    editor.setSelectedRange(NSRange(location:end+64-i,length:0))
    let finish = DispatchTime.now().uptimeNanoseconds
    if i >= 5 { movement.append(Double(finish-start)/1e6) }
}
for (label, times) in [("insert",insertion),("cursor movement",movement)] {
    let sorted = times.sorted()
    print(label, String(format:"median %.4f ms, p95 %.4f ms",(sorted[29]+sorted[30])/2,sorted[56]))
}
window.window?.orderOut(nil)
