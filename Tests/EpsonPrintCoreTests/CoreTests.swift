// EpsonOs Print - Copyright (c) 2026 CDAV.IO - https://github.com/CDAVIO/EpsonOs-Print
// Free. Not for sale and not for commercial use. License: PolyForm Noncommercial 1.0.0 (see LICENSE).

import XCTest
import CoreGraphics
import ImageIO
import PDFKit
@testable import EpsonPrintCore

final class EpsonProtocolTests: XCTestCase {
    private func scan(
        _ behavior: MockEpsonScanner.Behavior,
        settings: ScanSettings = ScanSettings(color: .color, dpi: 100, area: .idCard)
    ) throws -> (ScannedPage, MockEpsonScanner) {
        let mock = try MockEpsonScanner(behavior: behavior)
        defer { mock.stop() }
        let scanner = ESCI2Scanner(host: "127.0.0.1", port: mock.port)
        let page = try scanner.scan(settings: settings, progress: { _ in }, isCancelled: { false })
        return (page, mock)
    }

    func testRawColorScan() throws {
        let (page, mock) = try scan(.init())
        // 95 mm at 100 dpi = 374 px, rounded down to a multiple of 8 = 368
        XCTAssertEqual(page.pixelWidth, 368)
        XCTAssertEqual(page.pixelHeight, 252)
        XCTAssertFalse(page.isGray)
        XCTAssertEqual(page.dpi, 100)
        let info = try XCTUnwrap(JPEGInfo(data: page.jpeg))
        XCTAssertEqual(info.width, 368)
        XCTAssertEqual(info.components, 3)
        XCTAssertEqual(mock.commands, ["INFO", "CAPA", "PARA", "TRDT"] + Array(repeating: "IMG ", count: mock.commands.filter { $0 == "IMG " }.count) + ["FIN "])
        XCTAssertTrue(mock.unlocked)
    }

    func testRawGrayScanWithPaddingBytes() throws {
        var behavior = MockEpsonScanner.Behavior()
        behavior.dummyBytes = 5
        let (page, _) = try scan(behavior, settings: ScanSettings(color: .gray, dpi: 100, area: .idCard))
        XCTAssertTrue(page.isGray)
        XCTAssertEqual(page.pixelWidth, 368)
        XCTAssertEqual(page.pixelHeight, 252)
        // The padding bytes (0xEE) must be gone: the left edge stays dark, the right edge bright.
        let stats = try XCTUnwrap(ImageTools.brightnessStats(jpeg: page.jpeg))
        XCTAssertEqual(stats.mean, 0.5, accuracy: 0.05)
    }

    func testJPEGScan() throws {
        var behavior = MockEpsonScanner.Behavior()
        behavior.supportsJPEG = true
        let (page, mock) = try scan(behavior)
        XCTAssertEqual(page.pixelWidth, 368)
        XCTAssertEqual(page.pixelHeight, 252)
        let text = String(decoding: try XCTUnwrap(mock.receivedParameters.first), as: UTF8.self)
        XCTAssertTrue(text.contains("#FMTJPG #JPGd090"))
        XCTAssertTrue(text.contains("#RSMd100#RSSd100"))
        XCTAssertTrue(text.contains("#ACQi0000000i0000000i0000368i0000252"))
    }

    func testBusyScannerIsRetried() throws {
        var behavior = MockEpsonScanner.Behavior()
        behavior.busyReplies = 1
        let (page, _) = try scan(behavior)
        XCTAssertEqual(page.pixelWidth, 368)
    }

    func testToneCurveRefusedFallsBack() throws {
        var behavior = MockEpsonScanner.Behavior()
        behavior.refuseToneCurve = true
        let (page, mock) = try scan(behavior)
        XCTAssertEqual(page.pixelWidth, 368)
        XCTAssertEqual(mock.receivedParameters.count, 2)
    }

