// EpsonOs Print - Copyright (c) 2026 CDAV.IO - https://github.com/CDAVIO/EpsonOs-Print
// Free. Not for sale and not for commercial use. License: PolyForm Noncommercial 1.0.0 (see LICENSE).

import SwiftUI
import AppKit
import EpsonPrintCore

/// Draws the real app screens with example data (no real scans) and saves them as PNG files.
@MainActor
enum Screenshots {
    static func run(outputFolder: URL) {
        try? FileManager.default.createDirectory(at: outputFolder, withIntermediateDirectories: true)
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        // Glass is drawn by the system outside the view, so an offscreen picture cannot hold it.
        Theme.glassEnabled = false

        let suite = "io.cdav.epsonosprint.screenshots"
        UserDefaults.standard.removePersistentDomain(forName: suite)

        func makeState() -> AppState {
            let defaults = UserDefaults(suiteName: suite) ?? .standard
            defaults.removePersistentDomain(forName: suite)
            let state = AppState(demo: true, defaults: defaults)
            state.saveFolderPath = "/Users/you/Desktop"
            state.printers = [PrinterInfo(
                id: "EPSON_L3250_Series", displayName: "EPSON L3250 Series",
                deviceURI: "dnssd://EPSON%20L3250%20Series._ipps._tcp.local./", state: .idle, isDefault: true
            )]
            state.services = [NetworkService(name: "EPSON L3250 Series", kind: .epsonScan)]
            return state
        }

        let pageOne = PageItem(page: samplePage(seed: 1))
        let pageTwo = PageItem(page: samplePage(seed: 2))

        // A made-up paper lying a little crooked on the glass, for the crop pictures.
        let glassPage = sampleGlass()
        let glassEdit = PageCropper.detect(page: glassPage) ?? .none
        let glassItem = PageItem(
            original: glassPage, edit: glassEdit,
            edited: PageCropper.apply(glassEdit, to: glassPage) ?? glassPage
        )
        let glassPicture = PageCropper.decode(glassPage.jpeg)

        var scenes: [(String, NSAppearance.Name, (AppState) -> Void)] = []
        scenes.append(("01-scan", .aqua, { _ in }))
        scenes.append(("02-scan-working", .aqua, { state in
            state.activity = Activity(
                title: "Scanning page 1", detail: "The scanner is working. Keep the cover closed.",
                startedAt: Date().addingTimeInterval(-13), expectedSeconds: 30, cancellable: true
            )
        }))
        scenes.append(("03-scan-pages", .aqua, { state in
            state.pages = [glassItem, pageOne, pageTwo]
        }))
        scenes.append(("17-crop", .aqua, { state in
            state.pages = [glassItem]
            state.editorPreview = glassPicture
            state.editingPageID = glassItem.id
        }))
        scenes.append(("18-dark-crop", .darkAqua, { state in
            state.pages = [glassItem]
            state.editorPreview = glassPicture
            state.editingPageID = glassItem.id
        }))
        scenes.append(("04-scan-complete", .aqua, { state in
            state.banner = .complete(
                title: "Complete. The scan is saved.",
                detail: "Scan 2026-12-11 15.04.05.pdf\n/Users/you/Desktop",
                files: [URL(fileURLWithPath: "/Users/you/Desktop/Scan 2026-12-11 15.04.05.pdf")]
            )
        }))
        scenes.append(("05-copy", .aqua, { state in
            state.section = .copy
        }))
        scenes.append(("06-copy-id-card", .aqua, { state in
            state.section = .copy
            state.copyKind = .idCard
            state.flipPromptVisible = true
        }))
        scenes.append(("07-print", .aqua, { state in
            state.section = .print
            state.printFileURL = URL(fileURLWithPath: "/Users/you/Documents/Invoice March.pdf")
        }))
        scenes.append(("08-queue", .aqua, { state in
            state.section = .queue
            state.jobs = [
                PrintJob(id: 12, printer: "EPSON_L3250_Series", title: "Copy black and white", owner: "you", sizeBytes: 204_800, isActive: true),
                PrintJob(id: 13, printer: "EPSON_L3250_Series", title: "Invoice March", owner: "you", sizeBytes: 104_800, isActive: false),
            ]
        }))
        scenes.append(("09-printer", .aqua, { state in
            state.section = .printer
            var details = PrinterDetails()
            details.supplies = [
                SupplyLevel(name: "Black ink", percent: 82, colorHex: nil),
                SupplyLevel(name: "Cyan ink", percent: 64, colorHex: nil),
                SupplyLevel(name: "Magenta ink", percent: 71, colorHex: nil),
                SupplyLevel(name: "Yellow ink", percent: 8, colorHex: nil),
            ]
            state.details = details
            state.detailsChecked = true
        }))
        scenes.append(("10-settings", .aqua, { state in
            state.section = .settings
        }))
        scenes.append(("11-error", .aqua, { state in
            state.services = []
            state.banner = .problem(Problems.describe(ScanError.scannerNotFound))
        }))
        scenes.append(("12-dark", .darkAqua, { state in
            state.pages = [pageOne]
        }))
        scenes.append(("13-dark-copy", .darkAqua, { state in
            state.section = .copy
        }))
        let now = Date()
        let demoHistory = [
            HistoryEntry(date: now.addingTimeInterval(-240), kind: .scanPDF, result: .complete,
                         title: "Scan 2026-12-11 15.04.05.pdf", detail: "2 pages  ·  Color  ·  300 dpi",
                         files: ["/Users/you/Desktop/Scan 2026-12-11 15.04.05.pdf"]),
            HistoryEntry(date: now.addingTimeInterval(-1500), kind: .copyBW, result: .complete,
                         title: "A4 page", detail: "2 copies  ·  EPSON L3250 Series"),
            HistoryEntry(date: now.addingTimeInterval(-4200), kind: .copyColor, result: .complete,
                         title: "ID card", detail: "1 copy  ·  EPSON L3250 Series"),
            HistoryEntry(date: now.addingTimeInterval(-9000), kind: .printColor, result: .complete,
                         title: "Invoice March.pdf", detail: "1 copy  ·  EPSON L3250 Series"),
            HistoryEntry(date: now.addingTimeInterval(-90000), kind: .scanJPG, result: .failed,
                         title: "Page 1", detail: "The scanner cover is open"),
            HistoryEntry(date: now.addingTimeInterval(-96000), kind: .printBW, result: .stopped,
                         title: "Letter.pdf", detail: "Stopped"),
        ]
        scenes.append(("14-history", .aqua, { state in
            state.section = .history
            state.history = demoHistory
        }))
        scenes.append(("15-dark-history", .darkAqua, { state in
            state.section = .history
            state.history = demoHistory
        }))
        scenes.append(("16-dark-complete", .darkAqua, { state in
            state.section = .printer
            state.banner = .complete(
                title: "Complete. The test page is sent to the printer.",
                detail: "EPSON L3250 Series", files: []
            )
        }))

        for (name, appearance, configure) in scenes {
            let state = makeState()
            configure(state)
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 940, height: 780),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered, defer: false
            )
            window.title = "EpsonOs Print"
            WindowChrome.apply(to: window)
            window.appearance = NSAppearance(named: appearance)
            window.contentView = NSHostingView(rootView: ContentView().environmentObject(state))
            window.setContentSize(NSSize(width: 940, height: 780))
            window.center()
            window.orderFrontRegardless()
            RunLoop.main.run(until: Date().addingTimeInterval(0.9))
            capture(window: window, to: outputFolder.appendingPathComponent("\(name).png"))
            window.orderOut(nil)
        }
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }

    private static func capture(window: NSWindow, to url: URL) {
        guard let view = window.contentView?.superview ?? window.contentView else { return }
        view.layoutSubtreeIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
    }

    /// A made-up sheet of cream paper lying a little crooked on the white scanner cover. Nothing personal.
    private static func sampleGlass() -> ScannedPage {
        let width = 1240
        let height = 1754
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )!
        context.setFillColor(CGColor(gray: 0.985, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(gray: 0.35, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 5, height: height))

        context.translateBy(x: 610, y: 1040)
        context.rotate(by: 4.0 * .pi / 180)
        let paper = CGRect(x: -430, y: -300, width: 860, height: 600)
        context.setFillColor(CGColor(red: 0.94, green: 0.94, blue: 0.78, alpha: 1))
        context.fill(paper)
        context.setFillColor(CGColor(gray: 0.12, alpha: 1))
        context.fill(CGRect(x: -380, y: 205, width: 330, height: 34))
        context.setFillColor(CGColor(gray: 0.45, alpha: 1))
        context.fill(CGRect(x: -380, y: 170, width: 210, height: 12))
        for column in 0..<2 {
            let left = column == 0 ? -380.0 : 40.0
            for row in 0..<7 {
                context.setFillColor(CGColor(gray: 0.30, alpha: 1))
                context.fill(CGRect(x: left, y: 110 - Double(row) * 46, width: 120, height: 10))
                context.setFillColor(CGColor(red: 0.15, green: 0.2, blue: 0.5, alpha: 1))
                context.fill(CGRect(x: left + 140, y: 108 - Double(row) * 46, width: row % 3 == 0 ? 190 : 150, height: 12))
            }
        }
        context.setStrokeColor(CGColor(red: 0.45, green: 0.3, blue: 0.6, alpha: 0.8))
        context.setLineWidth(6)
        context.strokeEllipse(in: CGRect(x: 110, y: -260, width: 130, height: 130))
        let image = context.makeImage()!
        let jpeg = ImageTools.encodeJPEG(image: image, dpi: 150, quality: 88) ?? Data()
        return ScannedPage(jpeg: jpeg, pixelWidth: width, pixelHeight: height, dpi: 150, isGray: false)
    }

    /// A made-up document page: gray bars that look like text. Nothing personal.
    private static func samplePage(seed: Int) -> ScannedPage {
        let width = 1240
        let height = 1754
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )!
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))

        var generator = SystemRandomNumberGeneratorSeeded(seed: UInt64(seed * 7919))
        context.setFillColor(CGColor(gray: 0.12, alpha: 1))
        context.fill(CGRect(x: 140, y: height - 230, width: seed == 1 ? 520 : 380, height: 46))
        context.setFillColor(CGColor(gray: 0.55, alpha: 1))
        context.fill(CGRect(x: 140, y: height - 290, width: 300, height: 18))

        var y = height - 400
        var paragraph = 0
        while y > 220 {
            let lines = 4 + Int(generator.next() % 4)
            for line in 0..<lines {
                let full = line < lines - 1
                let lineWidth = full ? 960 - Int(generator.next() % 60) : 300 + Int(generator.next() % 400)
                context.setFillColor(CGColor(gray: 0.35, alpha: 1))
                context.fill(CGRect(x: 140, y: y, width: lineWidth, height: 14))
                y -= 34
            }
            y -= 40
            paragraph += 1
            if seed == 2, paragraph == 2 {
                context.setFillColor(CGColor(gray: 0.88, alpha: 1))
                context.fill(CGRect(x: 140, y: y - 260, width: 960, height: 260))
                context.setStrokeColor(CGColor(gray: 0.5, alpha: 1))
                context.setLineWidth(3)
                context.stroke(CGRect(x: 140, y: y - 260, width: 960, height: 260))
                y -= 320
            }
        }
        let image = context.makeImage()!
        let jpeg = ImageTools.encodeJPEG(image: image, dpi: 150, quality: 85) ?? Data()
        return ScannedPage(jpeg: jpeg, pixelWidth: width, pixelHeight: height, dpi: 150, isGray: false)
    }
}

/// Small fixed random generator so the example pages look the same every time.
struct SystemRandomNumberGeneratorSeeded {
    private var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state >> 33
    }
}
