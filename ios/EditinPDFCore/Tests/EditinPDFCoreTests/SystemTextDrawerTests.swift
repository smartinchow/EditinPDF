import CoreGraphics
import ImageIO
import XCTest
@testable import EditinPDFCore

/// Text the engine's font has no letters for, drawn with the system's fonts and shown by the engine's
/// renderer and by Core Graphics (as Preview and the Files app show it).
final class SystemTextDrawerTests: XCTestCase {
    private static let samples = [
        "chinese": "你好，世界", "japanese": "こんにちは", "korean": "안녕하세요",
        "greek": "Καλημέρα", "cyrillic": "Привет", "emoji": "👍🎉",
    ]

    override class func setUp() { SystemTextDrawer.install() }

    private func document(with text: String, width: Double = 200, height: Double = 30, size: Double = 20) throws -> PdfDocument {
        let doc = try PdfDocument.open(bytes: blankDocument(widthPt: 300, heightPt: 200), password: nil)
        _ = try doc.apply(edit: .addTextBox(page: 0, rect: Rect(x: 20, y: 20, width: width, height: height), text: text,
                                            fontSize: size, color: RgbColor(red: 0, green: 0, blue: 0), fill: nil, borderWidth: 0),
                          baseRevision: 0)
        return doc
    }

    /// How many pixels are not near white.
    private func ink(_ rgba: Data) -> Int {
        stride(from: 0, to: rgba.count, by: 4).reduce(0) { count, i in
            count + (rgba[rgba.startIndex + i] < 200 || rgba[rgba.startIndex + i + 1] < 200 || rgba[rgba.startIndex + i + 2] < 200 ? 1 : 0)
        }
    }

    private func coreGraphicsPicture(_ pdf: Data) throws -> Data {
        let page = try XCTUnwrap(CGDataProvider(data: pdf as CFData).flatMap(CGPDFDocument.init)?.page(at: 1))
        var pixels = Data(count: 600 * 400 * 4)
        try pixels.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: 600, height: 400, bitsPerComponent: 8, bytesPerRow: 2400,
                                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 600, height: 400))
            context.scaleBy(x: 2, y: 2)
            context.drawPDFPage(page)
        }
        return pixels
    }

    func testEveryScriptIsDrawnAndNotAsQuestionMarks() throws {
        for (name, text) in Self.samples {
            let doc = try document(with: text)
            let marks = try document(with: String(repeating: "?", count: text.count))
            let tile = try doc.renderTile(page: 0, scale: 2, rect: nil)
            let questions = try marks.renderTile(page: 0, scale: 2, rect: nil)
            XCTAssertGreaterThan(ink(tile.rgba), 100, name)
            XCTAssertNotEqual(tile.rgba, questions.rgba, name)
            if let folder = ProcessInfo.processInfo.environment["DRAWN_TEXT_FOLDER"] {
                try write(tile.rgba, width: 600, height: 400, to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
                try doc.save(mode: .full).write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).pdf"))
            }
        }
    }

    func testTheSavedTextBoxKeepsItsTextAndEmbedsItsFont() throws {
        let saved = try document(with: "你好，世界").save(mode: .full)
        let back = try PdfDocument.open(bytes: saved, password: nil)
        XCTAssertEqual(back.annotations().first?.contents, "你好，世界")
        XCTAssertGreaterThan(ink(try back.renderTile(page: 0, scale: 2, rect: nil).rgba), 100)
        // Core Graphics leaves annotations out of `drawPDFPage`, so what the drawer makes is drawn itself.
        let drawn = try XCTUnwrap(SystemTextDrawer().draw(drawing: TextDrawing(
            text: "你好，世界", layout: .singleLine, side: .left, width: 200, height: 30, padding: 2, fontSize: 20,
            color: RgbColor(red: 0, green: 0, blue: 0), grows: false)))
        XCTAssertGreaterThan(ink(try coreGraphicsPicture(drawn.pdf)), 100)
        XCTAssertNotNil(drawn.pdf.range(of: Data("/FontFile".utf8)), "the font travels with the file")
    }

    func testLongChineseTextWrapsAndTheBoxGrowsToHoldIt() throws {
        let doc = try document(with: String(repeating: "漢字", count: 20), width: 104, height: 30, size: 20)
        let box = try XCTUnwrap(doc.annotations().first?.rect)
        // 100 points across hold five characters of 20 points: forty characters are eight lines.
        XCTAssertEqual(box.height, 8 * 20 * 1.2 + 6, accuracy: 1)
        XCTAssertEqual(box.width, 104, accuracy: 0.5)
        XCTAssertEqual(box.y, 20, accuracy: 0.5)
    }

    func testAnAutomaticSizeShrinksTheTextToItsField() throws {
        func drawn(_ text: String) throws -> Data {
            try XCTUnwrap(SystemTextDrawer().draw(drawing: TextDrawing(
                text: text, layout: .singleLine, side: .left, width: 60, height: 20, padding: 2, fontSize: 0,
                color: RgbColor(red: 0, green: 0, blue: 0), grows: false))).pdf
        }
        let page = try PdfDocument.open(bytes: drawn("一二三四五六七八"), password: nil)
        let glyphs = try page.pageText(page: 0).glyphs
        XCTAssertEqual(glyphs.count, 8)
        XCTAssertLessThanOrEqual(try XCTUnwrap(glyphs.map { $0.rect.x + $0.rect.width }.max()), 60)
    }

    private func write(_ rgba: Data, width: Int, height: Int, to url: URL) throws {
        let provider = try XCTUnwrap(CGDataProvider(data: rgba as CFData))
        let image = try XCTUnwrap(CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                                          provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        let to = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(to, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(to))
    }
}
