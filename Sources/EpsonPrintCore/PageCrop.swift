// EpsonOs Print - Copyright (c) 2026 CDAV.IO - https://github.com/CDAVIO/EpsonOs-Print
// Free. Not for sale and not for commercial use. License: PolyForm Noncommercial 1.0.0 (see LICENSE).

import Foundation
import CoreGraphics
import ImageIO

/// How one scanned page is turned and cut before it is saved.
/// The scanned picture itself is never changed, so every edit can be undone.
public struct PageEdit: Equatable, Sendable {
    /// Quarter turns to the right (0, 1, 2 or 3).
    public var quarterTurns: Int
    /// A small turn to the right, in degrees. Makes a crooked page straight.
    public var straighten: Double
    /// The part to keep, as fractions of the turned page. 0,0 is the top left corner.
    public var cropX: Double
    public var cropY: Double
    public var cropWidth: Double
    public var cropHeight: Double

    public init(quarterTurns: Int = 0, straighten: Double = 0, crop: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1)) {
        self.quarterTurns = ((quarterTurns % 4) + 4) % 4
        self.straighten = straighten
        let fixed = PageEdit.clamp(crop)
        cropX = Double(fixed.minX)
        cropY = Double(fixed.minY)
        cropWidth = Double(fixed.width)
        cropHeight = Double(fixed.height)
    }

    public static let none = PageEdit()

    public var crop: CGRect {
        get { CGRect(x: cropX, y: cropY, width: cropWidth, height: cropHeight) }
        set {
            let fixed = PageEdit.clamp(newValue)
            cropX = Double(fixed.minX)
            cropY = Double(fixed.minY)
            cropWidth = Double(fixed.width)
            cropHeight = Double(fixed.height)
        }
    }

    /// True when the whole page is kept and nothing is turned.
    public var isIdentity: Bool {
        quarterTurns == 0 && abs(straighten) < 0.01 && isFullPage
    }

    public var isFullPage: Bool {
        cropX < 0.001 && cropY < 0.001 && cropWidth > 0.999 && cropHeight > 0.999
    }

    /// The same edit after the page is turned one quarter to the right or to the left.
    public func turned(right: Bool) -> PageEdit {
        var next = self
        next.quarterTurns = ((quarterTurns + (right ? 1 : 3)) % 4)
        next.straighten = 0
        if right {
            next.crop = CGRect(x: 1 - cropY - cropHeight, y: cropX, width: cropHeight, height: cropWidth)
        } else {
            next.crop = CGRect(x: cropY, y: 1 - cropX - cropWidth, width: cropHeight, height: cropWidth)
        }
        return next
    }

    static func clamp(_ rect: CGRect) -> CGRect {
        let source = rect.standardized
        let minX = min(max(0, Double(source.minX)), 0.99)
        let minY = min(max(0, Double(source.minY)), 0.99)
        let maxX = max(min(1, Double(source.maxX)), minX + 0.01)
        let maxY = max(min(1, Double(source.maxY)), minY + 0.01)
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}

/// Finds the paper on the scanner glass, makes it straight and cuts away the empty glass.
public enum PageCropper {
    public static let straightenLimit = 20.0