    func testCoverOpenError() throws {
        var behavior = MockEpsonScanner.Behavior()
        behavior.failWith = "FB  OPN "
        XCTAssertThrowsError(try scan(behavior)) { error in
            XCTAssertEqual(error as? ScanError, .coverOpen)
        }
    }

    func testCancelStopsScan() throws {
        let mock = try MockEpsonScanner()
        defer { mock.stop() }
        let scanner = ESCI2Scanner(host: "127.0.0.1", port: mock.port)
        XCTAssertThrowsError(
            try scanner.scan(settings: ScanSettings(dpi: 100, area: .idCard), progress: { _ in }, isCancelled: { true })
        ) { error in
            XCTAssertEqual(error as? ScanError, .cancelled)
        }
        XCTAssertTrue(mock.unlocked)
    }

    func testAreaIsLimitedToGlassSize() throws {
        var behavior = MockEpsonScanner.Behavior()
        behavior.maxWidth100 = 200
        behavior.maxHeight100 = 150
        let (page, _) = try scan(behavior, settings: ScanSettings(color: .gray, dpi: 100, area: .a4))
        XCTAssertEqual(page.pixelWidth, 200)
        XCTAssertEqual(page.pixelHeight, 150)
    }

    func testCapabilities() throws {
        var behavior = MockEpsonScanner.Behavior()
        behavior.supportsJPEG = true
        let mock = try MockEpsonScanner(behavior: behavior)
        defer { mock.stop() }
        let caps = try ESCI2Scanner(host: "127.0.0.1", port: mock.port).capabilities()
        XCTAssertEqual(caps.model, "L3250 Series")
        XCTAssertEqual(caps.maxWidth100, 850)
        XCTAssertEqual(caps.maxHeight100, 1170)
        XCTAssertTrue(caps.supportsJPEG)
        XCTAssertTrue(caps.supportsRAW)
        XCTAssertEqual(caps.maxDPI, 1200)
        XCTAssertEqual(caps.alignment, 0)
    }

    func testNothingListeningGivesClearError() {
        let scanner = ESCI2Scanner(host: "127.0.0.1", port: 1)
        XCTAssertThrowsError(
            try scanner.scan(settings: ScanSettings(), progress: { _ in }, isCancelled: { false })
        ) { error in
            XCTAssertEqual(error as? ScanError, .cannotConnect("refused"))
        }
    }

    func testTokenParserSkipsBinaryValues() {
        var data = Data("#PRDh005A#B#C#FB AREAi0000850i0001170#GMTRED h100".utf8)
        data.append(Data(repeating: 0x23, count: 256)) // a curve made only of '#'
        data.append(Data("#parOK  #---#zzz".utf8))
        let tokens = ESCI2Codec.parseTokens(data)
        XCTAssertEqual(tokens.map(\.name), ["PRD", "FB ", "GMT", "par"])
        XCTAssertEqual(ESCI2Codec.decodeString(tokens[0].value), "A#B#C")
        XCTAssertEqual(ESCI2Codec.decodeNumbers(tokens[1].value.dropFirst(4)), [850, 1170])
        XCTAssertEqual(ESCI2Codec.decodeNumbers(Array("d300i0001200x00000ffh010".utf8)[...]), [300, 1200, 255, 16])
    }

    func testRequestHeader() {
        XCTAssertEqual(String(decoding: ESCI2Codec.requestHeader("FIN", payloadLength: 0), as: UTF8.self), "FIN x0000000")
        XCTAssertEqual(String(decoding: ESCI2Codec.requestHeader("PARA", payloadLength: 300), as: UTF8.self), "PARAx000012c")
    }

    func testToneCurve() {
        let curve = ESCI2Codec.toneCurve()
        XCTAssertEqual(curve.count, 256)
        XCTAssertEqual(curve[0], 0)
        XCTAssertEqual(curve[40], 0)
        XCTAssertEqual(curve[255], 255)
        XCTAssertEqual(curve[225], 255)
        XCTAssertTrue(zip(curve, curve.dropFirst()).allSatisfy { $0 <= $1 })
    }
}

