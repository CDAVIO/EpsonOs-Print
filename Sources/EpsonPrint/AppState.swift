// EpsonOs Print - Copyright (c) 2026 CDAV.IO - https://github.com/CDAVIO/EpsonOs-Print
// Free. Not for sale and not for commercial use. License: PolyForm Noncommercial 1.0.0 (see LICENSE).

import SwiftUI
import AppKit
import ImageIO
import EpsonPrintCore

enum AppSection: String, CaseIterable, Identifiable {
    case scan, copy, print, queue, history, printer, settings
    var id: String { rawValue }

    var title: String {
        switch self {
        case .scan: return "Scan"
        case .copy: return "Copy"
        case .print: return "Print"
        case .queue: return "Queue"
        case .history: return "History"
        case .printer: return "Printer"
        case .settings: return "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .scan: return "doc.viewfinder"
        case .copy: return "doc.on.doc"
        case .print: return "printer"
        case .queue: return "list.bullet.rectangle"
        case .history: return "clock.arrow.circlepath"
        case .printer: return "drop"
        case .settings: return "gearshape"
        }
    }
}

enum ScanFormat: String {
    case pdf, jpg, both

    var label: String {
        switch self {
        case .pdf: return "PDF"
        case .jpg: return "JPG"
        case .both: return "PDF + JPG"
        }
    }

    var historyKind: HistoryKind {
        switch self {
        case .pdf: return .scanPDF
        case .jpg: return .scanJPG
        case .both: return .scanBoth
        }
    }
}

enum Quality: String {
    case fast, normal, high
    var dpi: Int {
        switch self {
        case .fast: return 150
        case .normal: return 300
        case .high: return 600
        }
    }
}

enum PaperChoice: String {
    case a4, a5, photo, idCard
    var area: ScanArea {
        switch self {
        case .a4: return .a4
        case .a5: return .a5
        case .photo: return .photo10x15
        case .idCard: return .idCard
        }
    }
}

enum CopyKind: String { case page, idCard }

struct PageItem: Identifiable {
    let id = UUID()
    /// The page exactly as the scanner gave it. Kept so a crop can always be changed or undone.
    let original: ScannedPage
    /// The page that is saved: the original with the crop and the turn applied.
    private(set) var page: ScannedPage
    private(set) var edit: PageEdit
    private(set) var thumbnail: NSImage

    init(page: ScannedPage) {
        self.original = page
        self.page = page
        self.edit = .none
        self.thumbnail = PageItem.makeThumbnail(page.jpeg) ?? NSImage(size: NSSize(width: 10, height: 14))
    }

    init(original: ScannedPage, edit: PageEdit, edited: ScannedPage) {
        self.original = original
        self.page = edited
        self.edit = edit
        self.thumbnail = PageItem.makeThumbnail(edited.jpeg) ?? NSImage(size: NSSize(width: 10, height: 14))
    }

    mutating func set(edit: PageEdit, edited: ScannedPage) {
        self.edit = edit
        self.page = edited
        self.thumbnail = PageItem.makeThumbnail(edited.jpeg) ?? thumbnail
    }

    var isCropped: Bool { !edit.isIdentity }

    static func makeThumbnail(_ jpeg: Data) -> NSImage? {
        guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 900,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }
}

struct Activity: Equatable {
    var symbol = "doc.viewfinder"
    var title: String
    var detail: String
    var startedAt = Date()
    /// How long the same job took last time. Used to draw a real progress bar.
    var expectedSeconds: Double?
    var cancellable: Bool
}

enum Banner: Equatable {
    case complete(title: String, detail: String, files: [URL])
    case problem(Problem)
    case info(String)
}

enum FlipChoice { case scanBack, oneSide, cancel }

@MainActor
final class AppState: ObservableObject {
    let isDemo: Bool
    private let defaults: UserDefaults

    // MARK: Settings (saved)

    @Published var printerID: String { didSet { defaults.set(printerID, forKey: "printerID"); details = nil; detailsChecked = false } }
    @Published var scannerName: String { didSet { defaults.set(scannerName, forKey: "scannerName") } }
    @Published var manualHost: String { didSet { defaults.set(manualHost, forKey: "manualHost") } }
    @Published var saveFolderPath: String { didSet { defaults.set(saveFolderPath, forKey: "saveFolderPath") } }
    @Published var openAfterSave: Bool { didSet { defaults.set(openAfterSave, forKey: "openAfterSave") } }

