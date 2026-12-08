import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

/// Pictures: opening any format ImageIO knows (HEIC, WebP, AVIF, RAW…), small copies to send to luoke-core, what the
/// file says about itself (size, when it was taken), and the text in it (Vision OCR, the system's).
enum Pictures {
    struct Info {
        let width: Int
        let height: Int
        /// When it was taken (EXIF), seconds since 1970.
        let taken: Double?
    }

    struct Failure: Error, CustomStringConvertible {
        let description: String
    }

    static func info(_ url: URL) -> Info? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            return svgSize(url).map { Info(width: $0.width, height: $0.height, taken: nil) }
        }
        var width = properties[kCGImagePropertyPixelWidth] as? Int ?? 0
        var height = properties[kCGImagePropertyPixelHeight] as? Int ?? 0
        // Orientations 5–8 turn the picture a quarter: width and height swap.
        if let orientation = properties[kCGImagePropertyOrientation] as? Int, orientation >= 5 { swap(&width, &height) }
        return Info(width: width, height: height, taken: taken(properties))
    }

    /// EXIF's DateTimeOriginal with its offset if given, else in this Mac's time zone.
    static func taken(_ properties: [CFString: Any]) -> Double? {
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        guard let text = exif?[kCGImagePropertyExifDateTimeOriginal] as? String
                ?? exif?[kCGImagePropertyExifDateTimeDigitized] as? String
                ?? tiff?[kCGImagePropertyTIFFDateTime] as? String else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        if let offset = exif?["OffsetTimeOriginal" as CFString] as? String,
           let zone = TimeZone(identifier: "GMT" + offset.replacingOccurrences(of: ":", with: "")) {
            formatter.timeZone = zone
        }
        return formatter.date(from: text)?.timeIntervalSince1970
    }

    /// The picture, decoded straight to at most `maxPixels` on its long side (a 48-megapixel photo is never decoded
    /// whole), turned upright.
    static func image(_ url: URL, maxPixels: Int) throws -> CGImage {
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil) {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixels,
                kCGImageSourceShouldCacheImmediately: true,
            ]
            if let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) { return image }
        }
        if let image = svgImage(url, maxPixels: maxPixels) { return image }
        throw Failure(description: "can't open this picture")
    }

    /// SVG isn't ImageIO's: AppKit reads it. Its own size (its width and height, else its viewBox's, else its
    /// drawing's bounds), as a picture's pixels: what decides it's too small to read, the same on every Mac. A file
    /// can declare any size ("1e20" crashed turning it into an Int, review 11-02): each side is kept to 1 …
    /// `svgLargest`.
    static func svgSize(_ url: URL) -> (width: Int, height: Int)? {
        guard url.pathExtension.lowercased() == "svg", let picture = NSImage(contentsOf: url) else { return nil }
        let size = picture.size
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else { return nil }
        let side = { (length: CGFloat) in Int(min(max(length, 1), svgLargest).rounded()) }
        return (side(size.width), side(size.height))
    }

    /// The longest side an SVG's size is taken as: no picture anyone makes is longer.
    static let svgLargest: CGFloat = 100_000

    /// An SVG drawn at twice its own size (it's drawn, so its text comes out finer), at most `maxPixels` on its long
    /// side, into a bitmap of exactly that size: `NSImage.cgImage(forProposedRect:)` also multiplied by the screen's
    /// scale, 4× its size on a Retina Mac and past `maxPixels` (found 10-22, the coverage tests).
    static func svgImage(_ url: URL, maxPixels: Int = 1024) -> CGImage? {
        guard url.pathExtension.lowercased() == "svg", let picture = NSImage(contentsOf: url) else { return nil }
        let size = picture.size
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else { return nil }
        let scale = min(2, CGFloat(maxPixels) / max(size.width, size.height))
        let width = max(1, Int((size.width * scale).rounded())), height = max(1, Int((size.height * scale).rounded()))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        picture.draw(in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    static func encode(_ image: CGImage, as type: UTType, quality: Double = 0.85) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else {
            throw Failure(description: "can't encode")
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw Failure(description: "can't encode") }
        return data as Data
    }
}

