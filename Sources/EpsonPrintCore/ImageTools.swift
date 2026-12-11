// EpsonOs Print - Copyright (c) 2026 CDAV.IO - https://github.com/CDAVIO/EpsonOs-Print
// Free. Not for sale and not for commercial use. License: PolyForm Noncommercial 1.0.0 (see LICENSE).

import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// Size and colour type of a JPEG, read from its header only.
public struct JPEGInfo: Equatable {
    public let width: Int
    public let height: Int
    public let components: Int

    public init?(data: Data) {
        let bytes = [UInt8](data.prefix(1 << 20))
        guard bytes.count > 4, bytes[0] == 0xFF, bytes[1] == 0xD8 else { return nil }
        var i = 2
        while i + 3 < bytes.count {
            guard bytes[i] == 0xFF else { i += 1; continue }
            let marker = bytes[i + 1]
            if marker == 0xFF { i += 1; continue }
            if marker == 0xD8 || marker == 0x01 || (0xD0...0xD7).contains(marker) { i += 2; continue }
            let length = (Int(bytes[i + 2]) << 8) | Int(bytes[i + 3])
            let isFrame = (0xC0...0xCF).contains(marker) && marker != 0xC4 && marker != 0xC8 && marker != 0xCC
            if isFrame {
                guard i + 9 < bytes.count else { return nil }
                let h = (Int(bytes[i + 5]) << 8) | Int(bytes[i + 6])
                let w = (Int(bytes[i + 7]) << 8) | Int(bytes[i + 8])
                let c = Int(bytes[i + 9])
                guard w > 0, h > 0, c == 1 || c == 3 || c == 4 else { return nil }
                width = w
                height = h
                components = c
                return
            }
            if length < 2 { return nil }
            i += 2 + length
        }
        return nil
    }
}

public enum ImageTools {
    /// Turns raw scanner pixels (8 bit gray or 24 bit RGB) into a JPEG file.
    public static func encodeJPEG(raw: Data, width: Int, height: Int, gray: Bool, dpi: Int, quality: Int) -> Data? {
        let channels = gray ? 1 : 3
        guard width > 0, height > 0, raw.count >= width * height * channels else { return nil }
        guard let provider = CGDataProvider(data: raw as CFData) else { return nil }
        let space = gray ? CGColorSpaceCreateDeviceGray() : CGColorSpaceCreateDeviceRGB()
        guard let image = CGImage(
            width: width, height: height,
            bitsPerComponent: 8, bitsPerPixel: 8 * channels, bytesPerRow: width * channels,
            space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        ) else { return nil }
        return encodeJPEG(image: image, dpi: dpi, quality: quality)
    }

    public static func encodeJPEG(image: CGImage, dpi: Int, quality: Int) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output, UTType.jpeg.identifier as CFString, 1, nil
        ) else { return nil }
        let properties: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: Double(min(100, max(1, quality))) / 100.0,
            kCGImagePropertyDPIWidth: dpi,
            kCGImagePropertyDPIHeight: dpi,
        ]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }

    /// Opens any picture file (JPG, PNG, HEIC, TIFF...) and returns it as one JPEG page that fits A4.
    public static func pageFromImageFile(_ url: URL) -> ScannedPage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 4000,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        // Flatten onto white so transparent pictures do not print black.
        let width = image.width
        let height = image.height
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let flat = context.makeImage(), let jpeg = encodeJPEG(image: flat, dpi: 300, quality: 92) else { return nil }
        return ScannedPage(jpeg: jpeg, pixelWidth: width, pixelHeight: height, dpi: 300, isGray: false)
    }

    /// Mean brightness (0 = black, 1 = white) and how much the picture varies.
    /// Used by the self test to check a scan without showing it.
    public static func brightnessStats(jpeg: Data) -> (mean: Double, deviation: Double)? {
        guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 200,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let width = image.width
        let height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height)
        let ok: Bool = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard ok, !pixels.isEmpty else { return nil }
        let mean = pixels.reduce(0.0) { $0 + Double($1) } / Double(pixels.count) / 255.0
        let variance = pixels.reduce(0.0) { $0 + pow(Double($1) / 255.0 - mean, 2) } / Double(pixels.count)
        return (mean, variance.squareRoot())
    }
}