/// The same scan flow against simulated scanners shaped like other Epson families.
final class OtherModelTests: XCTestCase {
    static let models = ["ET-2850 Series", "XP-4200 Series", "WF-2930 Series", "ET-15000 Series", "L1210 Mono"]

    func testEveryModelAnswersAndScans() throws {
        for model in OtherModelTests.models {
            let behavior = MockEpsonScanner.Behavior.profile(model)
            for color in [ColorMode.color, .gray] {
                for wanted in [150, 300] {
                    let mock = try MockEpsonScanner(behavior: behavior)
                    defer { mock.stop() }
                    let scanner = ESCI2Scanner(host: "127.0.0.1", port: mock.port)
                    let caps = try scanner.capabilities()
                    XCTAssertEqual(caps.model, model)
                    XCTAssertEqual(caps.supportsJPEG, behavior.supportsJPEG, model)
                    XCTAssertEqual(caps.supportsColor, !behavior.grayOnly, model)
                    XCTAssertEqual(caps.maxHeight100, behavior.maxHeight100, model)

                    let page = try scanner.scan(
                        settings: ScanSettings(color: color, dpi: wanted, area: .idCard),
                        progress: { _ in }, isCancelled: { false }
                    )
                    // The resolution is always one the scanner offers.
                    if let list = behavior.resolutions {
                        XCTAssertTrue(list.contains(page.dpi), "\(model) \(page.dpi)")
                    } else {
                        XCTAssertEqual(page.dpi, wanted, model)
                    }
                    // 95 x 64 mm card at that resolution, width on a multiple of 8.
                    let width = Int(95.0 / 25.4 * Double(page.dpi)) / 8 * 8
                    XCTAssertEqual(page.pixelWidth, width, model)
                    XCTAssertEqual(page.pixelHeight, Int((64.0 / 25.4 * Double(page.dpi)).rounded()), accuracy: 1, model)
                    XCTAssertEqual(page.isGray, color == .gray || behavior.grayOnly, model)
                    let info = try XCTUnwrap(JPEGInfo(data: page.jpeg), model)
                    XCTAssertEqual(info.width, page.pixelWidth, model)
                    XCTAssertEqual(info.components, page.isGray ? 1 : 3, model)
                    XCTAssertTrue(mock.unlocked, model)
                }
            }
        }
    }

    func testLongGlassAllowsLongPage() throws {
        let mock = try MockEpsonScanner(behavior: .profile("ET-15000 Series"))
        defer { mock.stop() }
        let caps = try ESCI2Scanner(host: "127.0.0.1", port: mock.port).capabilities()
        XCTAssertEqual(caps.maxHeight100, 1400)
        XCTAssertEqual(caps.alignment, 1)
    }

    func testNearestResolutionIsChosenFromList() throws {
        let mock = try MockEpsonScanner(behavior: .profile("WF-2930 Series"))
        defer { mock.stop() }
        let page = try ESCI2Scanner(host: "127.0.0.1", port: mock.port).scan(
            settings: ScanSettings(color: .gray, dpi: 150, area: .idCard),
            progress: { _ in }, isCancelled: { false }
        )
        XCTAssertTrue([100, 200].contains(page.dpi))
    }
}

final class AirScanTests: XCTestCase {
    func testCapabilitiesParser() throws {
        let caps = try XCTUnwrap(ESCLCapabilitiesParser().parse(Data(MockAirScanner.capabilities.utf8)))
        XCTAssertEqual(caps.model, "Test Printer 9000")
        XCTAssertEqual(caps.maxWidth100, 850)
        XCTAssertEqual(caps.maxHeight100, 1169)
        XCTAssertEqual(caps.dpiList, [100, 300, 600])
        XCTAssertTrue(caps.supportsColor)
        XCTAssertTrue(caps.supportsGray)
        XCTAssertEqual(caps.bestDPI(for: 200), 100)
        XCTAssertEqual(caps.bestDPI(for: 280), 300)
    }