    public static func decode(_ jpeg: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// Size of the page in pixels after the quarter turns, before the cut.
    public static func turnedSize(of image: CGImage, quarterTurns: Int) -> (width: Int, height: Int) {
        quarterTurns % 2 == 0 ? (image.width, image.height) : (image.height, image.width)
    }

    /// Draws the page with the edit applied. `maxPixel` makes a smaller picture for the screen.
    public static func render(image: CGImage, edit: PageEdit, maxPixel: Int? = nil) -> CGImage? {
        let imageWidth = Double(image.width)
        let imageHeight = Double(image.height)
        guard imageWidth > 0, imageHeight > 0 else { return nil }
        let quarter = ((edit.quarterTurns % 4) + 4) % 4
        let baseWidth = quarter % 2 == 0 ? imageWidth : imageHeight
        let baseHeight = quarter % 2 == 0 ? imageHeight : imageWidth

        let crop = edit.crop
        let cropX = Double(crop.minX) * baseWidth
        let cropY = Double(crop.minY) * baseHeight
        let cropWidth = max(1, Double(crop.width) * baseWidth)
        let cropHeight = max(1, Double(crop.height) * baseHeight)

        var scale = 1.0
        if let maxPixel, max(cropWidth, cropHeight) > Double(maxPixel) {
            scale = Double(maxPixel) / max(cropWidth, cropHeight)
        }
        let outWidth = max(1, Int((cropWidth * scale).rounded()))
        let outHeight = max(1, Int((cropHeight * scale).rounded()))

        let gray = image.colorSpace?.model == .monochrome
        guard let context = CGContext(
            data: nil, width: outWidth, height: outHeight, bitsPerComponent: 8, bytesPerRow: 0,
            space: gray ? CGColorSpaceCreateDeviceGray() : CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: gray ? CGImageAlphaInfo.none.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: outWidth, height: outHeight))

        // The drawing space has its origin at the bottom left, the crop is measured from the top left.
        context.scaleBy(x: Double(outWidth) / cropWidth, y: Double(outHeight) / cropHeight)
        context.translateBy(x: -cropX, y: -(baseHeight - cropY - cropHeight))
        context.translateBy(x: baseWidth / 2, y: baseHeight / 2)
        context.rotate(by: -(edit.straighten * .pi / 180 + Double(quarter) * .pi / 2))
        context.draw(image, in: CGRect(x: -imageWidth / 2, y: -imageHeight / 2, width: imageWidth, height: imageHeight))
        return context.makeImage()
    }

    /// Applies the edit to a scanned page and returns the new page. Returns the page itself when nothing changes.
    public static func apply(_ edit: PageEdit, to page: ScannedPage, quality: Int = 92) -> ScannedPage? {
        if edit.isIdentity { return page }
        guard let image = decode(page.jpeg),
              let result = render(image: image, edit: edit),
              let jpeg = ImageTools.encodeJPEG(image: result, dpi: page.dpi, quality: quality)
        else { return nil }
        return ScannedPage(
            jpeg: jpeg, pixelWidth: result.width, pixelHeight: result.height, dpi: page.dpi, isGray: page.isGray
        )
    }

    /// Finds the paper on a scanned page. Returns nil when no clear paper is found,
    /// so a normal full page is left as it is.
    public static func detect(page: ScannedPage, quarterTurns: Int = 0) -> PageEdit? {
        guard let image = decode(page.jpeg) else { return nil }
        return detect(image: image, quarterTurns: quarterTurns)
    }

