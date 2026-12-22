import CoreGraphics
import CoreText
import Foundation

/// Draws text with the system's fonts, for what the engine's standard font has no letters for (Chinese,
/// Japanese, Korean, Greek, Cyrillic, emoji and the like): a PDF of one page with the text and nothing
/// behind it, its fonts embedded, so every PDF app shows it.
///
/// The text is set in Helvetica, as the engine's is, and Core Text picks another font for each character
/// Helvetica does not have.
public final class SystemTextDrawer: TextDrawer {
    /// Has every document draw such text with the system's fonts from now on.
    public static func install() {
        setTextDrawer(drawer: SystemTextDrawer())
    }

    public init() {}

    public func draw(drawing: TextDrawing) -> DrawnText? {
        switch drawing.layout {
        case let .wrapped(firstBaseline, lineHeight):
            return drawLines(drawing, wraps: true, firstBaseline: firstBaseline, lineHeight: lineHeight)
        case let .lines(firstBaseline, lineHeight):
            return drawLines(drawing, wraps: false, firstBaseline: firstBaseline, lineHeight: lineHeight)
        case .singleLine:
            return drawSingleLine(drawing)
        case let .comb(cells):
            return drawComb(drawing, cells: Int(cells))
        }
    }

    // MARK: Layouts

    private func drawLines(_ drawing: TextDrawing, wraps: Bool, firstBaseline: Double, lineHeight: Double) -> DrawnText? {
        let inner = Self.inner(drawing)
        func lines(at size: Double) -> [CTLine] {
            Self.lines(drawing.text, size: size, color: drawing.color, width: wraps ? inner : nil)
        }
        func room(for lines: [CTLine], at size: Double) -> Double {
            Double(lines.count) * size * lineHeight + 2 * drawing.padding
        }
        var size = drawing.fontSize > 0 ? drawing.fontSize : 12
        var set = lines(at: size)
        while drawing.fontSize <= 0, size > 4, room(for: set, at: size) > drawing.height {
            size -= 0.5
            set = lines(at: size)
        }
        // At most as tall as a PDF page may be: the rest of the text is cut off, as by any box.
        let height = drawing.grows ? min(max(drawing.height, room(for: set, at: size) + 2), 14_400) : drawing.height
        return page(width: drawing.width, height: height) { context in
            var y = height - drawing.padding - size * firstBaseline
            for line in set where y > -size {
                Self.draw(line, in: context, side: drawing.side, from: drawing.padding, width: inner, y: y)
                y -= size * lineHeight
            }
        }
    }

    private func drawSingleLine(_ drawing: TextDrawing) -> DrawnText? {
        let inner = Self.inner(drawing)
        let text = Self.paragraphs(drawing.text).joined(separator: " ")
        var size = drawing.fontSize
        if size <= 0 {
            size = min(max((drawing.height - 2 * drawing.padding) / 1.15, 4), 12)
            let width = Self.width(Self.line(text, size: size, color: drawing.color))
            if width > inner { size = max(size * inner / width, 4) }
        }
        let line = Self.line(text, size: size, color: drawing.color)
        return page(width: drawing.width, height: drawing.height) { context in
            Self.draw(line, in: context, side: drawing.side, from: drawing.padding, width: inner,
                      y: Self.centredBaseline(drawing.height, size))
        }
    }

    private func drawComb(_ drawing: TextDrawing, cells: Int) -> DrawnText? {
        guard cells > 0 else { return nil }
        let size = drawing.fontSize > 0 ? drawing.fontSize : min(max(drawing.height / 1.15, 4), 12)
        let cell = drawing.width / Double(cells)
        let characters = Self.paragraphs(drawing.text).joined(separator: " ").prefix(cells)
        return page(width: drawing.width, height: drawing.height) { context in
            for (index, character) in characters.enumerated() {
                Self.draw(Self.line(String(character), size: size, color: drawing.color), in: context, side: .center,
                          from: cell * Double(index), width: cell, y: Self.centredBaseline(drawing.height, size))
            }
        }
    }

    // MARK: Setting

    private static func inner(_ drawing: TextDrawing) -> Double { max(drawing.width - 2 * drawing.padding, 1) }

    private static func paragraphs(_ text: String) -> [String] {
        text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
    }

    /// `text` in lines: broken at its line breaks and, given a width, where it no longer fits.
    private static func lines(_ text: String, size: Double, color: RgbColor, width: Double?) -> [CTLine] {
        paragraphs(text).flatMap { paragraph -> [CTLine] in
            let string = attributed(paragraph, size: size, color: color)
            guard let width, !paragraph.isEmpty else { return [CTLineCreateWithAttributedString(string)] }
            let typesetter = CTTypesetterCreateWithAttributedString(string)
            let length = CFAttributedStringGetLength(string)
            var lines: [CTLine] = []
            var start = 0
            while start < length {
                let count = max(CTTypesetterSuggestLineBreak(typesetter, start, width), 1)
                lines.append(CTTypesetterCreateLine(typesetter, CFRange(location: start, length: count)))
                start += count
            }
            return lines
        }
    }

    private static func attributed(_ text: String, size: Double, color: RgbColor) -> CFAttributedString {
        let attributes: [CFString: Any] = [
            kCTFontAttributeName: CTFontCreateWithName("Helvetica" as CFString, size, nil),
            kCTForegroundColorAttributeName: CGColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: 1),
        ]
        return CFAttributedStringCreate(nil, text as CFString, attributes as CFDictionary)
    }

    private static func line(_ text: String, size: Double, color: RgbColor) -> CTLine {
        CTLineCreateWithAttributedString(attributed(text, size: size, color: color))
    }

    private static func width(_ line: CTLine) -> Double {
        CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line)
    }

    /// The baseline that centres Helvetica's ascent (0.718) and descent (0.207), as the engine does.
    private static func centredBaseline(_ height: Double, _ size: Double) -> Double {
        (height - 0.925 * size) / 2 + 0.207 * size
    }

    // MARK: Drawing

    private static func draw(_ line: CTLine, in context: CGContext, side: TextSide, from left: Double, width: Double, y: Double) {
        let room = width - Self.width(line)
        let x: Double = switch side {
        case .left: left
        case .center: left + room / 2
        case .right: left + room
        }
        context.textPosition = CGPoint(x: x, y: y)
        CTLineDraw(line, context)
    }

    private func page(width: Double, height: Double, _ draw: (CGContext) -> Void) -> DrawnText? {
        var box = CGRect(x: 0, y: 0, width: width, height: height)
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &box, nil) else {
            return nil
        }
        context.beginPDFPage(nil)
        context.textMatrix = .identity
        draw(context)
        context.endPDFPage()
        context.closePDF()
        return DrawnText(pdf: data as Data, height: height)
    }
}