/// Writes PDF files directly. JPEG pages are stored as they are, so quality is never lost
/// and files stay small.
public enum PDFBuilder {
    public struct Placement {
        public var page: ScannedPage
        /// Position on the PDF page in points, origin at the bottom left.
        public var rect: CGRect
        public init(page: ScannedPage, rect: CGRect) {
            self.page = page
            self.rect = rect
        }
    }

    public struct Sheet {
        public var size: CGSize
        public var placements: [Placement]
        public init(size: CGSize, placements: [Placement]) {
            self.size = size
            self.placements = placements
        }
    }

    public static let a4 = CGSize(width: 595.276, height: 841.89)

    /// One PDF page per scan, each page as large as the scanned area.
    public static func document(pages: [ScannedPage]) -> Data {
        let sheets = pages.map { page in
            Sheet(
                size: CGSize(width: page.widthPoints, height: page.heightPoints),
                placements: [Placement(page: page, rect: CGRect(x: 0, y: 0, width: page.widthPoints, height: page.heightPoints))]
            )
        }
        return build(sheets: sheets)
    }

    /// Every scan on its own A4 sheet at real size, placed at the top left like a photocopier.
    public static func copySheets(pages: [ScannedPage]) -> Data {
        let sheets = pages.map { page -> Sheet in
            let scale = min(1.0, min(a4.width / page.widthPoints, a4.height / page.heightPoints))
            let w = page.widthPoints * scale
            let h = page.heightPoints * scale
            let rect = CGRect(x: 0, y: a4.height - h, width: w, height: h)
            return Sheet(size: a4, placements: [Placement(page: page, rect: rect)])
        }
        return build(sheets: sheets)
    }

    /// Both sides of an ID card on one A4 sheet, at real size, one under the other.
    public static func idCardSheet(front: ScannedPage, back: ScannedPage?) -> Data {
        var placements: [Placement] = []
        let gap = 28.0
        let top = a4.height - 90.0
        var y = top
        for page in [front, back].compactMap({ $0 }) {
            let w = min(page.widthPoints, a4.width - 80)
            let h = page.heightPoints * (w / page.widthPoints)
            let x = (a4.width - w) / 2
            y -= h
            placements.append(Placement(page: page, rect: CGRect(x: x, y: y, width: w, height: h)))
            y -= gap
        }
        return build(sheets: [Sheet(size: a4, placements: placements)])
    }

    /// A picture file placed on A4 with a small margin, turned if it is wide.
    public static func fitOnA4(page: ScannedPage) -> Data {
        let margin = 14.0
        let landscape = page.pixelWidth > page.pixelHeight
        let sheet = landscape ? CGSize(width: a4.height, height: a4.width) : a4
        let boxW = sheet.width - margin * 2
        let boxH = sheet.height - margin * 2
        let scale = min(boxW / Double(page.pixelWidth), boxH / Double(page.pixelHeight))
        let w = Double(page.pixelWidth) * scale
        let h = Double(page.pixelHeight) * scale
        let rect = CGRect(x: (sheet.width - w) / 2, y: (sheet.height - h) / 2, width: w, height: h)
        return build(sheets: [Sheet(size: sheet, placements: [Placement(page: page, rect: rect)])])
    }