    func testFullScan() throws {
        let mock = try MockAirScanner()
        defer { mock.stop() }
        let scanner = try XCTUnwrap(ESCLScanner(host: "127.0.0.1", port: mock.port, secure: false))
        let page = try scanner.scan(
            settings: ScanSettings(color: .gray, dpi: 300, area: .a4),
            progress: { _ in }, isCancelled: { false }
        )
        XCTAssertEqual(page.pixelWidth, 320)
        XCTAssertEqual(page.pixelHeight, 200)
        XCTAssertTrue(page.isGray)
        XCTAssertTrue(mock.lastSettings.contains("<scan:ColorMode>Grayscale8</scan:ColorMode>"))
        XCTAssertTrue(mock.lastSettings.contains("<pwg:Width>2480</pwg:Width>"))
        XCTAssertTrue(mock.lastSettings.contains("<pwg:Height>3507</pwg:Height>"))
        XCTAssertTrue(mock.lastSettings.contains("<pwg:Version>2.63</pwg:Version>"))
        XCTAssertTrue(mock.requests.contains { $0.hasPrefix("DELETE /eSCL/ScanJobs/7") })
    }

    func testFallbackFromEpsonToAirScan() throws {
        let mock = try MockAirScanner()
        defer { mock.stop() }
        let port = mock.port
        let factories: [() throws -> ScanBackend] = [
            { ESCI2Scanner(host: "127.0.0.1", port: 1) },
            { try XCTUnwrap(ESCLScanner(host: "127.0.0.1", port: port, secure: false)) },
        ]
        let page = try ScannerConnector.scan(
            using: factories, settings: ScanSettings(), progress: { _ in }, isCancelled: { false }
        )
        XCTAssertEqual(page.pixelWidth, 320)
    }

    func testNoScannerAtAll() {
        XCTAssertThrowsError(
            try ScannerConnector.scan(using: [], settings: ScanSettings(), progress: { _ in }, isCancelled: { false })
        ) { error in
            XCTAssertEqual(error as? ScanError, .scannerNotFound)
        }
    }
}

final class DocumentTests: XCTestCase {
    private func page(width: Int, height: Int, gray: Bool, dpi: Int = 300) throws -> ScannedPage {
        let channels = gray ? 1 : 3
        let raw = Data((0..<(width * height * channels)).map { UInt8($0 % 251) })
        let jpeg = try XCTUnwrap(ImageTools.encodeJPEG(raw: raw, width: width, height: height, gray: gray, dpi: dpi, quality: 85))
        return ScannedPage(jpeg: jpeg, pixelWidth: width, pixelHeight: height, dpi: dpi, isGray: gray)
    }

    func testJPEGHeaderReader() throws {
        let color = try page(width: 640, height: 480, gray: false)
        let gray = try page(width: 33, height: 77, gray: true)
        XCTAssertEqual(JPEGInfo(data: color.jpeg), try XCTUnwrap(JPEGInfo(data: color.jpeg)))
        XCTAssertEqual(JPEGInfo(data: color.jpeg)?.width, 640)
        XCTAssertEqual(JPEGInfo(data: color.jpeg)?.height, 480)
        XCTAssertEqual(JPEGInfo(data: color.jpeg)?.components, 3)
        XCTAssertEqual(JPEGInfo(data: gray.jpeg)?.width, 33)
        XCTAssertEqual(JPEGInfo(data: gray.jpeg)?.components, 1)
        XCTAssertNil(JPEGInfo(data: Data("not a picture".utf8)))
        XCTAssertNil(JPEGInfo(data: Data()))
    }