    @Published var scanFormat: ScanFormat { didSet { defaults.set(scanFormat.rawValue, forKey: "scanFormat") } }
    @Published var scanColor: ColorMode { didSet { defaults.set(scanColor.rawValue, forKey: "scanColor") } }
    @Published var scanQuality: Quality { didSet { defaults.set(scanQuality.rawValue, forKey: "scanQuality") } }
    @Published var scanSize: PaperChoice { didSet { defaults.set(scanSize.rawValue, forKey: "scanSize") } }
    @Published var autoCrop: Bool { didSet { defaults.set(autoCrop, forKey: "autoCrop") } }
    @Published var copyKind: CopyKind { didSet { defaults.set(copyKind.rawValue, forKey: "copyKind") } }
    @Published var copyQuality: Quality { didSet { defaults.set(copyQuality.rawValue, forKey: "copyQuality") } }
    @Published var copies: Int = 1

    // MARK: Live state

    @Published var section: AppSection = .scan
    @Published var printers: [PrinterInfo] = []
    @Published var services: [NetworkService] = []
    @Published var networkDenied = false
    @Published var jobs: [PrintJob] = []
    @Published var details: PrinterDetails?
    @Published var detailsLoading = false
    @Published var detailsChecked = false

    @Published var pages: [PageItem] = []
    /// The page that is open in the crop editor.
    @Published var editingPageID: UUID?
    /// Only for the README pictures: a ready picture for the crop editor.
    var editorPreview: CGImage?
    @Published var activity: Activity?
    @Published var banner: Banner?
    @Published var flipPromptVisible = false
    @Published var printFileURL: URL?
    @Published var connectionTest: String?
    @Published var history: [HistoryEntry] = []

    private let browser = NetworkBrowser()
    private var timer: Timer?
    private var refreshing = false
    private var cancelFlag = CancelFlag()
    private var lastAction: (() -> Void)?
    private var flipContinuation: CheckedContinuation<FlipChoice, Never>?
    private let historyStore: HistoryStore

    /// `historyFile` nil keeps the history in memory only.
    init(demo: Bool = false, defaults: UserDefaults = .standard, historyFile: URL? = nil) {
        self.isDemo = demo
        self.defaults = defaults
        self.historyStore = HistoryStore(file: demo ? nil : historyFile)
        history = historyStore.load()
        printerID = defaults.string(forKey: "printerID") ?? ""
        scannerName = defaults.string(forKey: "scannerName") ?? ""
        manualHost = defaults.string(forKey: "manualHost") ?? ""
        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first?.path
            ?? NSHomeDirectory() + "/Desktop"
        saveFolderPath = defaults.string(forKey: "saveFolderPath") ?? desktop
        openAfterSave = defaults.object(forKey: "openAfterSave") as? Bool ?? false
        scanFormat = defaults.string(forKey: "scanFormat").flatMap(ScanFormat.init(rawValue:)) ?? .pdf
        scanColor = defaults.string(forKey: "scanColor").flatMap(ColorMode.init(rawValue:)) ?? .color
        scanQuality = defaults.string(forKey: "scanQuality").flatMap(Quality.init(rawValue:)) ?? .normal
        scanSize = defaults.string(forKey: "scanSize").flatMap(PaperChoice.init(rawValue:)) ?? .a4
        autoCrop = defaults.object(forKey: "autoCrop") as? Bool ?? true
        copyKind = defaults.string(forKey: "copyKind").flatMap(CopyKind.init(rawValue:)) ?? .page
        copyQuality = defaults.string(forKey: "copyQuality").flatMap(Quality.init(rawValue:)) ?? .normal
    }

    // MARK: Devices

    var scanners: [ScannerDevice] { NetworkBrowser.scanners(from: services) }

    var currentPrinter: PrinterInfo? {
        printers.first(where: { $0.id == printerID })
            ?? printers.first(where: { $0.isDefault })
            ?? printers.first
    }