    public static func build(sheets: [Sheet]) -> Data {
        var objects: [Data] = [] // object n is objects[n - 1]

        func reserve() -> Int {
            objects.append(Data())
            return objects.count
        }
        func number(_ value: Double) -> String {
            String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), value)
        }

        let catalogID = reserve()
        let pagesID = reserve()
        var pageIDs: [Int] = []

        for sheet in sheets {
            let pageID = reserve()
            let contentID = reserve()
            var resources = ""
            var content = ""
            for (index, placement) in sheet.placements.enumerated() {
                let imageID = reserve()
                let info = JPEGInfo(data: placement.page.jpeg)
                let components = info?.components ?? (placement.page.isGray ? 1 : 3)
                let space = components == 1 ? "/DeviceGray" : (components == 4 ? "/DeviceCMYK" : "/DeviceRGB")
                let pixelWidth = info?.width ?? placement.page.pixelWidth
                let pixelHeight = info?.height ?? placement.page.pixelHeight
                var object = Data(
                    ("<< /Type /XObject /Subtype /Image /Width \(pixelWidth) /Height \(pixelHeight) "
                        + "/ColorSpace \(space) /BitsPerComponent 8 /Filter /DCTDecode "
                        + "/Length \(placement.page.jpeg.count) >>\nstream\n").utf8
                )
                object.append(placement.page.jpeg)
                object.append(Data("\nendstream".utf8))
                objects[imageID - 1] = object

                resources += "/Im\(index) \(imageID) 0 R "
                let r = placement.rect
                content += "q \(number(r.width)) 0 0 \(number(r.height)) \(number(r.minX)) \(number(r.minY)) cm /Im\(index) Do Q\n"
            }
            objects[contentID - 1] = Data("<< /Length \(content.utf8.count) >>\nstream\n\(content)endstream".utf8)
            objects[pageID - 1] = Data(
                ("<< /Type /Page /Parent \(pagesID) 0 R "
                    + "/MediaBox [0 0 \(number(sheet.size.width)) \(number(sheet.size.height))] "
                    + "/Resources << /XObject << \(resources)>> >> /Contents \(contentID) 0 R >>").utf8
            )
            pageIDs.append(pageID)
        }

        let kids = pageIDs.map { "\($0) 0 R" }.joined(separator: " ")
        objects[catalogID - 1] = Data("<< /Type /Catalog /Pages \(pagesID) 0 R >>".utf8)
        objects[pagesID - 1] = Data("<< /Type /Pages /Kids [\(kids)] /Count \(pageIDs.count) >>".utf8)

        let infoID = reserve()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMddHHmmss"
        objects[infoID - 1] = Data(
            "<< /Producer (EpsonOs Print - CDAV.IO) /CreationDate (D:\(formatter.string(from: Date()))) >>".utf8
        )

        var pdf = Data("%PDF-1.4\n%\u{E2}\u{E3}\u{CF}\u{D3}\n".utf8)
        var offsets: [Int] = []
        for (index, object) in objects.enumerated() {
            offsets.append(pdf.count)
            pdf.append(Data("\(index + 1) 0 obj\n".utf8))
            pdf.append(object)
            pdf.append(Data("\nendobj\n".utf8))
        }
        let xref = pdf.count
        var table = "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n"
        for offset in offsets {
            table += String(format: "%010d 00000 n \n", offset)
        }
        table += "trailer\n<< /Size \(objects.count + 1) /Root \(catalogID) 0 R /Info \(infoID) 0 R >>\n"
        table += "startxref\n\(xref)\n%%EOF\n"
        pdf.append(Data(table.utf8))
        return pdf
    }
}

/// File names and saving.
public enum ScanSaver {
    public static func baseName(prefix: String = "Scan", date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return "\(prefix) \(formatter.string(from: date))"
    }

    /// A path that does not exist yet, so nothing is ever overwritten.
    public static func freeURL(folder: URL, name: String, ext: String) -> URL {
        var candidate = folder.appendingPathComponent("\(name).\(ext)")
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent("\(name) \(counter).\(ext)")
            counter += 1
        }
        return candidate
    }

    public static func savePDF(pages: [ScannedPage], folder: URL, name: String) throws -> URL {
        guard !pages.isEmpty else { throw ScanError.saveFailed("no pages") }
        try ensureFolder(folder)
        let url = freeURL(folder: folder, name: name, ext: "pdf")
        do {
            try PDFBuilder.document(pages: pages).write(to: url, options: .atomic)
        } catch {
            throw ScanError.saveFailed(error.localizedDescription)
        }
        return url
    }

    public static func saveJPEGs(pages: [ScannedPage], folder: URL, name: String) throws -> [URL] {
        guard !pages.isEmpty else { throw ScanError.saveFailed("no pages") }
        try ensureFolder(folder)
        var urls: [URL] = []
        for (index, page) in pages.enumerated() {
            let pageName = pages.count == 1 ? name : "\(name) - \(index + 1)"
            let url = freeURL(folder: folder, name: pageName, ext: "jpg")
            do {
                try page.jpeg.write(to: url, options: .atomic)
            } catch {
                throw ScanError.saveFailed(error.localizedDescription)
            }
            urls.append(url)
        }
        return urls
    }

    private static func ensureFolder(_ folder: URL) throws {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            throw ScanError.saveFailed(error.localizedDescription)
        }
    }
}
