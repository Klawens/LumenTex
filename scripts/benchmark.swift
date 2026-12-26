// Run against a release LumenTexCore build. See docs/performance.md.
import Foundation
import LumenTexCore

let section = (0..<100).map { n in
    switch n {
    case 0: return "\\section{Measurements}\n"
    case 15: return "\\begin{equation}\n"
    case 16: return "f(x) = ax + b\n"
    case 17: return "\\end{equation}\n"
    case 35: return "\\subsection{Details}\n"
    case 60: return "See Fig.~\\ref{fig:sample} and \\cite{example} for more details.\n"
    default: return "The measurements are consistent across the visible region of the sensor.\n"
    }
}.joined()
let source = String(repeating:section,count:50)
let offset = source.utf16.count - 24
let after = (source as NSString).replacingCharacters(in:NSRange(location:offset,length:1),with:"X")
let intel = LaTeXIntelligence.shared
var checksum = 0
func measure(_ label:String, _ batch:Int = 1, _ operation: () -> Int) {
    var values = [Double]()
    for sample in 0..<13 {
        let start = DispatchTime.now().uptimeNanoseconds
        for _ in 0..<batch { checksum &+= operation() }
        let end = DispatchTime.now().uptimeNanoseconds
        if sample >= 2 { values.append(Double(end - start)/Double(batch)/1e6) }
    }
    print(label, String(format:"%.5f ms",values.sorted()[5]))
}
print("UTF-16 units:",source.utf16.count)
measure("outline") { ProjectScanner.extractOutline(from:source).count }
measure("folds") { intel.detectFoldRegions(in:source).count }
measure("cursor",20) { intel.findMatchingBracketOrEnvironment(in:source,at:offset)?.openRange.location ?? 0 }
measure("completion",20) { intel.completions(in:source,at:offset,bibEntries:[],labels:[],figurePaths:[],texPaths:[])?.items.count ?? 0 }
measure("highlight range") { SyntaxHighlighter.affectedRange(previous:source,current:after).length }
measure("word count") { LaTeXWordCounter.countWords(in:source) }
print("checksum",checksum)