    var currentScanner: ScannerDevice? {
        if !scannerName.isEmpty, let chosen = scanners.first(where: { $0.name == scannerName }) {
            return chosen
        }
        if let printer = currentPrinter {
            let wanted = AppState.simplified(printer.displayName)
            if let match = scanners.first(where: { AppState.simplified($0.name) == wanted }) {
                return match
            }
        }
        return scanners.first
    }

    var saveFolderURL: URL { URL(fileURLWithPath: saveFolderPath, isDirectory: true) }

    var isBusy: Bool { activity != nil || flipPromptVisible || editingPageID != nil }

    private static func simplified(_ name: String) -> String {
        name.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    func start() {
        guard !isDemo else { return }
        browser.onChange = { [weak self] found, state in
            Task { @MainActor in
                self?.services = found
                self?.networkDenied = (state == .denied)
            }
        }
        browser.start()
        refreshDevices()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshDevices() }
        }
    }

    func refreshDevices() {
        guard !isDemo, !refreshing else { return }
        refreshing = true
        let chosen = printerID
        Task {
            let result: ([PrinterInfo], [PrintJob]) = await backgroundValue {
                let list = PrintService.printers()
                let target = list.first(where: { $0.id == chosen }) ?? list.first(where: { $0.isDefault }) ?? list.first
                let jobs = target.map { PrintService.jobs(printer: $0.id) } ?? []
                return (list, jobs)
            }
            if printers != result.0 { printers = result.0 }
            if jobs != result.1 { jobs = result.1 }
            refreshing = false
        }
    }

    func searchAgain() {
        guard !isDemo else { return }
        browser.restart()
        refreshDevices()
    }

    // MARK: Scan

    func scanPage() {
        lastAction = { [weak self] in self?.scanPage() }
        Task { await performScanPage() }
    }

    private func performScanPage() async {
        guard !isBusy else { return }
        banner = nil
        let number = pages.count + 1
        let settings = ScanSettings(color: scanColor, dpi: scanQuality.dpi, area: scanSize.area)
        do {
            let page = try await scanOne(
                settings: settings,
                title: "Scanning page \(number)"
            )
            var item = PageItem(page: page)
            if autoCrop {
                // Find the paper, make it straight and cut the empty glass away.
                let found: (PageEdit, ScannedPage)? = await backgroundValue {
                    guard let edit = PageCropper.detect(page: page),
                          let edited = PageCropper.apply(edit, to: page) else { return nil }
                    return (edit, edited)
                }
                if let found { item = PageItem(original: page, edit: found.0, edited: found.1) }
            }
            pages.append(item)
            activity = nil
            callAttention()
        } catch {
            fail(error, kind: scanFormat.historyKind, title: "Page \(number)")
        }
    }

    func removePage(_ item: PageItem) {
        pages.removeAll { $0.id == item.id }
        if editingPageID == item.id { editingPageID = nil }
    }

    func discardPages() {
        pages.removeAll()
        editingPageID = nil
        banner = nil
    }

    // MARK: Crop

    func editPage(_ item: PageItem) {
        guard !isBusy else { return }
        editingPageID = item.id
    }

    func cancelEdit() {
        editingPageID = nil
    }

    /// Applies the crop and the turn chosen in the editor. The original scan is kept.
    func applyEdit(_ edit: PageEdit, to id: UUID) async {
        guard let index = pages.firstIndex(where: { $0.id == id }) else { editingPageID = nil; return }
        let original = pages[index].original
        let edited: ScannedPage? = await backgroundValue { PageCropper.apply(edit, to: original) }
        guard let edited, let current = pages.firstIndex(where: { $0.id == id }) else {
            if edited == nil {
                banner = .problem(Problem(
                    title: "The page could not be cropped",
                    steps: ["The page is kept as it was.", "Try again, or scan the page once more."]
                ))
            }
            editingPageID = nil
            return
        }
        pages[current].set(edit: edit, edited: edited)
        editingPageID = nil
    }

    func saveScan() {
        guard !pages.isEmpty, !isBusy else { return }
        lastAction = { [weak self] in self?.saveScan() }
        let list = pages.map(\.page)
        let folder = saveFolderURL
        let format = scanFormat
        let name = ScanSaver.baseName(prefix: "Scan")
        banner = nil
        activity = Activity(
            symbol: "square.and.arrow.down",
            title: "Saving the file",
            detail: folder.path, expectedSeconds: nil, cancellable: false
        )
        Task {
            do {
                let urls: [URL] = try await background {
                    var saved: [URL] = []
                    if format != .jpg {
                        saved.append(try ScanSaver.savePDF(pages: list, folder: folder, name: name))
                    }
                    if format != .pdf {
                        saved += try ScanSaver.saveJPEGs(pages: list, folder: folder, name: name)
                    }
                    return saved
                }
                activity = nil
                pages.removeAll()
                let names = urls.map(\.lastPathComponent).joined(separator: ", ")
                banner = .complete(
                    title: "Complete. The scan is saved.",
                    detail: "\(names)\n\(folder.path)",
                    files: urls
                )
                record(
                    format.historyKind, .complete, title: names,
                    detail: AppState.scanFacts(list), files: urls.map(\.path)
                )
                if openAfterSave, let first = urls.first { NSWorkspace.shared.open(first) }
                callAttention()
            } catch {
                fail(error, kind: format.historyKind, title: name)
            }
        }
    }

    // MARK: Copy

    func startCopy(monochrome: Bool) {
        lastAction = { [weak self] in self?.startCopy(monochrome: monochrome) }
        Task { await performCopy(monochrome: monochrome) }
    }

    private func performCopy(monochrome: Bool) async {
        guard !isBusy else { return }
        banner = nil
        guard let printer = currentPrinter else {
            banner = .problem(AppState.noPrinterProblem())
            return
        }
        let color: ColorMode = monochrome ? .gray : .color
        let jobTitle = monochrome ? "Copy black and white" : "Copy color"
        let kind: HistoryKind = monochrome ? .copyBW : .copyColor
        let what = copyKind == .page ? "A4 page" : "ID card"
        let count = copies
        do {
            let document: Data
            if copyKind == .page {
                let page = try await scanOne(
                    settings: ScanSettings(color: color, dpi: copyQuality.dpi, area: .a4),
                    title: "Copy: scanning the page"
                )
                document = PDFBuilder.copySheets(pages: [page])
            } else {
                let front = try await scanOne(
                    settings: ScanSettings(color: color, dpi: 300, area: .idCard),
                    title: "ID card: scanning side 1"
                )
                activity = nil
                callAttention()
                var back: ScannedPage?
                switch await askFlip() {
                case .cancel:
                    banner = .info("Stopped")
                    record(kind, .stopped, title: what, detail: "Stopped before printing")
                    return
                case .oneSide:
                    break
                case .scanBack:
                    back = try await scanOne(
                        settings: ScanSettings(color: color, dpi: 300, area: .idCard),
                        title: "ID card: scanning side 2"
                    )
                }
                document = PDFBuilder.idCardSheet(front: front, back: back)
            }
            try await send(pdf: document, to: printer, monochrome: monochrome, title: jobTitle, fit: false, copies: count)
            record(kind, .complete, title: what, detail: AppState.printFacts(copies: count, printer: printer))
            finishPrint(printer: printer, title: "Complete. The copy is sent to the printer.")
        } catch {
            fail(error, kind: kind, title: what)
        }
    }

    private func askFlip() async -> FlipChoice {
        flipPromptVisible = true
        return await withCheckedContinuation { continuation in
            flipContinuation = continuation
        }
    }

    func answerFlip(_ choice: FlipChoice) {
        flipPromptVisible = false
        flipContinuation?.resume(returning: choice)
        flipContinuation = nil
    }

    // MARK: Print

    static let printableExtensions: Set<String> = ["pdf", "jpg", "jpeg", "png", "heic", "heif", "tif", "tiff", "gif", "bmp", "webp"]

    func chooseFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.pdf, .image]
        panel.prompt = "Choose"
        if panel.runModal() == .OK, let url = panel.url {
            setPrintFile(url)
        }
    }

    func setPrintFile(_ url: URL) {
        guard AppState.printableExtensions.contains(url.pathExtension.lowercased()) else {
            banner = .problem(Problem(
                title: "This kind of file cannot be printed here",
                steps: ["Choose a PDF or a picture (JPG, PNG, HEIC, TIFF)."]
            ))
            return
        }
        banner = nil
        printFileURL = url
    }

    func printChosenFile(monochrome: Bool) {
        lastAction = { [weak self] in self?.printChosenFile(monochrome: monochrome) }
        guard !isBusy, let url = printFileURL else { return }
        banner = nil
        guard let printer = currentPrinter else {
            banner = .problem(AppState.noPrinterProblem())
            return
        }
        let copies = self.copies
        activity = Activity(
            symbol: "printer",
            title: "Sending to the printer",
            detail: url.lastPathComponent, expectedSeconds: nil, cancellable: false
        )
        Task {
            do {
                try await background {
                    guard FileManager.default.isReadableFile(atPath: url.path) else {
                        throw ScanError.printFailed("The file cannot be read.")
                    }
                    let title = url.deletingPathExtension().lastPathComponent
                    if url.pathExtension.lowercased() == "pdf" {
                        try PrintService.printFile(url, printer: printer.id, options: PrintOptions(
                            copies: copies, monochrome: monochrome, fitToPage: true, title: title
                        ))
                    } else {
                        guard let page = ImageTools.pageFromImageFile(url) else {
                            throw ScanError.printFailed("The picture cannot be opened.")
                        }
                        try AppState.spoolAndPrint(
                            pdf: PDFBuilder.fitOnA4(page: page), printer: printer.id,
                            options: PrintOptions(copies: copies, monochrome: monochrome, fitToPage: true, title: title)
                        )
                    }
                }
                record(
                    monochrome ? .printBW : .printColor, .complete, title: url.lastPathComponent,
                    detail: AppState.printFacts(copies: copies, printer: printer)
                )
                finishPrint(printer: printer, title: "Complete. The file is sent to the printer.")
            } catch {
                fail(error, kind: monochrome ? .printBW : .printColor, title: url.lastPathComponent)
            }
        }
    }

    func printTestPage() {
        lastAction = { [weak self] in self?.printTestPage() }
        guard !isBusy else { return }
        banner = nil
        guard let printer = currentPrinter else {
            banner = .problem(AppState.noPrinterProblem())
            return
        }
        Task {
            do {
                let document = TestPage.make(printerName: printer.displayName)
                try await send(pdf: document, to: printer, monochrome: false, title: "Test page", fit: false, copies: 1)
                record(.testPage, .complete, title: "Test page", detail: AppState.printFacts(copies: 1, printer: printer))
                finishPrint(printer: printer, title: "Complete. The test page is sent to the printer.")
            } catch {
                fail(error, kind: .testPage, title: "Test page")
            }
        }
    }

    private func send(pdf: Data, to printer: PrinterInfo, monochrome: Bool, title: String, fit: Bool, copies: Int? = nil) async throws {
        activity = Activity(
            symbol: "printer",
            title: "Sending to the printer",
            detail: printer.displayName, expectedSeconds: nil, cancellable: false
        )
        let count = copies ?? self.copies
        try await background {
            try AppState.spoolAndPrint(
                pdf: pdf, printer: printer.id,
                options: PrintOptions(copies: count, monochrome: monochrome, fitToPage: fit, title: title)
            )
        }
    }

    /// Writes the document to a private temporary file, hands it to the print system and deletes it.
    nonisolated private static func spoolAndPrint(pdf: Data, printer: String, options: PrintOptions) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("EpsonOsPrint", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: file) }
        do {
            try pdf.write(to: file, options: .atomic)
        } catch {
            throw ScanError.printFailed(error.localizedDescription)
        }
        try PrintService.printFile(file, printer: printer, options: options)
    }

    private func finishPrint(printer: PrinterInfo, title: String) {
        activity = nil
        var detail = printer.displayName
        if printer.state == .paused {
            detail += "\n" + "The printer is paused. Open Queue and press Resume."
        }
        banner = .complete(title: title, detail: detail, files: [])
        refreshDevices()
        callAttention()
    }

    private static func noPrinterProblem() -> Problem {
        Problem(
            title: "No printer is added on this Mac",
            steps: [
                "Press Open printer settings.",
                "Press Add Printer and choose your printer.",
                "Come back and press Try again.",
            ],
            offerPrinterSettings: true
        )
    }

    // MARK: Queue

    func cancel(job: PrintJob) {
        Task {
            _ = await backgroundValue { PrintService.cancel(job: job) }
            refreshDevices()
        }
    }

    func cancelAllJobs() {
        guard let printer = currentPrinter else { return }
        Task {
            _ = await backgroundValue { PrintService.cancelAll(printer: printer.id) }
            refreshDevices()
        }
    }

    func resumePrinter() {
        guard let printer = currentPrinter else { return }
        Task {
            let ok = await backgroundValue { PrintService.resume(printer: printer.id) }
            if !ok {
                banner = .problem(Problem(
                    title: "The printer could not be resumed from here",
                    steps: [
                        "Press Open printer settings.",
                        "Choose the printer, open Printer Queue and press Resume.",
                    ],
                    offerPrinterSettings: true
                ))
            }
            refreshDevices()
        }
    }

    // MARK: Printer details

    func loadDetails() {
        guard !isDemo, !detailsLoading, let printer = currentPrinter else { return }
        detailsLoading = true
        let known = services
        Task {
            let result: PrinterDetails? = try? await background {
                var address = PrinterLocator.directAddress(deviceURI: printer.deviceURI)
                if address == nil, let service = PrinterLocator.bonjourService(deviceURI: printer.deviceURI) {
                    let resolved = try ServiceResolver.resolve(service.endpoint)
                    let txt = known.first(where: { $0.name == service.name && $0.kind == service.kind })?.txt
                    address = PrinterLocator.Address(
                        host: resolved.host, port: resolved.port,
                        secure: service.kind == .ippSecure, path: txt?["rp"] ?? "ipp/print"
                    )
                }
                guard let address else { throw ScanError.cannotConnect("no address") }
                return try IPPClient().details(host: address.host, port: address.port, secure: address.secure, path: address.path)
            }
            details = result
            detailsLoading = false
            detailsChecked = true
        }
    }

    func testScanner() {
        guard !isBusy else { return }
        connectionTest = nil
        activity = Activity(
            symbol: "scanner",
            title: "Testing the scanner connection",
            detail: "Nothing is scanned.", expectedSeconds: nil, cancellable: false
        )
        Task {
            do {
                cancelFlag = CancelFlag()
                let factories = try await scannerFactories()
                let caps: ScannerCaps = try await background {
                    var firstError: Error = ScanError.scannerNotFound
                    for factory in factories {
                        do { return try factory().capabilities() } catch { firstError = error }
                    }
                    throw firstError
                }
                activity = nil
                let name = currentScanner?.name ?? caps.model
                connectionTest = "The scanner answers: \(name). Up to \(caps.maxDPI) dpi."
            } catch {
                fail(error)
            }
        }
    }

    // MARK: Shared helpers

    func cancelActivity() {
        cancelFlag.cancel()
        if activity?.cancellable == true {
            activity?.detail = "Stopping. Please wait."
        }
    }

    func retryLastAction() {
        banner = nil
        lastAction?()
    }

    func dismissBanner() {
        banner = nil
    }

    /// Shows the problem and, when the job belongs in the history, writes it there.
    private func fail(_ error: Error, kind: HistoryKind? = nil, title: String = "") {
        activity = nil
        if let scanError = error as? ScanError, scanError == .cancelled {
            banner = .info("Stopped")
            if let kind { record(kind, .stopped, title: title, detail: "Stopped") }
            return
        }
        let problem = Problems.describe(error)
        banner = .problem(problem)
        if let kind { record(kind, .failed, title: title, detail: problem.title) }
        callAttention()
    }

    // MARK: History

    private func record(_ kind: HistoryKind, _ result: HistoryResult, title: String, detail: String, files: [String] = []) {
        history.insert(HistoryEntry(kind: kind, result: result, title: title, detail: detail, files: files), at: 0)
        if history.count > HistoryStore.limit { history.removeLast(history.count - HistoryStore.limit) }
        historyStore.save(history)
    }

    /// Empties the list. The saved files stay where they are.
    func clearHistory() {
        history.removeAll()
        historyStore.save(history)
    }

    func removeHistory(_ entry: HistoryEntry) {
        history.removeAll { $0.id == entry.id }
        historyStore.save(history)
    }

    private static func scanFacts(_ pages: [ScannedPage]) -> String {
        let count = pages.count == 1 ? "1 page" : "\(pages.count) pages"
        let color = pages.allSatisfy(\.isGray) ? "Black and white" : "Color"
        let dpi = pages.first.map { "\($0.dpi) dpi" } ?? ""
        return [count, color, dpi].filter { !$0.isEmpty }.joined(separator: "  ·  ")
    }

    private static func printFacts(copies: Int, printer: PrinterInfo) -> String {
        "\(copies == 1 ? "1 copy" : "\(copies) copies")  ·  \(printer.displayName)"
    }

    private func callAttention() {
        if !NSApp.isActive { NSApp.requestUserAttention(.informationalRequest) }
    }

    private func scannerFactories() async throws -> [() throws -> ScanBackend] {
        let host = manualHost.trimmingCharacters(in: .whitespacesAndNewlines)
        if !host.isEmpty { return ScannerConnector.backends(forHost: host) }
        var waited = 0.0
        while currentScanner == nil, waited < 8 {
            if networkDenied { throw ScanError.localNetworkDenied }
            if cancelFlag.isCancelled { throw ScanError.cancelled }
            try? await Task.sleep(nanoseconds: 250_000_000)
            waited += 0.25
        }
        guard let scanner = currentScanner else {
            throw networkDenied ? ScanError.localNetworkDenied : ScanError.scannerNotFound
        }
        return ScannerConnector.backends(for: scanner)
    }

    private func scanOne(settings: ScanSettings, title: String) async throws -> ScannedPage {
        cancelFlag = CancelFlag()
        let flag = cancelFlag
        let timingKey = "scanSeconds.\(settings.color.rawValue).\(settings.dpi).\(Int(settings.area.widthMM))x\(Int(settings.area.heightMM))"
        let remembered = defaults.double(forKey: timingKey)
        activity = Activity(
            title: title,
            detail: "The scanner is working. Keep the cover closed.",
            expectedSeconds: remembered > 0 ? remembered : nil,
            cancellable: true
        )
        let factories = try await scannerFactories()
        let began = Date()
        activity?.startedAt = began
        let page = try await background {
            try ScannerConnector.scan(
                using: factories, settings: settings,
                progress: { _ in }, isCancelled: { flag.isCancelled }
            )
        }
        defaults.set(Date().timeIntervalSince(began), forKey: timingKey)
        return page
    }

    // MARK: System shortcuts

    func openLocalNetworkSettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork")
    }

    func openPrinterSettings() {
        open("x-apple.systempreferences:com.apple.Print-Scan-Settings.extension")
    }

    func openSharingSettings() {
        open("x-apple.systempreferences:com.apple.Sharing-Settings.extension")
    }

    func openSystemQueue() {
        let printCenter = URL(fileURLWithPath: "/System/Applications/Utilities/Print Center.app")
        if FileManager.default.fileExists(atPath: printCenter.path) {
            NSWorkspace.shared.open(printCenter)
        } else {
            openPrinterSettings()
        }
    }

    static let epsonUtilityPaths = [
        "/Library/Printers/EPSON/InkjetPrinter2/Utility/UT4/Epson Printer Utility 4.app",
        "/Library/Printers/EPSON/InkjetPrinter2/Utility/UTL/Epson Printer Utility Lite.app",
    ]

    var epsonUtilityURL: URL? {
        AppState.epsonUtilityPaths.first(where: { FileManager.default.fileExists(atPath: $0) }).map { URL(fileURLWithPath: $0) }
    }

    func openEpsonUtility() {
        if let url = epsonUtilityURL { NSWorkspace.shared.open(url) }
    }

    func chooseSaveFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = saveFolderURL
        panel.prompt = "Choose"
        if panel.runModal() == .OK, let url = panel.url {
            saveFolderPath = url.path
        }
    }

    func reveal(_ urls: [URL]) {
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    private func open(_ address: String) {
        if let url = URL(string: address) { NSWorkspace.shared.open(url) }
    }
}

/// Runs slow work away from the window so the app never freezes.
func background<T>(_ work: @escaping () throws -> T) async throws -> T {
    try await withCheckedThrowingContinuation { continuation in
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                continuation.resume(returning: try work())
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
}

func backgroundValue<T>(_ work: @escaping () -> T) async -> T {
    await withCheckedContinuation { continuation in
        DispatchQueue.global(qos: .userInitiated).async {
            continuation.resume(returning: work())
        }
    }
}