    func testPDFOpensWithEveryPage() throws {
        let pages = [
            try page(width: 2480, height: 3507, gray: false),
            try page(width: 1122, height: 756, gray: true),
        ]
        let data = PDFBuilder.document(pages: pages)
        let document = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertEqual(document.pageCount, 2)
        let first = try XCTUnwrap(document.page(at: 0)).bounds(for: .mediaBox)
        XCTAssertEqual(first.width, 595.2, accuracy: 0.5)
        XCTAssertEqual(first.height, 841.7, accuracy: 0.5)
        let second = try XCTUnwrap(document.page(at: 1)).bounds(for: .mediaBox)
        XCTAssertEqual(second.width, 269.3, accuracy: 0.5)

        // The page really draws: render it and check that it is not blank.
        let cg = try XCTUnwrap(CGPDFDocument(CGDataProvider(data: data as CFData)!))
        let pdfPage = try XCTUnwrap(cg.page(at: 1))
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 60, height: 84, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 60, height: 84))
        context.scaleBy(x: 60 / first.width, y: 84 / first.height)
        context.drawPDFPage(pdfPage)
        let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        let buffer = UnsafeBufferPointer(start: pixels, count: context.bytesPerRow * 84)
        XCTAssertTrue(buffer.contains { $0 < 200 }, "page looks blank")
    }

    func testIDCardSheetIsOneA4Page() throws {
        let side = try page(width: 1122, height: 756, gray: false)
        let data = PDFBuilder.idCardSheet(front: side, back: side)
        let document = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertEqual(document.pageCount, 1)
        let box = try XCTUnwrap(document.page(at: 0)).bounds(for: .mediaBox)
        XCTAssertEqual(box.width, 595.3, accuracy: 0.5)
        XCTAssertEqual(box.height, 841.9, accuracy: 0.5)
    }

    func testCopySheetsAndFitOnA4() throws {
        let scan = try page(width: 2480, height: 3507, gray: true)
        XCTAssertEqual(PDFDocument(data: PDFBuilder.copySheets(pages: [scan, scan]))?.pageCount, 2)
        let wide = try page(width: 800, height: 400, gray: false)
        let fitted = try XCTUnwrap(PDFDocument(data: PDFBuilder.fitOnA4(page: wide)))
        let box = try XCTUnwrap(fitted.page(at: 0)).bounds(for: .mediaBox)
        XCTAssertGreaterThan(box.width, box.height)
    }

    func testSavingNeverOverwrites() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("epsonprint-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let scan = try page(width: 200, height: 100, gray: true)
        let first = try ScanSaver.savePDF(pages: [scan], folder: folder, name: "Scan")
        let second = try ScanSaver.savePDF(pages: [scan], folder: folder, name: "Scan")
        XCTAssertEqual(first.lastPathComponent, "Scan.pdf")
        XCTAssertEqual(second.lastPathComponent, "Scan 2.pdf")
        let pictures = try ScanSaver.saveJPEGs(pages: [scan, scan], folder: folder, name: "Scan")
        XCTAssertEqual(pictures.map(\.lastPathComponent), ["Scan - 1.jpg", "Scan - 2.jpg"])
        XCTAssertThrowsError(try ScanSaver.savePDF(pages: [], folder: folder, name: "Empty"))
    }

    func testSaveToImpossibleFolderGivesError() throws {
        let scan = try page(width: 20, height: 10, gray: true)
        let folder = URL(fileURLWithPath: "/dev/null/nowhere")
        XCTAssertThrowsError(try ScanSaver.savePDF(pages: [scan], folder: folder, name: "Scan")) { error in
            guard case ScanError.saveFailed = error else { return XCTFail("wrong error \(error)") }
        }
    }
}

final class PrintServiceTests: XCTestCase {
    override func tearDown() {
        PrintService.runner = PrintService.runTool
    }

