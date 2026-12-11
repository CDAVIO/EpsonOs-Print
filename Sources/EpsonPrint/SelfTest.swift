// EpsonOs Print - Copyright (c) 2026 CDAV.IO - https://github.com/CDAVIO/EpsonOs-Print
// Free. Not for sale and not for commercial use. License: PolyForm Noncommercial 1.0.0 (see LICENSE).

import Foundation
import EpsonPrintCore

/// A check of the scanner connection that writes a plain text report.
/// It never saves or shows the scanned picture: only its size and brightness numbers.
enum SelfTest {
    static func run(outputFolder: URL, manualHost: String?, fullPage: Bool) -> Int32 {
        try? FileManager.default.createDirectory(at: outputFolder, withIntermediateDirectories: true)
        let logURL = outputFolder.appendingPathComponent("selftest.log")
        var lines: [String] = []
        let start = Date()
        func log(_ text: String) {
            let stamp = String(format: "%7.2f", Date().timeIntervalSince(start))
            lines.append("[\(stamp)] \(text)")
            try? lines.joined(separator: "\n").appending("\n").write(to: logURL, atomically: true, encoding: .utf8)
        }
        log("EpsonOs Print self test")

        // 1. Find devices
        let browser = NetworkBrowser()
        let lock = NSLock()
        var services: [NetworkService] = []
        var state: NetworkBrowser.State = .searching
        browser.onChange = { found, newState in
            lock.lock(); services = found; state = newState; lock.unlock()
        }
        browser.start()
        var waited = 0.0
        while waited < 45 {
            Thread.sleep(forTimeInterval: 0.5)
            waited += 0.5
            lock.lock()
            let haveScanner = !NetworkBrowser.scanners(from: services).isEmpty
            lock.unlock()
            if haveScanner && waited >= 3 { break }
            if manualHost != nil && waited >= 3 { break }
        }
        lock.lock()
        let found = services
        let finalState = state
        lock.unlock()
        browser.stop()

        log("browser state: \(finalState)")
        for service in found {
            log("service: \(service.kind.rawValue) name=\(service.name) txt-keys=\(service.txt.keys.sorted())")
        }
        let scanners = NetworkBrowser.scanners(from: found)
        log("scanners found: \(scanners.count)")

        var factories: [() throws -> ScanBackend] = []
        if let manualHost {
            factories = ScannerConnector.backends(forHost: manualHost)
            log("using manual host")
        } else if let first = scanners.first {
            factories = ScannerConnector.backends(for: first)
            log("using scanner: \(first.name) (\(first.kindLabel))")
        }
        guard !factories.isEmpty else {
            log("RESULT: FAIL no scanner")
            return 2
        }

        // 2. Abilities
        do {
            let backend = try factories[0]()
            let caps = try backend.capabilities()
            log("backend: \(backend.backendName)")
            log("caps: model=\(caps.model) glass=\(caps.maxWidth100)x\(caps.maxHeight100) dpi=\(caps.minDPI)-\(caps.maxDPI) list=\(caps.dpiList) jpeg=\(caps.supportsJPEG) raw=\(caps.supportsRAW) color=\(caps.supportsColor) gray=\(caps.supportsGray) align=\(caps.alignment)")
        } catch {
            log("caps error: \(error)")
        }

        // 3. Scans
        struct Case { let name: String; let settings: ScanSettings }
        var cases = [
            Case(name: "small gray 100dpi", settings: ScanSettings(color: .gray, dpi: 100, area: .idCard)),
            Case(name: "small color 200dpi", settings: ScanSettings(color: .color, dpi: 200, area: .idCard)),
        ]
        if fullPage {
            cases.append(Case(name: "A4 color 300dpi", settings: ScanSettings(color: .color, dpi: 300, area: .a4)))
            cases.append(Case(name: "A4 gray 200dpi", settings: ScanSettings(color: .gray, dpi: 200, area: .a4)))
        }
        var failures = 0
        for testCase in cases {
            let began = Date()
            var updates = 0
            do {
                let page = try ScannerConnector.scan(
                    using: factories, settings: testCase.settings,
                    progress: { _ in updates += 1 }, isCancelled: { false }
                )
                let stats = ImageTools.brightnessStats(jpeg: page.jpeg)
                let pdf = PDFBuilder.document(pages: [page])
                log(String(
                    format: "scan OK [%@] %dx%d px, dpi %d, gray=%@, jpeg %d bytes, pdf %d bytes, mean %.3f, deviation %.3f, %d progress updates, %.1f s",
                    testCase.name, page.pixelWidth, page.pixelHeight, page.dpi, page.isGray ? "yes" : "no",
                    page.jpeg.count, pdf.count, stats?.mean ?? -1, stats?.deviation ?? -1, updates,
                    Date().timeIntervalSince(began)
                ))
            } catch {
                failures += 1
                log("scan FAIL [\(testCase.name)]: \(error) after \(String(format: "%.1f", Date().timeIntervalSince(began))) s")
            }
        }
        log(failures == 0 ? "RESULT: PASS" : "RESULT: FAIL \(failures) scan(s)")
        return failures == 0 ? 0 : 1
    }
}
