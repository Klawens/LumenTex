import CoreGraphics
import Foundation

/// Describes the actual page resources. No submission-specific limits or pass/fail rules.
public enum PDFInspection {
    private static func dictionary(_ object: CGPDFDictionaryRef?, _ key: String) -> CGPDFDictionaryRef? {
        guard let object else { return nil }
        var child: CGPDFDictionaryRef?
        CGPDFDictionaryGetDictionary(object, key, &child)
        return child
    }
    private static func name(_ object: CGPDFDictionaryRef?, _ key: String) -> String {
        guard let object else { return "" }
        var value: UnsafePointer<CChar>?
        return CGPDFDictionaryGetName(object, key, &value) ? value.map { String(cString: $0) } ?? "" : ""
    }
    private static func embedded(_ font: CGPDFDictionaryRef) -> Bool {
        if name(font,"Subtype") == "Type3" { return dictionary(font,"CharProcs") != nil }
        var children: CGPDFArrayRef?, descendant: CGPDFDictionaryRef?
        if CGPDFDictionaryGetArray(font,"DescendantFonts",&children), let children {
            CGPDFArrayGetDictionary(children,0,&descendant)
        }
        guard let descriptor = dictionary(descendant ?? font,"FontDescriptor") else { return false }
        return ["FontFile","FontFile2","FontFile3"].contains { key in
            var stream: CGPDFStreamRef?
            return CGPDFDictionaryGetStream(descriptor,key,&stream)
        }
    }

    public static func pages(_ data: Data) throws -> [InspectionItem] {
        guard let source = CGDataProvider(data: data as CFData), let pdf = CGPDFDocument(source),
              !pdf.isEncrypted || pdf.isUnlocked, pdf.numberOfPages > 0 else {
            throw ManuscriptError("The saved PDF cannot be read.")
        }
        var rows = [InspectionItem]()
        for number in 1...pdf.numberOfPages {
            guard let page = pdf.page(at: number) else { continue }
            var fonts = Set<String>(), unembedded = Set<String>(), images = [String]()
            var visited = Set<CGPDFDictionaryRef>()
            func inspect(_ resources: CGPDFDictionaryRef?) {
                guard let resources, visited.insert(resources).inserted, visited.count <= 128 else { return }
                if let dict = dictionary(resources,"Font") {
                    CGPDFDictionaryApplyBlock(dict, { key, obj, _ in
                        var font: CGPDFDictionaryRef?
                        if CGPDFObjectGetValue(obj,.dictionary,&font), let font {
                            let base = name(font,"BaseFont")
                            let label = base.isEmpty ? String(cString: key) : base
                            fonts.insert(label)
                            if !embedded(font) { unembedded.insert(label) }
                        }
                        return true
                    }, nil)
                }
                if let dict = dictionary(resources,"XObject") {
                    CGPDFDictionaryApplyBlock(dict, { _, obj, _ in
                        var stream: CGPDFStreamRef?
                        guard CGPDFObjectGetValue(obj,.stream,&stream), let stream,
                              let resource = CGPDFStreamGetDictionary(stream) else { return true }
                        if name(resource,"Subtype") == "Image" {
                            var w = 0, h = 0
                            if CGPDFDictionaryGetInteger(resource,"Width",&w), CGPDFDictionaryGetInteger(resource,"Height",&h) {
                                images.append("\(w) × \(h) px")
                            }
                        } else { inspect(dictionary(resource,"Resources")) }
                        return true
                    }, nil)
                }
            }
            var node = page.dictionary
            for _ in 0..<32 {
                if let resources = dictionary(node,"Resources") { inspect(resources); break }
                node = dictionary(node,"Parent")
                if node == nil { break }
            }
            let box = page.getBoxRect(.cropBox)
            var detail = ["Page \(number) of \(pdf.numberOfPages) · \(Int(box.width.rounded())) × \(Int(box.height.rounded())) pt"]
            if looksBlank(page) { detail.append("Check for a blank page") }
            if !unembedded.isEmpty { detail.append("No embedded font file found for " + unembedded.sorted().joined(separator:", ")) }
            if !fonts.isEmpty { detail.append("Fonts · " + fonts.sorted().joined(separator:", ")) }
            if !images.isEmpty { detail.append("Raster resources · " + images.sorted().joined(separator:", ")) }
            rows.append(InspectionItem(group:"PDF", title:detail.joined(separator:"\n\n"), places:[]))
        }
        return rows
    }

    private static func looksBlank(_ page: CGPDFPage) -> Bool {
        let side = 384
        guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                                  bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0),
              let bytes = ctx.data else { return false }
        let square = CGRect(x:0,y:0,width:side,height:side)
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(square)
        ctx.concatenate(page.getDrawingTransform(.cropBox, rect: square, rotate: 0, preserveAspectRatio: true))
        ctx.drawPDFPage(page)
        return !UnsafeRawBufferPointer(start: bytes, count: side*side).contains { $0 < 248 }
    }
}