    func testParsers() {
        XCTAssertEqual(PrintService.parseDefault("system default destination: EPSON_L3250_Series\n"), "EPSON_L3250_Series")
        XCTAssertNil(PrintService.parseDefault("no system default destination\n"))
        XCTAssertEqual(
            PrintService.parseDeviceURIs("device for EPSON_L3250_Series: dnssd://EPSON%20L3250%20Series._ipps._tcp.local./?uuid=abc\ndevice for Other: usb://x\n"),
            ["EPSON_L3250_Series": "dnssd://EPSON%20L3250%20Series._ipps._tcp.local./?uuid=abc", "Other": "usb://x"]
        )
        let states = PrintService.parseStates(
            "printer A is idle.  enabled since Fri Dec 11 14:15:56 2026\n"
                + "printer B disabled since Fri Dec 11 14:15:56 2026 -\n\tPaused\n"
                + "printer C now printing C-12.  enabled since Fri Dec 11\n"
        )
        XCTAssertEqual(states["A"]?.0, .idle)
        XCTAssertEqual(states["B"]?.0, .paused)
        XCTAssertEqual(states["B"]?.1, "Paused")
        XCTAssertEqual(states["C"]?.0, .printing)
        XCTAssertEqual(PrintService.parseJobID("request id is EPSON_L3250_Series-12 (1 file(s))\n"), 12)
        XCTAssertEqual(PrintService.parseOption("printer-info", in: "copies=1 printer-info='EPSON L3250 Series' printer-state=3"), "EPSON L3250 Series")
        XCTAssertEqual(PrintService.parseOption("printer-state", in: "copies=1 printer-info='EPSON L3250 Series' printer-state=3"), "3")
    }

    func testQueueParser() {
        let text = """
        EPSON_L3250_Series is ready and printing
        Rank    Owner   Job     File(s)                         Total Size
        active  david   12      Copy black and white            1024 bytes
        1st     david   13      report final.pdf                204800 bytes
        """
        let jobs = PrintService.parseQueue(text, printer: "EPSON_L3250_Series")
        XCTAssertEqual(jobs.count, 2)
        XCTAssertEqual(jobs[0].id, 12)
        XCTAssertEqual(jobs[0].title, "Copy black and white")
        XCTAssertTrue(jobs[0].isActive)
        XCTAssertEqual(jobs[1].title, "report final.pdf")
        XCTAssertEqual(jobs[1].sizeBytes, 204800)
        XCTAssertTrue(PrintService.parseQueue("EPSON is ready\nno entries\n", printer: "x").isEmpty)
    }

    func testBlackAndWhiteUsesEpsonGrayscaleOption() {
        let listing = "EPIJ_Ink_/Grayscale: *1 0\nColorModel/ColorModel: *RGB Mono\nPageSize/Media Size: *A4 Letter\n"
        XCTAssertEqual(
            PrintService.monochromeOptions(fromListing: listing),
            ["print-color-mode=monochrome", "EPIJ_Ink_=0", "ColorModel=Mono"]
        )
        XCTAssertEqual(PrintService.monochromeOptions(fromListing: ""), ["print-color-mode=monochrome"])
    }

    func testPrintCommand() throws {
        var calls: [[String]] = []
        PrintService.runner = { tool, arguments in
            calls.append([tool] + arguments)
            if tool.hasSuffix("lpoptions") {
                return .init(status: 0, output: "EPIJ_Ink_/Grayscale: *1 0\n", errorOutput: "")
            }
            return .init(status: 0, output: "request id is P-7 (1 file(s))\n", errorOutput: "")
        }
        let job = try PrintService.printFile(
            URL(fileURLWithPath: "/tmp/a b.pdf"), printer: "P",
            options: PrintOptions(copies: 3, monochrome: true, title: "Copy")
        )
        XCTAssertEqual(job, 7)
        XCTAssertEqual(calls.last, [
            "/usr/bin/lp", "-d", "P", "-n", "3", "-t", "Copy", "-o", "media=A4",
            "-o", "print-color-mode=monochrome", "-o", "EPIJ_Ink_=0", "--", "/tmp/a b.pdf",
        ])

        PrintService.runner = { _, _ in .init(status: 1, output: "", errorOutput: "lp: The printer or class does not exist.\n") }
        XCTAssertThrowsError(try PrintService.printFile(URL(fileURLWithPath: "/tmp/x.pdf"), printer: "Nope", options: PrintOptions())) { error in
            XCTAssertEqual(error as? ScanError, .printFailed("lp: The printer or class does not exist."))
        }
    }
}

