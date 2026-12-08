import AppKit
import CoreText
import Foundation
import PDFKit
import Testing
@testable import LuokeSearchKit

/// Small text on a page that is a picture (search#143): a portfolio page with two screenshots of an admin page side by
/// side, and screenshots too big for Vision to read whole.
extension ReadsPictures {
    struct SmallTextTests {
        static let menu = ["订单配送", "物流管理", "商品库存管理", "采购管理", "系统管理", "会员积分设置"]

        /// An admin page 1440 × 900 with its menu in `size`-px letters.
        static func screenshot(size: CGFloat) -> CGImage {
            let context = CGContext(data: nil, width: 1440, height: 900, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            context.setFillColor(CGColor(gray: 0.97, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 1440, height: 900))
            let font = CTFontCreateWithName("PingFang SC" as CFString, size, nil)
            for (index, word) in menu.enumerated() {
                let line = NSAttributedString(string: "\(word)明细 共 \(index * 37 + 12) 条",
                                              attributes: [.font: font, .foregroundColor: NSColor.black])
                context.textPosition = CGPoint(x: 40, y: 840 - CGFloat(index) * size * 3)
                CTLineDraw(CTLineCreateWithAttributedString(line), context)
            }
            return context.makeImage()!
        }

        /// An A4 page with two such screenshots 270 pt wide (a third of the page's width at 1400 px: 4.3-px letters).
        static func portfolio() -> Data {
            let data = NSMutableData()
            var box = CGRect(x: 0, y: 0, width: 595, height: 842)
            let context = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
            context.beginPDFPage(nil)
            let shot = screenshot(size: 16)
            context.draw(shot, in: CGRect(x: 20, y: 500, width: 270, height: 169))
            context.draw(shot, in: CGRect(x: 305, y: 500, width: 270, height: 169))
            context.endPDFPage()
            context.closePDF()
            return data as Data
        }

        @Test func portfolioPageSmallTextIsRead() throws {
            let scratch = try Scratch()
            let file = try scratch.write("作品集.pdf", data: Self.portfolio())
            let reading = PDFReading.read(file)
            let page = try #require(reading.pieces.first)
            #expect(reading.info["scanned_pages"] == "1")
            for word in Self.menu {
                #expect(page.text.contains(word), "\(word)")
            }
        }

        /// A 5K screenshot read whole gave no text at all; in tiles, all of it.
        @Test func bigScreenshotIsReadInTiles() throws {
            let image = Drawn.picture(Self.menu.map { $0 + " 共 12 条" }, width: 5120, height: 2880, size: 40)
            let text = try OCR.text(in: image)
            for word in Self.menu {
                #expect(text.contains(word), "\(word)")
            }
        }

        @Test func tilesCoverThePictureAndOverlapByHalf() {
            #expect(OCR.tiles(width: 1200, height: 800) == [CGRect(x: 0, y: 0, width: 1200, height: 800)])
            let tiles = OCR.tiles(width: 2800, height: 3960)
            #expect(Set(tiles.map(\.minX)) == [0, 700, 1400])
            #expect(Set(tiles.map(\.minY)) == [0, 700, 1400, 2100, 2560])
            #expect(tiles.allSatisfy { $0.width == 1400 && $0.height == 1400 && $0.maxX <= 2800 && $0.maxY <= 3960 })
        }

        /// A scanned page (A4 at 300 dpi) of full-width lines: each is cut by tiles' edges, and read whole.
        static let bodyLines = [
            "Both parties agree to the international shipping arrangements and warehouse procedures below.",
            "乙方应于每月五日前支付上月货款，逾期每日按货款总额的千分之五支付违约金并赔偿甲方损失。",
            "The buyer shall inspect the goods within seven days of delivery and report any damage in writing.",
            "本合同一式两份，甲乙双方各执一份，自双方签字盖章之日起生效，未尽事宜由双方另行协商。",
        ]

        static func scannedPage() -> Data {
            let data = NSMutableData()
            var box = CGRect(x: 0, y: 0, width: 595, height: 842)
            let context = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
            context.beginPDFPage(nil)
            let page = CGContext(data: nil, width: 2480, height: 3508, bitsPerComponent: 8, bytesPerRow: 0,
                                 space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                 bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            page.setFillColor(CGColor(gray: 1, alpha: 1))
            page.fill(CGRect(x: 0, y: 0, width: 2480, height: 3508))
            for (index, text) in bodyLines.enumerated() {
                let latin = text.first!.isASCII
                let font = CTFontCreateWithName((latin ? "Helvetica" : "PingFang SC") as CFString, latin ? 44 : 40, nil)
                let line = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor.black])
                page.textPosition = CGPoint(x: 120, y: 3200 - CGFloat(index) * 260)
                CTLineDraw(CTLineCreateWithAttributedString(line), page)
            }
            context.draw(page.makeImage()!, in: box)
            context.endPDFPage()
            context.closePDF()
            return data as Data
        }