    public static func detect(image: CGImage, quarterTurns: Int = 0) -> PageEdit? {
        let turnOnly = PageEdit(quarterTurns: quarterTurns)
        guard let small = render(image: image, edit: turnOnly, maxPixel: 480) else { return nil }
        let width = small.width
        let height = small.height
        guard width >= 40, height >= 40 else { return nil }

        // Read the small picture as plain RGB numbers.
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else { return false }
            context.draw(small, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }

        // The color of the empty glass (the white cover) is the middle color of the outer band.
        let band = max(3, min(width, height) * 3 / 100)
        var reds: [UInt8] = []
        var greens: [UInt8] = []
        var blues: [UInt8] = []
        for y in 0..<height {
            for x in 0..<width where x < band || y < band || x >= width - band || y >= height - band {
                let index = (y * width + x) * 4
                reds.append(pixels[index])
                greens.append(pixels[index + 1])
                blues.append(pixels[index + 2])
            }
        }
        let backRed = Int(median(&reds))
        let backGreen = Int(median(&greens))
        let backBlue = Int(median(&blues))

        var difference = [UInt8](repeating: 0, count: width * height)
        for index in 0..<(width * height) {
            let red = abs(Int(pixels[index * 4]) - backRed)
            let green = abs(Int(pixels[index * 4 + 1]) - backGreen)
            let blue = abs(Int(pixels[index * 4 + 2]) - backBlue)
            difference[index] = UInt8(min(255, max(red, green, blue)))
        }
        // How much the empty glass itself varies decides how different a paper pixel must be.
        var bandDifference: [UInt8] = []
        for y in 0..<height {
            for x in 0..<width where x < band || y < band || x >= width - band || y >= height - band {
                bandDifference.append(difference[y * width + x])
            }
        }
        let noise = Int(median(&bandDifference))
        let threshold = UInt8(min(90, max(14, noise * 4 + 8)))

        var mask = [Bool](repeating: false, count: width * height)
        for index in 0..<(width * height) { mask[index] = difference[index] > threshold }

        // Remove thin lines (the shadow at the edge of the glass, dust, text) and keep big areas.
        let radius = max(2, min(width, height) / 70)
        let opened = dilate(erode(mask, width: width, height: height, radius: radius), width: width, height: height, radius: radius)

        guard let component = largestComponent(opened, width: width, height: height) else { return nil }
        let total = width * height
        guard component.count >= total * 4 / 100 else { return nil }

        // Points on the outline of the paper.
        var inside = [Bool](repeating: false, count: total)
        for index in component { inside[index] = true }
        var outlineX: [Double] = []
        var outlineY: [Double] = []
        let centerX = Double(width) / 2
        let centerY = Double(height) / 2
        for index in component {
            let x = index % width
            let y = index / width
            let edge = x == 0 || y == 0 || x == width - 1 || y == height - 1
                || !inside[index - 1] || !inside[index + 1] || !inside[index - width] || !inside[index + width]
            if edge {
                outlineX.append(Double(x) + 0.5 - centerX)
                outlineY.append(Double(y) + 0.5 - centerY)
            }
        }
        guard outlineX.count >= 20 else { return nil }

        // Try small turns and keep the one where the paper fits the smallest upright box.
        func box(_ degrees: Double) -> (minX: Double, maxX: Double, minY: Double, maxY: Double, area: Double) {
            let angle = degrees * .pi / 180
            let cosine = cos(angle)
            let sine = sin(angle)
            var turnedX = [Double](repeating: 0, count: outlineX.count)
            var turnedY = [Double](repeating: 0, count: outlineX.count)
            for index in 0..<outlineX.count {
                turnedX[index] = outlineX[index] * cosine - outlineY[index] * sine
                turnedY[index] = outlineX[index] * sine + outlineY[index] * cosine
            }
            turnedX.sort()
            turnedY.sort()
            let skip = max(0, turnedX.count / 100)
            let minX = turnedX[skip]
            let maxX = turnedX[turnedX.count - 1 - skip]
            let minY = turnedY[skip]
            let maxY = turnedY[turnedY.count - 1 - skip]
            return (minX, maxX, minY, maxY, (maxX - minX) * (maxY - minY))
        }
        var bestAngle = 0.0
        var best = box(0)
        var angle = -straightenLimit
        while angle <= straightenLimit {
            let candidate = box(angle)
            if candidate.area < best.area - 1e-9 { best = candidate; bestAngle = angle }
            angle += 0.5
        }
        let coarse = bestAngle
        angle = coarse - 0.5
        while angle <= coarse + 0.5 {
            let candidate = box(angle)
            if candidate.area < best.area - 1e-9 { best = candidate; bestAngle = angle }
            angle += 0.05
        }
        if abs(bestAngle) < 0.15 {
            bestAngle = 0
            best = box(0)
        }

        // The paper must fill its box. Text or a logo on a full white page does not.
        guard best.area > 0, Double(component.count) / best.area >= 0.6 else { return nil }

        // Cut a hair inside the edge so no white line or shadow stays.
        let inset = 1.5
        let minX = max(0, best.minX + centerX + inset)
        let maxX = min(Double(width), best.maxX + centerX - inset)
        let minY = max(0, best.minY + centerY + inset)
        let maxY = min(Double(height), best.maxY + centerY - inset)
        guard maxX - minX >= Double(width) * 0.08, maxY - minY >= Double(height) * 0.08 else { return nil }

        // Outside the box there must be only empty glass. If there is more printing there,
        // the box is a picture on a bigger page and the page stays whole.
        let angleRadians = bestAngle * .pi / 180
        let cosine = cos(angleRadians)
        let sine = sin(angleRadians)
        var outsideCount = 0
        var outsideMarked = 0
        let margin = Double(radius) + 2
        for y in band..<(height - band) {
            for x in band..<(width - band) {
                let dx = Double(x) + 0.5 - centerX
                let dy = Double(y) + 0.5 - centerY
                let turnedX = dx * cosine - dy * sine + centerX
                let turnedY = dx * sine + dy * cosine + centerY
                if turnedX < minX - margin || turnedX > maxX + margin || turnedY < minY - margin || turnedY > maxY + margin {
                    outsideCount += 1
                    if mask[y * width + x] { outsideMarked += 1 }
                }
            }
        }
        if outsideCount > 0, Double(outsideMarked) / Double(outsideCount) > 0.02 { return nil }

        let crop = CGRect(
            x: minX / Double(width), y: minY / Double(height),
            width: (maxX - minX) / Double(width), height: (maxY - minY) / Double(height)
        )
        let edit = PageEdit(quarterTurns: quarterTurns, straighten: bestAngle, crop: crop)
        // Nothing to cut and nothing to turn: leave the page alone.
        if bestAngle == 0, edit.cropWidth > 0.96, edit.cropHeight > 0.96 { return nil }
        return edit
    }

