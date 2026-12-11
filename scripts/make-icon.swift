// EpsonOs Print - Copyright (c) 2026 CDAV.IO - https://github.com/CDAVIO/EpsonOs-Print
// Free. Not for sale and not for commercial use. License: PolyForm Noncommercial 1.0.0 (see LICENSE).

// Draws the app icon (a printer with a printed photo and a check mark on blue) and writes AppIcon.icns.
// The Apple mark is a trademark of Apple Inc. Run with ICON_MARK=mac to build the icon without it.
// Usage: swift scripts/make-icon.swift
import AppKit
import CoreGraphics
import CoreText
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let space = CGColorSpaceCreateDeviceRGB()
let context = CGContext(
    data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
)!

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [r, g, b, a])!
}
func rounded(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

// All drawing below uses a top-left origin, like a design tool.
context.translateBy(x: 0, y: CGFloat(size))
context.scaleBy(x: 1, y: -1)

func gradient(_ colors: [CGColor], _ stops: [CGFloat]? = nil) -> CGGradient {
    CGGradient(colorsSpace: space, colors: colors as CFArray, locations: stops)!
}
func polygon(_ points: [(CGFloat, CGFloat)]) -> CGPath {
    let path = CGMutablePath()
    path.move(to: CGPoint(x: points[0].0, y: points[0].1))
    for point in points.dropFirst() { path.addLine(to: CGPoint(x: point.0, y: point.1)) }
    path.closeSubpath()
    return path
}
func fill(_ path: CGPath, _ color: CGColor) {
    context.addPath(path)
    context.setFillColor(color)
    context.fillPath()
}
func fillLinear(_ path: CGPath, _ colors: [CGColor], from: CGPoint, to: CGPoint) {
    context.saveGState()
    context.addPath(path)
    context.clip()
    context.drawLinearGradient(gradient(colors), start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    context.restoreGState()
}
func shadowed(_ offset: CGFloat, _ blur: CGFloat, _ alpha: CGFloat, _ draw: () -> Void) {
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -offset), blur: blur, color: rgb(0, 0.04, 0.25, alpha))
    draw()
    context.restoreGState()
}

// Background: the macOS rounded square in deep blue.
let plate = CGRect(x: 100, y: 100, width: 824, height: 824)
let platePath = rounded(plate, 186)
shadowed(14, 34, 0.38) { fill(platePath, rgb(0.05, 0.25, 0.85)) }
fillLinear(
    platePath, [rgb(0.20, 0.62, 1.00), rgb(0.04, 0.36, 0.95), rgb(0.02, 0.20, 0.78)],
    from: CGPoint(x: 512, y: plate.minY), to: CGPoint(x: 512, y: plate.maxY)
)
context.saveGState()
context.addPath(platePath)
context.clip()
context.drawRadialGradient(
    gradient([rgb(1, 1, 1, 0.34), rgb(1, 1, 1, 0)]),
    startCenter: CGPoint(x: 512, y: 250), startRadius: 0, endCenter: CGPoint(x: 512, y: 250), endRadius: 430, options: []
)
context.restoreGState()
// thin light rim, like glass
context.saveGState()
context.addPath(rounded(plate.insetBy(dx: 3, dy: 3), 183))
context.setStrokeColor(rgb(1, 1, 1, 0.28))
context.setLineWidth(6)
context.strokePath()
context.restoreGState()

// Two light arcs: the Mac talks to the printer.
context.saveGState()
context.setStrokeColor(rgb(1, 1, 1, 0.92))
context.setLineWidth(11)
context.setLineCap(.round)
context.setShadow(offset: .zero, blur: 18, color: rgb(0.55, 0.85, 1, 0.9))
let arcCenter = CGPoint(x: 512, y: 560)
context.addArc(center: arcCenter, radius: 292, startAngle: .pi * 1.085, endAngle: .pi * 1.36, clockwise: false)
context.strokePath()
context.addArc(center: arcCenter, radius: 292, startAngle: .pi * 1.64, endAngle: .pi * 1.915, clockwise: false)
context.strokePath()
context.restoreGState()

