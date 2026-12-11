// EpsonOs Print - Copyright (c) 2026 CDAV.IO - https://github.com/CDAVIO/EpsonOs-Print
// Free. Not for sale and not for commercial use. License: PolyForm Noncommercial 1.0.0 (see LICENSE).

import Foundation
import AppKit
import PDFKit
import EpsonPrintCore

/// Runs the same actions as the buttons, without a person, and writes a text report.
/// Used to test the whole app with a real printer. Scanned files are checked and then deleted.
@MainActor
enum Autopilot {
    static var plan: String? { value(after: "--autopilot") }

    static func start(state: AppState) {
        guard let plan, let folderPath = value(after: "--out") else { return }
        let folder = URL(fileURLWithPath: folderPath)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let logURL = folder.appendingPathComponent("autopilot.log")
        var lines: [String] = []
        let began = Date()
        func log(_ text: String) {
            lines.append(String(format: "[%6.1f] ", Date().timeIntervalSince(began)) + text)
            try? lines.joined(separator: "\n").appending("\n").write(to: logURL, atomically: true, encoding: .utf8)
        }

        Task { @MainActor in
            state.saveFolderPath = folder.appendingPathComponent("out").path
            log("plan: \(plan)")

            @MainActor func waitUntilIdle(limit: Double = 240) async {
                var waited = 0.0
                try? await Task.sleep(nanoseconds: 400_000_000)
                while state.isBusy, waited < limit {
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    waited += 0.25
                }
            }
            @MainActor func describeBanner() -> String {
                switch state.banner {
                case .complete(let title, _, let files): return "COMPLETE \(title) files=\(files.map(\.lastPathComponent))"
                case .problem(let problem): return "PROBLEM \(problem.title) | \(problem.steps.joined(separator: " ")) | \(problem.detail ?? "")"
                case .info(let text): return "INFO \(text)"
                case .none: return "no banner"
                }
            }
            @MainActor func checkAndDelete(_ files: [URL]) {
                for file in files {
                    let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int) ?? 0
                    if file.pathExtension == "pdf" {
                        let document = PDFDocument(url: file)
                        log("file \(file.lastPathComponent): \(size) bytes, pdf pages=\(document?.pageCount ?? -1)")
                    } else {
                        let info = (try? Data(contentsOf: file)).flatMap { JPEGInfo(data: $0) }
                        log("file \(file.lastPathComponent): \(size) bytes, jpeg=\(info.map { "\($0.width)x\($0.height)" } ?? "bad")")
                    }
                    try? FileManager.default.removeItem(at: file)
                }
            }

            // Wait for the printer list and the scanner search.
            var waited = 0.0
            while (state.printers.isEmpty || state.currentScanner == nil), waited < 15 {
                try? await Task.sleep(nanoseconds: 500_000_000)
                waited += 0.5
            }
            log("printers=\(state.printers.map { "\($0.displayName) [\($0.state.rawValue)]" }) scanner=\(state.currentScanner?.name ?? "none") denied=\(state.networkDenied)")

            for step in plan.split(separator: ",").map(String.init) {
                switch step {
                case "scan-pdf-2":
                    state.section = .scan
                    state.scanFormat = .pdf
                    state.scanColor = .gray
                    state.scanQuality = .fast
                    state.scanSize = .a5
                    state.scanPage()
                    await waitUntilIdle()
                    log("after page 1: pages=\(state.pages.count) \(describeBanner())")
                    state.scanPage()
                    await waitUntilIdle()
                    log("after page 2: pages=\(state.pages.count) \(describeBanner())")
                    state.saveScan()
                    await waitUntilIdle()
                    log("after save: \(describeBanner())")
                    if case .complete(_, _, let files) = state.banner { checkAndDelete(files) }
                case "scan-jpg":
                    state.section = .scan
                    state.scanFormat = .jpg
                    state.scanColor = .color
                    state.scanQuality = .normal
                    state.scanSize = .idCard
                    state.scanPage()
                    await waitUntilIdle()
                    log("after scan: pages=\(state.pages.count) \(describeBanner())")
                    state.saveScan()
                    await waitUntilIdle()
                    log("after save: \(describeBanner())")
                    if case .complete(_, _, let files) = state.banner { checkAndDelete(files) }
                case "scan-both-crop":
                    state.section = .scan
                    state.scanFormat = .both
                    state.scanColor = .color
                    state.scanQuality = .fast
                    state.scanSize = .a4
                    state.autoCrop = true
                    state.scanPage()
                    await waitUntilIdle()
                    if let item = state.pages.first {
                        let edit = item.edit
                        log(String(
                            format: "auto crop: cropped=%@ straighten=%.2f crop=%.3f,%.3f %.3fx%.3f page=%dx%d from %dx%d",
                            item.isCropped ? "yes" : "no", edit.straighten, edit.cropX, edit.cropY, edit.cropWidth, edit.cropHeight,
                            item.page.pixelWidth, item.page.pixelHeight, item.original.pixelWidth, item.original.pixelHeight
                        ))
                        // The editor's own steps: turn right, then keep the full page again.
                        await state.applyEdit(item.edit.turned(right: true), to: item.id)
                        log("after turn: page=\(state.pages.first?.page.pixelWidth ?? 0)x\(state.pages.first?.page.pixelHeight ?? 0)")
                        await state.applyEdit(edit, to: item.id)
                    }
                    log("after scan: pages=\(state.pages.count) \(describeBanner())")
                    state.saveScan()
                    await waitUntilIdle()
                    log("after save: \(describeBanner())")
                    if case .complete(_, _, let files) = state.banner { checkAndDelete(files) }
                case "cancel":
                    state.section = .scan
                    state.scanSize = .a4
                    state.scanQuality = .normal
                    state.scanPage()
                    try? await Task.sleep(nanoseconds: 6_000_000_000)
                    state.cancelActivity()
                    await waitUntilIdle()
                    log("after cancel: pages=\(state.pages.count) \(describeBanner())")
                    // The scanner must be free again right after a stop.
                    state.scanSize = .idCard
                    state.scanQuality = .fast
                    state.scanPage()
                    await waitUntilIdle()
                    log("scan after cancel: pages=\(state.pages.count) \(describeBanner())")
                    state.discardPages()
                case "ink":
                    state.section = .printer
                    state.loadDetails()
                    var inkWait = 0.0
                    while !state.detailsChecked, inkWait < 30 {
                        try? await Task.sleep(nanoseconds: 500_000_000)
                        inkWait += 0.5
                    }
                    let supplies = state.details?.supplies.map { "\($0.name)=\($0.percent.map(String.init) ?? "?")" } ?? []
                    log("ink: model=\(state.details?.model ?? "-") supplies=\(supplies) reasons=\(state.details?.stateReasons ?? [])")
                case "testscanner":
                    state.section = .settings
                    state.testScanner()
                    await waitUntilIdle()
                    log("test scanner: \(state.connectionTest ?? describeBanner())")
                case "testpage":
                    state.section = .print
                    state.printTestPage()
                    await waitUntilIdle()
                    log("test page: \(describeBanner())")
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    log("queue: \(state.jobs.map { "\($0.id) \($0.title) active=\($0.isActive)" })")
                default:
                    log("unknown step \(step)")
                }
            }
            try? FileManager.default.removeItem(at: folder.appendingPathComponent("out"))
            log("DONE")
            NSApp.terminate(nil)
        }
    }
}
