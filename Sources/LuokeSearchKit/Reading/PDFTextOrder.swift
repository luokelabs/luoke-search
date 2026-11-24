import CoreGraphics
import Foundation
import PDFKit

/// A PDF page's text in the order its letters sit on the page.
///
/// PDFKit's `page.string` follows the order a PDF draws its letters in, not where they are. Some PDF writers draw a
/// line one font at a time (a subset's letters, then the next subset's, each at its own place): PDFKit then gives
/// the first font's letters with a space where each of the others goes, and the others after them, on a line of
/// their own — "日常Amazon，ebay打包" comes out as "日常Am zon，eb y打\na a 包" (a tester's CV, 2026-11-23; reproduced
/// with PDFs written by hand in `PDFTextOrderTests`).
///
/// Most pages aren't like that, and their text is left exactly as PDFKit gives it. Only when one of PDFKit's lines
/// lies on an earlier one — same height on the page, overlapping it sideways — is the page put back together from
/// where each letter is: each letter that fills a gap in a line goes into that line; lines and columns stay in
/// PDFKit's order otherwise.
enum PDFTextOrder {
    /// The page's text: PDFKit's, or put back in place when some of its letters were drawn out of order.
    static func text(_ page: PDFPage) -> String {
        let string = page.string ?? ""
        guard !string.isEmpty, linesOverlap(page) else { return string }
        return reordered(page, string) ?? string
    }

    /// Whether one of PDFKit's lines lies on an earlier one (cheap: one box per line, not per letter).
    static func linesOverlap(_ page: PDFPage) -> Bool {
        guard let whole = page.selection(for: page.bounds(for: .mediaBox)) else { return false }
        let boxes = whole.selectionsByLine().map { $0.bounds(for: page) }.filter { $0.width > 0 && $0.height > 0 }
        guard boxes.count > 1 else { return false }
        for later in 1..<boxes.count {
            let b = boxes[later]
            for earlier in 0..<later {
                let a = boxes[earlier]
                let h = min(a.height, b.height)
                if abs(a.midY - b.midY) < h * 0.35, a.intersection(b).width > 0 { return true }
            }
        }
        return false
    }

    struct Glyph {
        let text: String
        let box: CGRect
    }

    final class Line {
        var glyphs: [Glyph]
        var band: CGRect
        init(_ glyph: Glyph) {
            glyphs = [glyph]
            band = glyph.box
        }

        func add(_ glyph: Glyph) {
            glyphs.append(glyph)
            band = band.union(glyph.box)
        }
    }

    /// The text rebuilt from where each letter is, or nil when no letter had to move (then PDFKit's stands) or a
    /// letter's place can't be told.
    static func reordered(_ page: PDFPage, _ string: String) -> String? {
        let ns = string as NSString
        var glyphs: [Glyph] = []
        var at = 0
        while at < ns.length {
            let range = ns.rangeOfComposedCharacterSequence(at: at)
            at = NSMaxRange(range)
            let text = ns.substring(with: range)
            // Spaces and line breaks are PDFKit's guesses from the gaps: made again below from the gaps as they end up.
            if text.unicodeScalars.allSatisfy({ CharacterSet.whitespacesAndNewlines.contains($0) }) { continue }
            guard let box = page.selection(for: range)?.bounds(for: page), box.width > 0, box.height > 0 else {
                return nil
            }
            glyphs.append(Glyph(text: text, box: box))
        }
        var lines: [Line] = []
        var moved = false
        for glyph in glyphs {
            var placed = false
            for line in lines.reversed() {
                let h = line.band.height
                // A letter of this line: about as tall, at its height (a large watermark letter across it isn't).
                guard glyph.box.height > h * 0.6, glyph.box.height < h * 1.6,
                      abs(glyph.box.midY - line.band.midY) < h * 0.35 else { continue }
                let last = line.glyphs[line.glyphs.count - 1].box
                if glyph.box.minX >= last.maxX - last.width * 0.5, glyph.box.minX - last.maxX < h * 1.5 {
                    line.add(glyph)   // the next letter
                    placed = true
                    break
                }
                // Inside the line, where nothing is drawn: a letter drawn after the rest. One on top of another (a
                // letter drawn twice for bold, a stamp) isn't moved.
                if glyph.box.midX > line.band.minX, glyph.box.midX < line.band.maxX,
                   !line.glyphs.contains(where: { $0.box.intersection(glyph.box).width > glyph.box.width * 0.5 }) {
                    line.add(glyph)
                    placed = true
                    moved = true
                    break
                }
            }
            if !placed { lines.append(Line(glyph)) }
        }
        guard moved else { return nil }
        var out = ""
        var previous: Line?
        for line in lines {
            if let previous {
                // Another column or cell on the same line is joined with a space, as PDFKit does.
                out += abs(previous.band.midY - line.band.midY) < line.band.height * 0.35 ? " " : "\n"
            }
            var before: Glyph?
            for glyph in line.glyphs.sorted(by: { $0.box.minX < $1.box.minX }) {
                if let before, glyph.box.minX - before.box.maxX > line.band.height * spaceGap(before.text, glyph.text) {
                    out += " "
                }
                out += glyph.text
                before = glyph
            }
            previous = line
        }
        return out
    }

    /// The gap, in line heights, that is a space: between Chinese or Japanese characters only a wide one is (a
    /// justified line spreads them a little).
    static func spaceGap(_ a: String, _ b: String) -> CGFloat {
        Script.hasUnspaced(a) && Script.hasUnspaced(b) ? 0.5 : 0.15
    }
}