// The mark above the printer. Default: the Apple mark from the system font, in white.
// Run with ICON_MARK=mac to draw a Mac display instead.
let useMacMark = ProcessInfo.processInfo.environment["ICON_MARK"] == "mac"
var appleGlyphPath: CGPath?
if !useMacMark {
    let font = CTFontCreateWithName("Helvetica" as CFString, 400, nil)
    var character: [UniChar] = [0xF8FF]
    var glyph: [CGGlyph] = [0]
    if CTFontGetGlyphsForCharacters(font, &character, &glyph, 1), let outline = CTFontCreatePathForGlyph(font, glyph[0], nil) {
        let box = outline.boundingBoxOfPath
        let scale = 236 / box.height
        // Fonts draw upwards; this canvas draws downwards. Flip, scale and centre above the printer.
        var transform = CGAffineTransform(translationX: 512 - box.midX * scale, y: 414 + box.minY * scale).scaledBy(x: scale, y: -scale)
        appleGlyphPath = outline.copy(using: &transform)
    }
}
if let mark = appleGlyphPath {
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -8), blur: 26, color: rgb(0, 0.10, 0.45, 0.45))
    fill(mark, rgb(1, 1, 1))
    context.restoreGState()
    fillLinear(mark, [rgb(1, 1, 1), rgb(0.86, 0.93, 1.00)], from: CGPoint(x: 512, y: 180), to: CGPoint(x: 512, y: 414))
} else {
    // The Mac: a white display on a stand.
    shadowed(8, 20, 0.35) {
        fill(polygon([(480, 352), (544, 352), (556, 398), (468, 398)]), rgb(0.86, 0.90, 0.97))
        fill(rounded(CGRect(x: 438, y: 392, width: 148, height: 18), 9), rgb(1, 1, 1))
        fill(rounded(CGRect(x: 392, y: 196, width: 240, height: 164), 22), rgb(1, 1, 1))
    }
    let screen = CGRect(x: 406, y: 210, width: 212, height: 118)
    fillLinear(
        rounded(screen, 10), [rgb(0.30, 0.70, 1.00), rgb(0.06, 0.38, 0.95)],
        from: CGPoint(x: screen.minX, y: screen.minY), to: CGPoint(x: screen.maxX, y: screen.maxY)
    )
    // a small page on the screen
    fill(rounded(CGRect(x: 484, y: 228, width: 56, height: 74), 5), rgb(1, 1, 1, 0.95))
    for row in 0..<4 {
        fill(rounded(CGRect(x: 494, y: 242 + CGFloat(row) * 13, width: row == 3 ? 22 : 36, height: 5), 2.5), rgb(0.06, 0.38, 0.95, 0.75))
    }
}

// The printer: a dark body with a lid, a front panel and an output tray.
shadowed(18, 34, 0.50) {
    fill(rounded(CGRect(x: 150, y: 470, width: 724, height: 250), 34), rgb(0.13, 0.14, 0.19))
}
// lid on top
fillLinear(
    polygon([(296, 432), (728, 432), (752, 474), (272, 474)]), [rgb(0.34, 0.36, 0.44), rgb(0.22, 0.23, 0.30)],
    from: CGPoint(x: 512, y: 432), to: CGPoint(x: 512, y: 474)
)
// body
let bodyPath = rounded(CGRect(x: 150, y: 470, width: 724, height: 250), 34)
fillLinear(bodyPath, [rgb(0.25, 0.26, 0.33), rgb(0.12, 0.13, 0.18)], from: CGPoint(x: 512, y: 470), to: CGPoint(x: 512, y: 720))
// top surface light
context.saveGState()
context.addPath(bodyPath)
context.clip()
context.drawLinearGradient(
    gradient([rgb(1, 1, 1, 0.20), rgb(1, 1, 1, 0)]),
    start: CGPoint(x: 512, y: 470), end: CGPoint(x: 512, y: 520), options: []
)
context.restoreGState()
// paper slot on top
fill(rounded(CGRect(x: 392, y: 486, width: 240, height: 16), 8), rgb(0.05, 0.05, 0.08))
// front panel
fillLinear(
    rounded(CGRect(x: 262, y: 520, width: 500, height: 118), 10), [rgb(0.21, 0.22, 0.29), rgb(0.15, 0.16, 0.21)],
    from: CGPoint(x: 512, y: 520), to: CGPoint(x: 512, y: 638)
)
// small light bar on the panel
fill(rounded(CGRect(x: 452, y: 572, width: 120, height: 12), 6), rgb(0.80, 0.84, 0.92, 0.85))
// power button with a blue ring
context.saveGState()
context.setShadow(offset: .zero, blur: 14, color: rgb(0.30, 0.65, 1, 0.95))
context.setStrokeColor(rgb(0.35, 0.68, 1))
context.setLineWidth(6)
context.strokeEllipse(in: CGRect(x: 188, y: 560, width: 40, height: 40))
context.restoreGState()
fill(rounded(CGRect(x: 206, y: 568, width: 4, height: 13), 2), rgb(0.75, 0.88, 1))
// output opening and tray
fill(rounded(CGRect(x: 262, y: 648, width: 500, height: 72), 8), rgb(0.04, 0.04, 0.07))
shadowed(8, 14, 0.35) {
    fill(polygon([(250, 742), (300, 700), (724, 700), (774, 742), (774, 762), (250, 762)]), rgb(0.10, 0.11, 0.15))
}