/// Text in pictures, with the system's Vision. Languages are named, not detected: automatic detection made each
/// screenshot take about 16 s instead of 0.13 s (M3 Pro test machine, 2026-10-20), for the same text.
enum OCR {
    /// Chinese first: Vision's Chinese reading also reads English, but with English first a Chinese receipt came out
    /// as "#### (A) x1 ·32.00" instead of "燕麦拿铁（大）x1 ¥32.00" (same test, same picture). Then Japanese and
    /// Korean (no slower), then whatever else the Mac's preferred languages are, if Vision reads them.
    static let languages: [String] = {
        let supported = (try? VNRecognizeTextRequest().supportedRecognitionLanguages()) ?? []
        var out = ["zh-Hans", "zh-Hant", "en-US", "ja-JP", "ko-KR"].filter(supported.contains)
        for preferred in Locale.preferredLanguages {
            let match = supported.first { $0 == preferred } ?? supported.first { preferred.hasPrefix($0) }
                ?? supported.first { $0.hasPrefix(preferred.prefix(2) + "-") }
            if let match, !out.contains(match), !match.hasPrefix("zh") { out.append(match) }
        }
        return out
    }()

    /// One recognition at a time in this process. Call it (and `Reader.read`) from a thread of your own, never from
    /// Swift concurrency's pool: the recognizer waits for work of its own that needs a free pool thread, and with
    /// every pool thread blocked in a read it never finished (seen with twenty tests reading in parallel).
    private static let lock = NSLock()

    static func text(in image: CGImage) throws -> String {
        let whole = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        guard max(image.width, image.height) > tileAbove else {
            return try lines(in: image, at: whole, keep: nil).map(\.text).joined(separator: "\n")
        }
        var found: [Line] = []
        let all = tiles(width: image.width, height: image.height)
        for tile in all {
            guard let part = image.cropping(to: tile) else { continue }
            found += try lines(in: part, at: tile, keep: core(of: tile, among: all))
        }
        return merged(found).map(\.text).joined(separator: "\n")
    }

    /// Vision reads a big picture shrunk to well under 2000 px on its long side: a page drawn 2800 px wide read as one
    /// picture lost the small text in a screenshot on it (a portfolio page: 「订单配送」 came out 「订早配达」, with
    /// Traditional-looking letters), and a 5K screenshot gave no text at all; read in tiles of `tileSide`, both came out
    /// whole (synthetic pages and screenshots, 11-30). A picture longer than `tileAbove` is read in tiles.
    static let tileAbove = 2200
    static let tileSide = 1400

    /// Tiles of `tileSide`, each overlapping the next by half. The last in a row or column ends at the picture's edge.
    static func tiles(width: Int, height: Int) -> [CGRect] {
        func starts(_ length: Int) -> [Int] {
            guard length > tileSide else { return [0] }
            var out = Array(stride(from: 0, to: length - tileSide, by: tileSide / 2))
            out.append(length - tileSide)
            return out
        }
        let w = min(width, tileSide), h = min(height, tileSide)
        return starts(height).flatMap { y in starts(width).map { x in CGRect(x: x, y: y, width: w, height: h) } }
    }