        static func squeezed(_ s: String) -> String { s.filter { !$0.isWhitespace } }

        /// Letters wrong, missing or extra between what was printed and what was read (spaces aside). Vision misreads
        /// a letter here and there however the picture is cut ("goods" as "gooas" read whole too): a few are allowed.
        static func misread(_ printed: [String], _ read: String) -> Int {
            let a = Array(printed.map(squeezed).joined()), b = Array(squeezed(read))
            var previous = Array(0...b.count)
            for i in 1...a.count {
                var row = [i] + Array(repeating: 0, count: b.count)
                for j in 1...b.count {
                    row[j] = min(previous[j] + 1, row[j - 1] + 1, previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
                }
                previous = row
            }
            return previous[b.count]
        }

        /// Lines cut by tiles' edges come out as they were printed, once, in order.
        @Test func fullWidthLinesAreReadWhole() throws {
            let scratch = try Scratch()
            let file = try scratch.write("合同扫描件.pdf", data: Self.scannedPage())
            let text = try #require(PDFReading.read(file).pieces.first).text
            // Read as one picture 1400 px wide (before tiles), the same page had one letter wrong.
            #expect(Self.misread(Self.bodyLines, text) <= 3, "\(text)")
            #expect(text.components(separatedBy: "\n").count == Self.bodyLines.count, "\(text)")
            #expect(text.contains("shipping arrangements and"), "spaces kept across tiles: \(text)")
        }

        /// A screenshot read the way screenshots are (decoded to at most 3000 px, `Reader.picture`).
        @Test func retinaScreenshotThroughTheReader() throws {
            let image = Drawn.picture(Self.bodyLines, width: 2880, height: 1800, size: 26)
            let scratch = try Scratch()
            let file = try scratch.write("Screenshot 2026-11-30 at 10.00.00.png", data: try Drawn.png(image))
            let text = try #require(Reader.read(file, kind: .screenshot).pieces.first { $0.kind == .ocr }).text
            #expect(Self.misread(Self.bodyLines, text) <= 5, "\(text)")
            #expect(text.components(separatedBy: "\n").count == Self.bodyLines.count, "\(text)")
        }

        /// Parts of one line from neighbouring tiles' cores are joined by place; separate cells on a row stay apart.
        @Test func partsAreJoinedByPlace() {
            let found = [
                OCR.Line(text: "warehouse procedures", box: CGRect(x: 1750, y: 100, width: 500, height: 44)),
                OCR.Line(text: "shipping arrangements and", box: CGRect(x: 1100, y: 101, width: 640, height: 44)),
                OCR.Line(text: "合计", box: CGRect(x: 100, y: 300, width: 80, height: 40)),
                OCR.Line(text: "¥82.80", box: CGRect(x: 900, y: 300, width: 150, height: 40)),
            ]
            #expect(OCR.merged(found).map(\.text) == ["shipping arrangements and warehouse procedures", "合计", "¥82.80"])
        }

        @Test func coresSplitThePicture() {
            let tiles = OCR.tiles(width: 2800, height: 1400)
            let cores = tiles.map { OCR.core(of: $0, among: tiles) }
            #expect(cores.map(\.minX) == [0, 1050, 1750])
            #expect(cores.map(\.maxX) == [1050, 1750, 2800])
            #expect(cores.allSatisfy { $0.minY == 0 && $0.maxY == 1400 })
        }

        @Test func linesReadTwiceAreKeptOnceInReadingOrder() {
            let found = [
                OCR.Line(text: "第二行", box: CGRect(x: 100, y: 200, width: 300, height: 20)),
                OCR.Line(text: "第一行 右", box: CGRect(x: 500, y: 101, width: 200, height: 20)),
                OCR.Line(text: "第一行", box: CGRect(x: 100, y: 100, width: 300, height: 20)),
                // The same line read again in the next tile, and its part a tile's edge cut off.
                OCR.Line(text: "第一行", box: CGRect(x: 101, y: 100, width: 299, height: 20)),
                OCR.Line(text: "第一", box: CGRect(x: 100, y: 100, width: 200, height: 20)),
            ]
            #expect(OCR.merged(found).map(\.text) == ["第一行", "第一行 右", "第二行"])
        }

    }
}
