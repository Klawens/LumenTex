import Foundation
import AppKit
import PDFKit
import ImageIO

public struct ReferenceHit: Equatable {
    public let key: String
    public let range: NSRange
}

public struct ReferencePreview {
    public enum Content {
        case figure(URL)
        case table(String)
        case equation(String)
        case source
    }
    public let content: Content
    public let location: String
    public let excerpt: String
    public let macros: String

    private static let reference = try! NSRegularExpression(pattern:
        #"\\(?:ref|eqref|autoref|[cC]ref|[vV]ref|pageref)\*?[ \t]*\{([^{}\r\n]+)\}"#)
    private static let directive = try! NSRegularExpression(pattern:
        #"\\(label|input|include|subfile|begin|end)\s*\{([^{}]+)\}"#)
    private static let graphic = try! NSRegularExpression(pattern:
        #"\\includegraphics\*?\s*(?:\[[^\]]*\]\s*)*\{([^{}]+)\}"#)
    private static let table = try! NSRegularExpression(pattern:
        #"(?s)\\begin\{(tabular\*?|tabularx)\}.*?\\end\{\1\}"#)
    private static let labels = try! NSRegularExpression(pattern: #"\\label\s*\{[^{}]+\}"#)

    public static func hit(in source: String, at offset: Int) -> ReferenceHit? {
        let ns = source as NSString
        guard offset >= 0, offset <= ns.length else { return nil }
        let line = ns.lineRange(for: NSRange(location: offset, length: 0))
        let text = ns.substring(with: line)
        let point = offset - line.location
        for m in reference.matches(in: text, range: NSRange(location:0,length:line.length))
            where m.range.location <= point && point <= NSMaxRange(m.range) {
            if TeXStructure.escaped(ns,at:line.location+m.range.location) ||
                (ManuscriptInspector.masked(text) as NSString).character(at:m.range.location) != 92 { return nil }
            let parts = (text as NSString).substring(with:m.range(at:1)).components(separatedBy:",")
            var boundary = m.range(at:1).location
            for (index,part) in parts.enumerated() {
                boundary += part.utf16.count
                if point <= boundary || index == parts.count-1 {
                    let key = part.trimmingCharacters(in:.whitespaces)
                    guard !key.isEmpty, !key.contains("\\") else { return nil }
                    return ReferenceHit(key:key,range:NSRange(location:line.location+m.range.location,length:m.range.length))
                }
                boundary += 1
            }
        }
        return nil
    }

    /// Resolve only reachable, literal project paths. Run off the main queue.
    public static func resolve(key: String, root: URL, main: URL, active: URL, buffers: [URL:String]) throws -> Self {
        let root = root.standardizedFileURL
        let home = root.resolvingSymlinksInPath().path + "/"
        let base = main.deletingLastPathComponent().standardizedFileURL
        var visited = Set<URL>(), directories = [base]
        var matches = [(URL,String,NSRange)]()
        var macros = [String]()
        var budget = 16_000_000
        func safe(_ url: URL) -> Bool {
            url.path.hasPrefix(root.path + "/") && url.resolvingSymlinksInPath().path.hasPrefix(home)
        }
        func paths(_ name: String, bases: [URL]) -> [URL] {
            let path = name.trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"\"")))
            guard !path.isEmpty, !path.hasPrefix("/"), !path.contains("\\"), !path.contains("#") else { return [] }
            return bases.map { $0.appendingPathComponent(path).standardizedFileURL }.filter(safe)
        }
        func visit(_ file: URL) throws {
            let url = file.standardizedFileURL
            guard safe(url), visited.insert(url.resolvingSymlinksInPath()).inserted else { return }
            guard visited.count <= 256, budget > 0 else { throw ManuscriptError(L("Reference scan limit reached.")) }
            let source: String
            if let buffer = buffers[url] { source = buffer }
            else {
                guard let attrs = try? url.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey]),
                      attrs.isRegularFile == true, (attrs.fileSize ?? 0) <= budget,
                      let text = try? String(contentsOf:url,encoding:.utf8) else { return }
                source = text
            }
            budget -= source.utf8.count
            let code = ManuscriptInspector.masked(source)
            let ns = code as NSString
            if url == main || code.contains("\\label") {
                macros.append(LaTeXIntelligence.shared.extractCustomMathMacros(from: source))
            }
            for dir in ProjectMarkers.graphicsPaths(in:code) {
                directories += paths(dir,bases:[base])
            }
            for m in directive.matches(in:code,range:NSRange(location:0,length:ns.length)) {
                if TeXStructure.escaped(ns,at:m.range.location) { continue }
                let command = ns.substring(with:m.range(at:1))
                let value = ns.substring(with:m.range(at:2)).trimmingCharacters(in:.whitespacesAndNewlines)
                if command == "end", value == "document" { break }
                if command == "label", value == key { matches.append((url,code,m.range)) }
                if ["input","include","subfile"].contains(command) {
                    for sub in paths(value,bases:[base,url.deletingLastPathComponent()]) {
                        let next = sub.pathExtension.isEmpty ? sub.appendingPathExtension("tex") : sub
                        guard ["tex","ltx"].contains(next.pathExtension.lowercased()), safe(next),
                              buffers[next] != nil || FileManager.default.fileExists(atPath:next.path) else { continue }
                        try visit(next)
                        break
                    }
                }
            }
        }
        try visit(main)
        try visit(active)
        guard let (file,code,label) = matches.first else { throw ManuscriptError(L("Label not found: %@",key)) }
        guard matches.count == 1 else { throw ManuscriptError(L("Duplicate label: %@",key)) }

        let ns = code as NSString
        let line = SourceLineIndex(code).row(at:label.location)+1
        let location = "\(key)   ·   \(file.lastPathComponent)  L\(line)"
        var stack = [(String,Int)]()
        let supported = ["figure","subfigure","wrapfigure","table","subtable","tabular","tabularx",
                         "equation","align","gather","multline"]
        var block = ns.lineRange(for:label), kind = ""
        for m in directive.matches(in:code,range:NSRange(location:0,length:ns.length)) {
            if TeXStructure.escaped(ns,at:m.range.location) { continue }
            let name = ns.substring(with:m.range(at:2))
            let tag = ns.substring(with:m.range(at:1))
            if tag == "begin" { stack.append((name,m.range.location)) }
            if tag == "end", let top = stack.last, top.0 == name {
                stack.removeLast()
                let plain = name.trimmingCharacters(in:CharacterSet(charactersIn:"*"))
                if top.1 < label.location && m.range.location > label.location && supported.contains(plain) {
                    kind = plain
                    block = NSRange(location:top.1,length:NSMaxRange(m.range)-top.1)
                    break
                }
            }
        }
        let raw = ns.substring(with:block)
        let snippet = String(raw.prefix(320))
        func preview(_ content: Content) -> Self {
            Self(content:content,location:location,excerpt:snippet,macros:macros.joined(separator:"\n"))
        }
        guard block.length <= 64_000 else { return preview(.source) }
        let body = labels.stringByReplacingMatches(in:raw,range:NSRange(location:0,length:block.length),withTemplate:"")
        let all = NSRange(location:0,length:body.utf16.count)
        if kind.hasSuffix("figure"), let m = graphic.firstMatch(in:body,range:all) {
            let name = (body as NSString).substring(with:m.range(at:1))
            let types = ["pdf","png","jpg","jpeg","tif","tiff","webp","gif","bmp"]
            for p in paths(name,bases:directories+[file.deletingLastPathComponent()]) {
                let candidates = types.contains(p.pathExtension.lowercased()) ? [p] : types.map { p.appendingPathExtension($0) }
                for url in candidates where safe(url) {
                    if let attrs = try? url.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey]),
                       attrs.isRegularFile == true, (attrs.fileSize ?? 0) < 64_000_000 { return preview(.figure(url)) }
                }
            }
            throw ManuscriptError(L("Image not found in project: %@",name))
        }
        if let m = table.firstMatch(in:body,range:all) { return preview(.table((body as NSString).substring(with:m.range))) }
        if ["equation","align","gather","multline"].contains(kind) { return preview(.equation(body)) }
        return preview(.source)
    }

    public static func thumbnail(_ url: URL) -> NSImage? {
        let image: NSImage
        if url.pathExtension.lowercased() == "pdf" {
            guard let document = PDFDocument(url:url), let page = document.page(at:0) else { return nil }
            image = withExtendedLifetime(document) {
                page.thumbnail(of:NSSize(width:1000,height:600),for:.cropBox)
            }
        } else {
            guard let source = CGImageSourceCreateWithURL(url as CFURL,nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(source,0,[
                    kCGImageSourceCreateThumbnailFromImageAlways:true,
                    kCGImageSourceCreateThumbnailWithTransform:true,
                    kCGImageSourceThumbnailMaxPixelSize:1000
                  ] as CFDictionary) else { return nil }
            image = NSImage(cgImage:cg,size:NSSize(width:cg.width,height:cg.height))
        }
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let factor = min(500/size.width,260/size.height,1)
        image.size = NSSize(width:size.width*factor,height:size.height*factor)
        return image
    }
}