// The printed photo coming out.
let photo = polygon([(326, 660), (698, 660), (760, 812), (264, 812)])
shadowed(10, 18, 0.40) { fill(photo, rgb(1, 1, 1)) }
context.saveGState()
context.addPath(polygon([(340, 674), (684, 674), (734, 796), (290, 796)]))
context.clip()
// sky
context.drawLinearGradient(
    gradient([rgb(0.20, 0.52, 0.95), rgb(0.62, 0.84, 1.00)]),
    start: CGPoint(x: 512, y: 674), end: CGPoint(x: 512, y: 742), options: [.drawsAfterEndLocation]
)
// clouds
fill(rounded(CGRect(x: 368, y: 690, width: 70, height: 12), 6), rgb(1, 1, 1, 0.85))
fill(rounded(CGRect(x: 600, y: 698, width: 54, height: 10), 5), rgb(1, 1, 1, 0.80))
// mountains with snow
fill(polygon([(300, 760), (410, 700), (470, 732), (540, 690), (640, 744), (740, 716), (760, 760)]), rgb(0.48, 0.50, 0.60))
fill(polygon([(388, 712), (410, 700), (436, 714), (420, 720), (406, 714)]), rgb(1, 1, 1, 0.95))
fill(polygon([(516, 704), (540, 690), (572, 708), (552, 714), (538, 706)]), rgb(1, 1, 1, 0.95))
// forest
fill(polygon([(280, 772), (330, 744), (400, 754), (470, 740), (560, 752), (650, 738), (750, 756), (750, 776)]), rgb(0.10, 0.45, 0.24))
// lake
context.drawLinearGradient(
    gradient([rgb(0.16, 0.56, 0.86), rgb(0.06, 0.34, 0.70)]),
    start: CGPoint(x: 512, y: 768), end: CGPoint(x: 512, y: 800), options: [.drawsAfterEndLocation]
)
fill(rounded(CGRect(x: 380, y: 778, width: 120, height: 4), 2), rgb(1, 1, 1, 0.45))
fill(rounded(CGRect(x: 540, y: 786, width: 90, height: 4), 2), rgb(1, 1, 1, 0.35))
context.restoreGState()

// The badge: a white ring with a check mark. Print complete.
let badge = CGRect(x: 664, y: 664, width: 236, height: 236)
shadowed(10, 22, 0.50) { fill(CGPath(ellipseIn: badge, transform: nil), rgb(1, 1, 1)) }
let inner = badge.insetBy(dx: 13, dy: 13)
fillLinear(
    CGPath(ellipseIn: inner, transform: nil), [rgb(0.16, 0.52, 1.00), rgb(0.03, 0.20, 0.72)],
    from: CGPoint(x: inner.midX, y: inner.minY), to: CGPoint(x: inner.midX, y: inner.maxY)
)
context.saveGState()
context.setStrokeColor(rgb(1, 1, 1))
context.setLineWidth(27)
context.setLineCap(.round)
context.setLineJoin(.round)
context.move(to: CGPoint(x: 728, y: 786))
context.addLine(to: CGPoint(x: 766, y: 826))
context.addLine(to: CGPoint(x: 840, y: 740))
context.strokePath()
context.restoreGState()

let image = context.makeImage()!
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let iconset = root.appendingPathComponent("build/AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try! FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

func write(_ pixels: Int, _ name: String) {
    let scaled = CGContext(
        data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    scaled.interpolationQuality = .high
    scaled.draw(image, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
    let url = iconset.appendingPathComponent(name)
    let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, scaled.makeImage()!, nil)
    CGImageDestinationFinalize(destination)
}

for base in [16, 32, 128, 256, 512] {
    write(base, "icon_\(base)x\(base).png")
    write(base * 2, "icon_\(base)x\(base)@2x.png")
}
try? FileManager.default.createDirectory(at: root.appendingPathComponent("docs/images"), withIntermediateDirectories: true)
try? FileManager.default.removeItem(at: root.appendingPathComponent("docs/images/icon.png"))
try! FileManager.default.copyItem(
    at: iconset.appendingPathComponent("icon_256x256@2x.png"),
    to: root.appendingPathComponent("docs/images/icon.png")
)

let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconset.path, "-o", root.appendingPathComponent("Resources/AppIcon.icns").path]
try! task.run()
task.waitUntilExit()
print(task.terminationStatus == 0 ? "Resources/AppIcon.icns written" : "iconutil failed")
