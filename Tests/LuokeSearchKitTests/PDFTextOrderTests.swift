import Foundation
import PDFKit
import Testing
@testable import LuokeSearchKit

/// PDFs written by hand, so which font each letter is in and the order they're drawn in are the test's to choose:
/// Chinese in a CID font (Adobe-GB1, the predefined UniGB-UCS2-H CMap, no font embedded), Latin in Courier (every
/// letter 0.6 em wide, so places are easy to work out).
enum HandPDF {
    static let size = 12.0
    static func width(_ ch: Character) -> Double { size * (ch.isASCII ? 0.6 : 1.0) }

    /// One letter (or run) drawn at (x, y): Chinese in /F1, Latin in /F2, or `font` when given.
    static func show(_ text: String, x: Double, y: Double, font: String? = nil, size: Double = size,
                     mode: Int = 0) -> String {
        let cjk = text.unicodeScalars.contains { $0.value >= 0x80 }
        let operand = cjk
            ? "<" + text.utf16.map { String(format: "%04X", $0) }.joined() + ">"
            : "(" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "(", with: "\\(")
                .replacingOccurrences(of: ")", with: "\\)") + ")"
        return String(format: "%d Tr 1 0 0 1 %.2f %.2f Tm %@ %.1f Tf %@ Tj\n", mode, x, y,
                      font ?? (cjk ? "/F1" : "/F2"), size, operand)
    }

    /// Lines drawn letter by letter; every `later` letter is left as a gap and drawn afterwards at its place in
    /// /F3 (Courier-Bold): right after the letter `after` of its line, after its line, or at the page's end.
    enum Later { case none, after(Character), lineEnd, pageEnd }

    static func lines(_ lines: [String], later letter: Character = "a", _ when: Later = .none, mode: Int = 0,
                      top: Double = 780) -> String {
        var s = "", end = ""
        for (index, line) in lines.enumerated() {
            let y = top - Double(index) * 20
            var x = 50.0, waiting: [Double] = []
            func flush() -> String {
                defer { waiting = [] }
                return waiting.map { show(String(letter), x: $0, y: y, font: "/F3", mode: mode) }.joined()
            }
            for ch in line {
                if case .none = when {} else if ch == letter {
                    waiting.append(x)
                    x += width(ch)
                    continue
                }
                s += show(String(ch), x: x, y: y, mode: mode)
                x += width(ch)
                if case .after(let mark) = when, ch == mark { s += flush() }
            }
            if case .pageEnd = when { end += flush() } else { s += flush() }
        }
        return s + end
    }

    /// A one-page PDF of `content` (between BT and ET), with `picture` (gray samples, `pictureSize` square) drawn
    /// under it over the whole page when given: a scan.
    static func pdf(_ content: String, picture: [UInt8]? = nil, pictureSize: Int = 0) -> Data {
        var objects: [Data] = []
        func add(_ s: String) -> Int { objects.append(Data(s.utf8)); return objects.count }
        func add(_ d: Data) -> Int { objects.append(d); return objects.count }
        let descriptor = add("<< /Type /FontDescriptor /FontName /STSong-Light /Flags 6 /FontBBox [-25 -254 1000 880] "
                             + "/ItalicAngle 0 /Ascent 880 /Descent -120 /CapHeight 880 /StemV 93 >>")
        let cid = add("<< /Type /Font /Subtype /CIDFontType0 /BaseFont /STSong-Light /CIDSystemInfo << /Registry (Adobe) "
                      + "/Ordering (GB1) /Supplement 2 >> /DW 1000 /FontDescriptor \(descriptor) 0 R >>")
        let f1 = add("<< /Type /Font /Subtype /Type0 /BaseFont /STSong-Light-UniGB-UCS2-H /Encoding /UniGB-UCS2-H "
                     + "/DescendantFonts [\(cid) 0 R] >>")
        let f2 = add("<< /Type /Font /Subtype /Type1 /BaseFont /Courier /Encoding /WinAnsiEncoding >>")
        let f3 = add("<< /Type /Font /Subtype /Type1 /BaseFont /Courier-Bold /Encoding /WinAnsiEncoding >>")
        var xobject = "", draw = ""
        if let picture {
            var d = Data("<< /Type /XObject /Subtype /Image /Width \(pictureSize) /Height \(pictureSize) /ColorSpace "
                         .utf8)
            d += Data("/DeviceGray /BitsPerComponent 8 /Length \(picture.count) >>\nstream\n".utf8)
            d += Data(picture) + Data("\nendstream".utf8)
            xobject = "/XObject << /Im1 \(add(d)) 0 R >>"
            draw = "q 595 0 0 842 0 0 cm /Im1 Do Q\n"
        }
        let stream = Data((draw + "BT\n" + content + "ET\n").utf8)
        let contents = add(Data("<< /Length \(stream.count) >>\nstream\n".utf8) + stream + Data("\nendstream".utf8))
        let pagesID = objects.count + 2
        let page = add("<< /Type /Page /Parent \(pagesID) 0 R /MediaBox [0 0 595 842] /Resources << /Font << "
                       + "/F1 \(f1) 0 R /F2 \(f2) 0 R /F3 \(f3) 0 R >> \(xobject) >> /Contents \(contents) 0 R >>")
        _ = add("<< /Type /Pages /Kids [\(page) 0 R] /Count 1 >>")
        let catalog = add("<< /Type /Catalog /Pages \(pagesID) 0 R >>")
        var out = Data("%PDF-1.7\n".utf8)
        var offsets: [Int] = []
        for (index, object) in objects.enumerated() {
            offsets.append(out.count)
            out += Data("\(index + 1) 0 obj\n".utf8) + object + Data("\nendobj\n".utf8)
        }
        let xref = out.count
        out += Data("xref\n0 \(objects.count + 1)\n0000000000 65535 f \n".utf8)
        for offset in offsets { out += Data(String(format: "%010d 00000 n \n", offset).utf8) }
        out += Data("trailer\n<< /Size \(objects.count + 1) /Root \(catalog) 0 R >>\nstartxref\n\(xref)\n%%EOF\n".utf8)
        return out
    }

    /// The reported CV's lines (made up), long enough to be read as text (`PDFReading.minimumPageText`).
    static let cv = ["工作内容：日常Amazon，ebay打包，测量，称重等工作；",
                     "各国海外仓订单操作，出口制单审核工作（发票，箱单，申报要素，HS CODE等），",
                     "核对物流数据，账单等。深圳市跨境易通供应链管理有限公司 市场操作专员 2017-05 至 2018-06",
                     "1、物流现有的资源整合与新开发资源，行业价格体系的建立，筛选合格的物流供应商。"]
}