    /// The part of a tile whose letters are taken from it. The cores of all the tiles split the picture between them,
    /// each border halfway between two tiles' middles: a quarter tile in from both tiles' edges (more where the last
    /// tile is pulled back to the picture's edge). A letter there is whole in the tile, and read with what's around it.
    static func core(of tile: CGRect, among tiles: [CGRect]) -> CGRect {
        func span(_ start: CGFloat, _ starts: [CGFloat], _ side: CGFloat) -> (CGFloat, CGFloat) {
            let sorted = Array(Set(starts)).sorted()
            guard let i = sorted.firstIndex(of: start) else { return (start, start + side) }
            let low = i == 0 ? start : (sorted[i - 1] + start) / 2 + side / 2
            let high = i == sorted.count - 1 ? start + side : (start + sorted[i + 1]) / 2 + side / 2
            return (low, high)
        }
        let (minX, maxX) = span(tile.minX, tiles.map(\.minX), tile.width)
        let (minY, maxY) = span(tile.minY, tiles.map(\.minY), tile.height)
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// A line of text read, or the part of it read in one tile, and where it is in the whole picture (pixels, top-left
    /// origin).
    struct Line {
        let text: String
        let box: CGRect
    }

    private static func lines(in image: CGImage, at tile: CGRect, keep core: CGRect?) throws -> [Line] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = languages
        try lock.withLock { try VNImageRequestHandler(cgImage: image).perform([request]) }
        func placed(_ b: CGRect) -> CGRect {
            CGRect(x: tile.minX + b.minX * tile.width, y: tile.minY + (1 - b.maxY) * tile.height,
                   width: b.width * tile.width, height: b.height * tile.height)
        }
        return (request.results ?? []).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let line = Line(text: candidate.string, box: placed(observation.boundingBox))
            guard let core else { return line }
            // Only the letters whose middle is in this tile's core: a line a tile's edge cuts is taken in parts, each
            // from a tile it's well inside of, and put together by place, not by matching the letters.
            let text = candidate.string
            let letters = Array(text.indices)
            // Spaces have no place of their own: one is kept where the letters on both sides of it are.
            var inCore = [Bool](repeating: false, count: letters.count)
            var box = CGRect.null
            for (n, index) in letters.enumerated() where !text[index].isWhitespace {
                // No box of its own (or the whole line's): placed by its share of the line, as if letters were even.
                let width = line.box.width / CGFloat(letters.count)
                let share = CGRect(x: line.box.minX + width * CGFloat(n), y: line.box.minY, width: width,
                                   height: line.box.height)
                let letter = (try? candidate.boundingBox(for: index..<text.index(after: index)))
                    .map { placed($0.boundingBox) }.flatMap { $0 == line.box && letters.count > 1 ? nil : $0 } ?? share
                inCore[n] = core.contains(CGPoint(x: letter.midX, y: letter.midY))
                if inCore[n] { box = box.union(letter) }
            }
            var kept = ""
            for (n, index) in letters.enumerated() {
                if text[index].isWhitespace {
                    let before = letters[..<n].indices.last { !text[letters[$0]].isWhitespace }
                    let after = letters[(n + 1)...].indices.first { !text[letters[$0]].isWhitespace }
                    if let before, let after, inCore[before], inCore[after] { kept.append(text[index]) }
                } else if inCore[n] {
                    kept.append(text[index])
                }
            }
            let trimmed = kept.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !box.isNull else { return nil }
            return Line(text: trimmed, box: box)
        }
    }

    /// The parts of lines read in tiles, put together: on one row and next to each other, joined left to right; a part
    /// mostly inside one already kept (Vision giving two letters one box, its middle in two cores' reach) is left out. Then top to bottom, and left to right along a row.
    static func merged(_ found: [Line]) -> [Line] {
        func sameRow(_ a: CGRect, _ b: CGRect) -> Bool {
            min(a.maxY, b.maxY) - max(a.minY, b.minY) >= 0.5 * min(a.height, b.height)
        }
        func across(_ a: CGRect, _ b: CGRect) -> CGFloat { min(a.maxX, b.maxX) - max(a.minX, b.minX) }
        var kept: [Line] = []
        for line in found.filter({ $0.box.width > 0 && $0.box.height > 0 }).sorted(by: { $0.box.width > $1.box.width }) {
            if kept.contains(where: { sameRow($0.box, line.box) && across($0.box, line.box) >= 0.8 * line.box.width }) {
                continue
            }
            kept.append(line)
        }
        // Left to right, each part joined to the row's line it follows on from: its start no further than half a
        // letter's height from that line's end.
        var lines: [Line] = []
        for part in kept.sorted(by: { $0.box.minX < $1.box.minX }) {
            let height = part.box.height
            if let at = lines.lastIndex(where: { sameRow($0.box, part.box)
                && part.box.minX - $0.box.maxX <= 0.5 * min(height, $0.box.height) && part.box.maxX > $0.box.maxX }) {
                let left = lines[at]
                let gap = part.box.minX - left.box.maxX
                lines[at] = Line(text: left.text + (gap > 0.15 * min(height, left.box.height) ? " " : "") + part.text,
                                 box: left.box.union(part.box))
            } else {
                lines.append(part)
            }
        }
        let byTop = lines.sorted { $0.box.minY < $1.box.minY }
        var rows: [[Line]] = []
        for line in byTop {
            if let last = rows.last?.first, abs(line.box.midY - last.box.midY) < 0.5 * min(line.box.height, last.box.height) {
                rows[rows.count - 1].append(line)
            } else {
                rows.append([line])
            }
        }
        return rows.flatMap { $0.sorted { $0.box.minX < $1.box.minX } }
    }
}