    // MARK: Small picture tools

    private static func median(_ values: inout [UInt8]) -> UInt8 {
        guard !values.isEmpty else { return 255 }
        values.sort()
        return values[values.count / 2]
    }

    /// Sum table: the number of marked pixels in any box can be read in one step.
    private static func sums(_ mask: [Bool], width: Int, height: Int) -> [Int32] {
        var table = [Int32](repeating: 0, count: (width + 1) * (height + 1))
        for y in 0..<height {
            var row: Int32 = 0
            for x in 0..<width {
                if mask[y * width + x] { row += 1 }
                table[(y + 1) * (width + 1) + x + 1] = table[y * (width + 1) + x + 1] + row
            }
        }
        return table
    }

    private static func count(_ table: [Int32], width: Int, x0: Int, y0: Int, x1: Int, y1: Int) -> Int32 {
        let stride = width + 1
        return table[y1 * stride + x1] - table[y0 * stride + x1] - table[y1 * stride + x0] + table[y0 * stride + x0]
    }

    /// Keeps a pixel only when every pixel around it is marked.
    private static func erode(_ mask: [Bool], width: Int, height: Int, radius: Int) -> [Bool] {
        let table = sums(mask, width: width, height: height)
        var result = [Bool](repeating: false, count: mask.count)
        let full = Int32((2 * radius + 1) * (2 * radius + 1))
        guard width > 2 * radius, height > 2 * radius else { return result }
        for y in radius..<(height - radius) {
            for x in radius..<(width - radius) {
                let marked = count(table, width: width, x0: x - radius, y0: y - radius, x1: x + radius + 1, y1: y + radius + 1)
                result[y * width + x] = marked == full
            }
        }
        return result
    }

    /// Marks a pixel when any pixel around it is marked.
    private static func dilate(_ mask: [Bool], width: Int, height: Int, radius: Int) -> [Bool] {
        let table = sums(mask, width: width, height: height)
        var result = [Bool](repeating: false, count: mask.count)
        for y in 0..<height {
            for x in 0..<width {
                let marked = count(
                    table, width: width,
                    x0: max(0, x - radius), y0: max(0, y - radius),
                    x1: min(width, x + radius + 1), y1: min(height, y + radius + 1)
                )
                result[y * width + x] = marked > 0
            }
        }
        return result
    }

    /// The biggest group of marked pixels that touch each other.
    private static func largestComponent(_ mask: [Bool], width: Int, height: Int) -> [Int]? {
        var seen = [Bool](repeating: false, count: mask.count)
        var best: [Int] = []
        var stack: [Int] = []
        for start in 0..<mask.count where mask[start] && !seen[start] {
            var group: [Int] = []
            stack.removeAll(keepingCapacity: true)
            stack.append(start)
            seen[start] = true
            while let index = stack.popLast() {
                group.append(index)
                let x = index % width
                let y = index / width
                if x > 0, mask[index - 1], !seen[index - 1] { seen[index - 1] = true; stack.append(index - 1) }
                if x < width - 1, mask[index + 1], !seen[index + 1] { seen[index + 1] = true; stack.append(index + 1) }
                if y > 0, mask[index - width], !seen[index - width] { seen[index - width] = true; stack.append(index - width) }
                if y < height - 1, mask[index + width], !seen[index + width] { seen[index + width] = true; stack.append(index + width) }
            }
            if group.count > best.count { best = group }
        }
        return best.isEmpty ? nil : best
    }
}