extension ReadsPictures {
    struct PDFTextOrderTests {
        func page(_ data: Data) throws -> PDFPage {
            try #require(PDFDocument(data: data)?.page(at: 0))
        }

        func read(_ data: Data) throws -> String {
            let scratch = try Scratch()
            let file = try scratch.write("简历.pdf", data: data)
            let reading = Reader.read(file, kind: .pdf)
            #expect(reading.outcome == .done)
            return try #require(reading.pieces.first).text
        }

        /// The reported shape: the a's drawn after 打, mid-line. PDFKit alone gives "Am zon，eb y打\na a 包".
        @Test func lettersDrawnLaterMidLineGoBack() throws {
            let data = HandPDF.pdf(HandPDF.lines(HandPDF.cv, .after("打")))
            let raw = try page(data).string ?? ""
            #expect(raw.contains("Am zon"))   // what PDFKit does: if this fails, PDFKit changed and the fix may go
            let text = try read(data)
            #expect(text.contains("日常Amazon，ebay打包，测量"))
            #expect(!text.contains("a a"))
            #expect(text.contains("HS CODE等"))
            let snippet = try #require(Searcher.snippet(text, terms: ["ebay"]))
            #expect(snippet.contains("Amazon，ebay打包"))
        }

        @Test(arguments: [HandPDF.Later.lineEnd, .pageEnd])
        func lettersDrawnAtTheLineOrPageEndGoBack(_ when: HandPDF.Later) throws {
            let text = try read(HandPDF.pdf(HandPDF.lines(HandPDF.cv, when)))
            #expect(text.split(separator: "\n").map(String.init) == HandPDF.cv)
        }

        /// A page drawn in order (a CID font for the Chinese) is PDFKit's text, untouched.
        @Test func inOrderPageIsUntouched() throws {
            let data = HandPDF.pdf(HandPDF.lines(HandPDF.cv))
            let pdfPage = try page(data)
            #expect(PDFTextOrder.linesOverlap(pdfPage) == false)
            #expect(PDFTextOrder.text(pdfPage) == pdfPage.string)
            let text = try read(data)
            #expect(text.split(separator: "\n").map(String.init) == HandPDF.cv)
        }

        /// Two columns side by side, drawn line by line across both: no line lies on another, nothing moves.
        @Test func twoColumnsAreUntouched() throws {
            var s = ""
            for row in 0..<12 {
                let y = 780.0 - Double(row) * 20
                s += HandPDF.show("左栏第\(row)行：仓库管理和Amazon发货", x: 50, y: y)
                s += HandPDF.show("右栏第\(row)行：运费核算和ebay订单", x: 330, y: y)
            }
            let pdfPage = try page(HandPDF.pdf(s))
            #expect(PDFTextOrder.text(pdfPage) == pdfPage.string)
        }

        /// A letter drawn twice, a hair apart (fake bold), and a big stamp across the lines: neither is moved into
        /// a line, so the page stays PDFKit's.
        @Test func boldTwiceAndStampsAreNotMoved() throws {
            var s = HandPDF.lines(HandPDF.cv)
            s += HandPDF.show("工", x: 50.3, y: 780)   // the first letter again
            s += HandPDF.show("样本", x: 120, y: 760, size: 48)
            let pdfPage = try page(HandPDF.pdf(s))
            #expect(PDFTextOrder.text(pdfPage) == pdfPage.string)
        }

        /// A scan with an OCR layer (invisible text over the picture) whose letters were written out of order: put
        /// back as a drawn page's are.
        @Test func scanWithOCRLayerOutOfOrder() throws {
            let side = 64
            let gray = [UInt8](repeating: 0xEE, count: side * side)
            let data = HandPDF.pdf(HandPDF.lines(HandPDF.cv, .after("打"), mode: 3), picture: gray, pictureSize: side)
            let text = try read(data)
            #expect(text.contains("日常Amazon，ebay打包"))
        }

        /// The same, written in order: untouched.
        @Test func scanWithOCRLayerInOrder() throws {
            let side = 64
            let gray = [UInt8](repeating: 0xEE, count: side * side)
            let data = HandPDF.pdf(HandPDF.lines(HandPDF.cv, mode: 3), picture: gray, pictureSize: side)
            let pdfPage = try page(data)
            #expect(PDFTextOrder.text(pdfPage) == pdfPage.string)
            let text = try read(data)
            #expect(text.contains("日常Amazon，ebay打包"))
        }
    }
}