final class IPPTests: XCTestCase {
    func testRequestAndAnswer() {
        let request = IPPCodec.getPrinterAttributes(printerURI: "ipp://1.2.3.4:631/ipp/print", attributes: ["marker-names", "marker-levels"])
        XCTAssertEqual([UInt8](request.prefix(9)), [0x02, 0x00, 0x00, 0x0B, 0x00, 0x00, 0x00, 0x01, 0x01])
        XCTAssertEqual(request.last, 0x03)

        // Build an answer the way a printer does.
        var answer = Data([0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x04])
        func add(_ tag: UInt8, _ name: String, _ value: [UInt8]) {
            answer.append(tag)
            answer.append(contentsOf: [UInt8(name.utf8.count >> 8), UInt8(name.utf8.count & 0xff)])
            answer.append(contentsOf: Array(name.utf8))
            answer.append(contentsOf: [UInt8(value.count >> 8), UInt8(value.count & 0xff)])
            answer.append(contentsOf: value)
        }
        add(0x41, "printer-make-and-model", Array("EPSON L3250 Series".utf8))
        add(0x42, "marker-names", Array("Black ink".utf8))
        add(0x42, "", Array("Cyan ink".utf8))
        add(0x21, "marker-levels", [0, 0, 0, 80])
        add(0x21, "", [0xff, 0xff, 0xff, 0xfe]) // -2 = unknown
        add(0x42, "marker-colors", Array("#000000".utf8))
        add(0x42, "", Array("#00FFFF".utf8))
        add(0x44, "printer-state-reasons", Array("none".utf8))
        answer.append(0x03)

        let details = IPPCodec.details(from: IPPCodec.parse(answer))
        XCTAssertEqual(details.model, "EPSON L3250 Series")
        XCTAssertEqual(details.supplies.count, 2)
        XCTAssertEqual(details.supplies[0], SupplyLevel(name: "Black ink", percent: 80, colorHex: "#000000"))
        XCTAssertNil(details.supplies[1].percent)
        XCTAssertTrue(details.stateReasons.isEmpty)
        XCTAssertTrue(IPPCodec.parse(Data([1, 2, 3])).isEmpty)
    }

    func testPrinterAddressReading() {
        let service = PrinterLocator.bonjourService(deviceURI: "dnssd://EPSON%20L3250%20Series._ipps._tcp.local./?uuid=cfe92100")
        XCTAssertEqual(service?.name, "EPSON L3250 Series")
        XCTAssertEqual(service?.kind, .ippSecure)
        XCTAssertEqual(service?.domain, "local.")
        XCTAssertNil(PrinterLocator.bonjourService(deviceURI: "usb://EPSON/L3250"))
        XCTAssertEqual(
            PrinterLocator.directAddress(deviceURI: "ipp://192.168.1.5/ipp/print"),
            PrinterLocator.Address(host: "192.168.1.5", port: 631, secure: false, path: "/ipp/print")
        )
        XCTAssertNil(PrinterLocator.directAddress(deviceURI: "dnssd://x._ipps._tcp.local./"))
    }

    func testScannerGrouping() {
        let services = [
            NetworkService(name: "EPSON L3250 Series", kind: .epsonScan),
            NetworkService(name: "EPSON L3250 Series", kind: .ippSecure),
            NetworkService(name: "Office Printer", kind: .airScan),
            NetworkService(name: "Office Printer", kind: .airScanSecure),
        ]
        let scanners = NetworkBrowser.scanners(from: services)
        XCTAssertEqual(scanners.map(\.name), ["EPSON L3250 Series", "Office Printer"])
        XCTAssertEqual(scanners[0].kindLabel, "Epson network scan")
        XCTAssertEqual(scanners[1].services.count, 2)
        XCTAssertEqual(ScannerConnector.backends(for: scanners[1]).count, 2)
    }
}
