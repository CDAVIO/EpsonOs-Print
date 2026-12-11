// EpsonOs Print - Copyright (c) 2026 CDAV.IO - https://github.com/CDAVIO/EpsonOs-Print
// Free. Not for sale and not for commercial use. License: PolyForm Noncommercial 1.0.0 (see LICENSE).

import Foundation
import AppKit
import CoreText

/// A one-page PDF that shows quickly if black and colours print well.
enum TestPage {
    static func make(printerName: String) -> Data {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 595.276, height: 841.89)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &box, nil)
        else { return Data() }

        context.beginPDFPage(nil)
        let left: CGFloat = 56
        let width: CGFloat = box.width - left * 2
        var y: CGFloat = box.height - 80

        func text(_ string: String, size: CGFloat, bold: Bool = false, gray: CGFloat = 0, at point: CGPoint) {
            let font = CTFontCreateWithName((bold ? "Helvetica-Bold" : "Helvetica") as CFString, size, nil)
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: CGColor(gray: gray, alpha: 1),
            ]
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attributes))
            context.textPosition = point
            CTLineDraw(line, context)
        }

        text("EpsonOs Print", size: 26, bold: true, at: CGPoint(x: left, y: y))
        y -= 22
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        text("Test page  -  \(printerName)  -  \(formatter.string(from: Date()))", size: 10, gray: 0.35, at: CGPoint(x: left, y: y))

        // Black and gray steps
        y -= 50
        text("Black and gray", size: 12, bold: true, at: CGPoint(x: left, y: y))
        y -= 46
        let steps = 11
        let stepWidth = width / CGFloat(steps)
        for index in 0..<steps {
            let value = CGFloat(index) / CGFloat(steps - 1)
            context.setFillColor(CGColor(gray: value, alpha: 1))
            context.fill(CGRect(x: left + CGFloat(index) * stepWidth, y: y, width: stepWidth, height: 36))
        }
        context.setStrokeColor(CGColor(gray: 0, alpha: 1))
        context.setLineWidth(0.5)
        context.stroke(CGRect(x: left, y: y, width: width, height: 36))

        // Colours
        y -= 44
        text("Colors", size: 12, bold: true, at: CGPoint(x: left, y: y))
        y -= 46
        let colors: [(String, CGColor)] = [
            ("Cyan", CGColor(red: 0, green: 0.68, blue: 0.94, alpha: 1)),
            ("Magenta", CGColor(red: 0.93, green: 0, blue: 0.55, alpha: 1)),
            ("Yellow", CGColor(red: 1, green: 0.95, blue: 0, alpha: 1)),
            ("Red", CGColor(red: 0.9, green: 0.1, blue: 0.1, alpha: 1)),
            ("Green", CGColor(red: 0.1, green: 0.65, blue: 0.25, alpha: 1)),
            ("Blue", CGColor(red: 0.1, green: 0.2, blue: 0.8, alpha: 1)),
            ("Black", CGColor(gray: 0, alpha: 1)),
        ]
        let barWidth = width / CGFloat(colors.count)
        for (index, entry) in colors.enumerated() {
            let x = left + CGFloat(index) * barWidth
            context.setFillColor(entry.1)
            context.fill(CGRect(x: x, y: y, width: barWidth - 6, height: 36))
            text(entry.0, size: 8, gray: 0.3, at: CGPoint(x: x, y: y - 12))
        }

        // Fine lines
        y -= 62
        text("Fine lines", size: 12, bold: true, at: CGPoint(x: left, y: y))
        y -= 40
        context.setStrokeColor(CGColor(gray: 0, alpha: 1))
        var x = left
        var lineWidth: CGFloat = 0.25
        while x < left + width {
            context.setLineWidth(lineWidth)
            context.move(to: CGPoint(x: x, y: y))
            context.addLine(to: CGPoint(x: x, y: y + 30))
            context.strokePath()
            x += 6 + lineWidth * 3
            lineWidth = min(3, lineWidth + 0.06)
        }

        // Text sizes
        y -= 44
        text("Text", size: 12, bold: true, at: CGPoint(x: left, y: y))
        for size in [6, 8, 10, 12, 16, 22] as [CGFloat] {
            y -= size + 10
            text("The quick brown fox jumps over the lazy dog  0123456789", size: size, at: CGPoint(x: left, y: y))
        }

        y -= 46
        text("If every block above is clean and without white lines, the printer is fine.", size: 10, gray: 0.3, at: CGPoint(x: left, y: y))

        context.endPDFPage()
        context.closePDF()
        return data as Data
    }
}
