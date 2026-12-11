// EpsonOs Print - Copyright (c) 2026 CDAV.IO - https://github.com/CDAVIO/EpsonOs-Print
// Free. Not for sale and not for commercial use. License: PolyForm Noncommercial 1.0.0 (see LICENSE).

import SwiftUI
import UniformTypeIdentifiers
import EpsonPrintCore

private let pagePadding = EdgeInsets(top: 6, leading: 28, bottom: 16, trailing: 28)

// MARK: - Scan

struct ScanView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(
                symbol: AppSection.scan.symbol,
                title: "Scan",
                subtitle: "Put the paper face down on the glass, in the corner with the arrow. Close the cover. Press Scan."
            )

            Card {
                OptionRow(symbol: "square.and.arrow.down", label: "Save as") {
                    ChoiceBar(
                        options: [(.pdf, "PDF"), (.jpg, "JPG"), (.both, "Both (PDF + JPG)")],
                        selection: $state.scanFormat
                    )
                }
                OptionRow(symbol: "paintpalette", label: "Color") {
                    ChoiceBar(
                        options: [(.color, "Color"), (.gray, "Black and white")],
                        selection: $state.scanColor
                    )
                }
                OptionRow(symbol: "sparkles", label: "Quality") {
                    ChoiceBar(
                        options: [
                            (.fast, "Fast"),
                            (.normal, "Normal"),
                            (.high, "High"),
                        ],
                        selection: $state.scanQuality
                    )
                }
                OptionRow(symbol: "ruler", label: "Size") {
                    ChoiceBar(
                        options: [
                            (.a4, "A4"),
                            (.a5, "A5"),
                            (.photo, "Photo 10x15"),
                            (.idCard, "ID card"),
                        ],
                        selection: $state.scanSize
                    )
                }
                OptionRow(symbol: "crop", label: "Crop") {
                    HStack(spacing: 10) {
                        ChoiceBar(options: [(true, "Auto"), (false, "Off")], selection: $state.autoCrop)
                        Text(state.autoCrop
                             ? "Finds the paper, makes it straight and cuts the empty part"
                             : "Keeps the whole scanned page")
                            .font(.system(size: 11))
                            .foregroundColor(Theme.textSecondary)
                            .lineLimit(1)
                    }
                }
            }
            .disabled(!state.pages.isEmpty)
            .opacity(state.pages.isEmpty ? 1 : 0.55)

            if state.pages.isEmpty {
                emptyPreview
            } else {
                pagesPreview
            }

            actions
        }
        .padding(pagePadding)
    }

    private var emptyPreview: some View {
        EmptyPlaceholder(symbol: "doc.viewfinder", text: "No page scanned yet")
    }

    private var pagesPreview: some View {
        ScrollView(.horizontal, showsIndicators: true) {
            HStack(alignment: .top, spacing: 16) {
                ForEach(Array(state.pages.enumerated()), id: \.element.id) { index, item in
                    VStack(spacing: 8) {
                        Image(nsImage: item.thumbnail)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .background(Color.white)
                            .overlay(Rectangle().strokeBorder(Theme.border, lineWidth: 1))
                            .shadow(color: Color.black.opacity(0.12), radius: 6, y: 2)
                        HStack(spacing: 8) {
                            Text("Page \(index + 1)")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(Theme.text)
                                .lineLimit(1)
                                .fixedSize()
                            Button {
                                state.editPage(item)
                            } label: {
                                Label(item.isCropped ? "Cropped" : "Crop", systemImage: "crop")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(Theme.text)
                                    .lineLimit(1)
                                    .fixedSize()
                                    .padding(.horizontal, 10)
                                    .frame(height: 24)
                                    .background(Capsule().fill(Theme.surfaceStrong))
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .help("Crop, turn or straighten this page")
                            Button {
                                state.removePage(item)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(Theme.textSecondary)
                                    .frame(width: 26, height: 24)
                                    .background(Capsule().fill(Theme.surfaceStrong))
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .help("Delete this page")
                        }
                    }
                }
            }
            .padding(14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: Theme.cardCorner, style: .continuous).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardCorner, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
    }

    private var actions: some View {
        HStack(spacing: 10) {
            if state.pages.isEmpty {
                Button {
                    state.scanPage()
                } label: {
                    Label("Scan", systemImage: "doc.viewfinder")
                }
                .buttonStyle(PrimaryButtonStyle(large: true))
                .keyboardShortcut(.defaultAction)
            } else {
                Button {
                    state.saveScan()
                } label: {
                    Label(saveLabel, systemImage: "square.and.arrow.down")
                }
                .buttonStyle(PrimaryButtonStyle(large: true))
                .keyboardShortcut(.defaultAction)

                Button {
                    state.scanPage()
                } label: {
                    Label("Scan next page", systemImage: "plus")
                }
                .buttonStyle(SecondaryButtonStyle(large: true))

                Button { state.discardPages() } label: {
                    Label("Delete all", systemImage: "trash")
                }
                .buttonStyle(SecondaryButtonStyle(large: true))
            }
            Spacer()
            Label("Saved in: " + state.saveFolderURL.lastPathComponent, systemImage: "folder")
                .font(.system(size: 12))
                .foregroundColor(Theme.textSecondary)
                .lineLimit(1)
        }
    }

    private var saveLabel: String {
        let kind = state.scanFormat.label
        let count = state.pages.count
        if count == 1 { return "Save \(kind)" }
        return "Save \(kind) (\(count) pages)"
    }
}

// MARK: - Copy

struct CopyView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(
                symbol: AppSection.copy.symbol,
                title: "Copy",
                subtitle: "Put the paper face down on the glass. Close the cover. Choose black and white or color."
            )

            Card {
                OptionRow(symbol: "square.on.square", label: "Copies") {
                    CopiesStepper(value: $state.copies)
                }
                OptionRow(symbol: "doc.text", label: "What to copy") {
                    ChoiceBar(
                        options: [
                            (.page, "A4 page"),
                            (.idCard, "ID card, 2 sides on 1 page"),
                        ],
                        selection: $state.copyKind
                    )
                }
                if state.copyKind == .page {
                    OptionRow(symbol: "sparkles", label: "Quality") {
                        ChoiceBar(
                            options: [(.fast, "Fast"), (.normal, "Normal")],
                            selection: $state.copyQuality
                        )
                    }
                }
            }

            HStack(spacing: 16) {
                Button {
                    state.startCopy(monochrome: true)
                } label: {
                    tile(symbol: "circle.lefthalf.filled", title: "Copy black and white",
                         note: "Uses only black ink")
                }
                .buttonStyle(TileButtonStyle(filled: true))

                Button {
                    state.startCopy(monochrome: false)
                } label: {
                    tile(symbol: "paintpalette", title: "Copy color",
                         note: "Uses all inks")
                }
                .buttonStyle(TileButtonStyle(filled: false))
            }

            Spacer(minLength: 0)
        }
        .padding(pagePadding)
    }

    private func tile(symbol: String, title: String, note: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 34, weight: .regular))
            Text(title)
                .font(.system(size: 18, weight: .bold))
            Text(note)
                .font(.system(size: 12))
                .opacity(0.7)
        }
        .padding(20)
    }
}

// MARK: - Print

struct PrintView: View {
    @EnvironmentObject var state: AppState
    @State private var dropActive = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(
                symbol: AppSection.print.symbol,
                title: "Print",
                subtitle: "Choose a PDF or a picture from the Mac. Then choose black and white or color."
            )

            dropZone

            Card {
                OptionRow(symbol: "square.on.square", label: "Copies") {
                    CopiesStepper(value: $state.copies)
                }
            }

            HStack(spacing: 10) {
                Button {
                    state.printChosenFile(monochrome: true)
                } label: {
                    Label("Print black and white", systemImage: "printer")
                }
                .buttonStyle(PrimaryButtonStyle(large: true))
                .disabled(state.printFileURL == nil)

                Button {
                    state.printChosenFile(monochrome: false)
                } label: {
                    Label("Print color", systemImage: "printer.fill")
                }
                .buttonStyle(SecondaryButtonStyle(large: true))
                .disabled(state.printFileURL == nil)

                Spacer()

                Button { state.printTestPage() } label: {
                    Label("Print test page", systemImage: "doc.badge.gearshape")
                }
                .buttonStyle(SecondaryButtonStyle(large: true))
            }

            Spacer(minLength: 0)
        }
        .padding(pagePadding)
    }

    private var dropZone: some View {
        VStack(spacing: 12) {
            if let url = state.printFileURL {
                Image(systemName: url.pathExtension.lowercased() == "pdf" ? "doc.richtext" : "photo")
                    .font(.system(size: 34, weight: .light))
                    .foregroundColor(Theme.text)
                Text(url.lastPathComponent)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Theme.text)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                HStack(spacing: 8) {
                    Button { state.chooseFile() } label: {
                        Label("Choose another file", systemImage: "folder")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    Button { state.printFileURL = nil } label: {
                        Label("Remove", systemImage: "xmark")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
            } else {
                Image(systemName: "arrow.down.doc")
                    .font(.system(size: 34, weight: .light))
                    .foregroundColor(Theme.textFaint)
                Text("Drop a file here")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Theme.text)
                Text("PDF, JPG, PNG, HEIC, TIFF")
                    .font(.system(size: 12))
                    .foregroundColor(Theme.textSecondary)
                Button { state.chooseFile() } label: {
                    Label("Choose file", systemImage: "folder")
                }
                .buttonStyle(PrimaryButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, minHeight: 190)
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: Theme.cardCorner, style: .continuous)
                .fill(dropActive ? Theme.surfaceStrong : Theme.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.cardCorner, style: .continuous)
                .strokeBorder(dropActive ? Theme.strong : Theme.border, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
        )
        .onDrop(of: [UTType.fileURL], isTargeted: $dropActive) { providers in
            guard let provider = providers.first else { return false }
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url {
                    Task { @MainActor in state.setPrintFile(url) }
                }
            }
            return true
        }
    }
}

// MARK: - Queue

struct QueueView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(
                symbol: AppSection.queue.symbol,
                title: "Print queue",
                subtitle: "Pages that wait to be printed. You can stop any of them."
            )

            if state.currentPrinter?.state == .paused {
                HStack(spacing: 12) {
                    Image(systemName: "pause.circle.fill").font(.system(size: 20))
                    Text("The printer is paused. Nothing will print until you press Resume.")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Button { state.resumePrinter() } label: {
                        Label("Resume", systemImage: "play.fill")
                    }
                    .buttonStyle(OnRedButtonStyle())
                }
                .foregroundColor(Theme.onRed)
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.red))
            }

            if state.jobs.isEmpty {
                EmptyPlaceholder(symbol: "tray", text: "The queue is empty")
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(state.jobs) { job in
                            HStack(spacing: 12) {
                                Image(systemName: job.isActive ? "printer.fill" : "clock")
                                    .font(.system(size: 16))
                                    .foregroundColor(Theme.text)
                                    .frame(width: 26)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(job.title)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(Theme.text)
                                        .lineLimit(1)
                                    Text(job.isActive ? "Printing now" : "Waiting")
                                        .font(.system(size: 12))
                                        .foregroundColor(Theme.textSecondary)
                                }
                                Spacer()
                                Button { state.cancel(job: job) } label: {
                                    Label("Stop", systemImage: "stop.fill")
                                }
                                .buttonStyle(SecondaryButtonStyle())
                            }
                            .padding(14)
                            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.panel))
                            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
                        }
                    }
                }
                .frame(maxHeight: .infinity)
            }

            HStack(spacing: 10) {
                Button { state.cancelAllJobs() } label: {
                    Label("Stop all", systemImage: "stop.fill")
                }
                .buttonStyle(SecondaryButtonStyle(large: true))
                .disabled(state.jobs.isEmpty)
                Button { state.openSystemQueue() } label: {
                    Label("Open system print queue", systemImage: "tray.full")
                }
                .buttonStyle(SecondaryButtonStyle(large: true))
                Spacer()
            }
        }
        .padding(pagePadding)
        .onAppear { state.refreshDevices() }
    }
}

// MARK: - History

struct HistoryView: View {
    @EnvironmentObject var state: AppState
    @State private var filter: HistoryGroup = .all
    @State private var confirmClear = false

    private var entries: [HistoryEntry] {
        filter == .all ? state.history : state.history.filter { $0.kind.group == filter }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(
                symbol: AppSection.history.symbol,
                title: "History",
                subtitle: "Everything you scanned, copied and printed with this app. The list stays on this Mac."
            )

            HStack(spacing: 10) {
                ChoiceBar(
                    options: [(.all, "All"), (.scan, "Scan"), (.copy, "Copy"), (.print, "Print")],
                    selection: $filter
                )
                Spacer()
                Button { confirmClear = true } label: {
                    Label("Clear history", systemImage: "trash")
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(state.history.isEmpty)
            }

            if entries.isEmpty {
                EmptyPlaceholder(
                    symbol: "clock.arrow.circlepath",
                    text: state.history.isEmpty ? "Nothing here yet. Scan, copy or print something." : "Nothing of this kind yet"
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(entries) { entry in
                            HistoryRow(entry: entry)
                        }
                    }
                    .padding(.bottom, 4)
                }
                .frame(maxHeight: .infinity)
            }
        }
        .padding(pagePadding)
        .confirmationDialog("Clear the history?", isPresented: $confirmClear) {
            Button("Clear history", role: .destructive) { state.clearHistory() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Only the list is emptied. Your saved files are not deleted.")
        }
    }
}

struct HistoryRow: View {
    @EnvironmentObject var state: AppState
    let entry: HistoryEntry

    private var existingFiles: [URL] {
        entry.files.filter { state.isDemo || FileManager.default.fileExists(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        HStack(spacing: 14) {
            Image(systemName: entry.kind.symbol)
                .font(.system(size: 17, weight: .medium))
                .foregroundColor(Theme.text)
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.surface))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(entry.kind.label)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Theme.text)
                    badge
                }
                Text(entry.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(Theme.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text("\(HistoryRow.when(entry.date))  ·  \(entry.detail)")
                    .font(.system(size: 12))
                    .foregroundColor(Theme.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if !entry.files.isEmpty {
                let files = existingFiles
                if files.isEmpty {
                    Text("File moved or deleted")
                        .font(.system(size: 11))
                        .foregroundColor(Theme.textFaint)
                } else {
                    Button { state.reveal(files) } label: {
                        Label("Show in Finder", systemImage: "folder")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    Button { NSWorkspace.shared.open(files[0]) } label: {
                        Label("Open", systemImage: "arrow.up.forward.square")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
            }
            Button { state.removeHistory(entry) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(Theme.textSecondary)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Theme.surface))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Remove from the list")
        }
        .padding(14)
        .background(shape.fill(Theme.panel))
        .overlay(shape.strokeBorder(Theme.border, lineWidth: 1))
    }

    @ViewBuilder
    private var badge: some View {
        switch entry.result {
        case .complete: StatusBadge(text: "Complete", symbol: "checkmark", color: Theme.green)
        case .failed: StatusBadge(text: "Error", symbol: "xmark", color: Theme.red)
        case .stopped: StatusBadge(text: "Stopped", symbol: "stop.fill", color: Theme.textSecondary)
        }
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "d MMM yyyy, HH:mm"
        return formatter
    }()

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    static func when(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "Today, " + timeFormatter.string(from: date) }
        if calendar.isDateInYesterday(date) { return "Yesterday, " + timeFormatter.string(from: date) }
        return dayFormatter.string(from: date)
    }
}

// MARK: - Printer

struct PrinterView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PageHeader(
                    symbol: AppSection.printer.symbol,
                    title: "Printer",
                    subtitle: "Status, ink and system settings."
                )

                Card {
                    infoRow("printer", "Printer", state.currentPrinter?.displayName ?? "Not added on this Mac",
                            problem: state.currentPrinter == nil)
                    infoRow("checkmark.circle", "Status", printerStatus, problem: state.currentPrinter?.state == .paused,
                            good: state.currentPrinter?.state == .idle || state.currentPrinter?.state == .printing)
                    infoRow("wifi", "Connection", connection, problem: false)
                    infoRow("scanner", "Scanner", scannerStatus, problem: state.currentScanner == nil && state.manualHost.isEmpty)
                }

                Card {
                    HStack {
                        Label("Ink", systemImage: "drop")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(Theme.text)
                        Spacer()
                        Button { state.loadDetails() } label: {
                            Label("Check again", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(state.detailsLoading)
                    }
                    inkContent
                }

                Card {
                    Label("System", systemImage: "macwindow")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(Theme.text)
                    HStack(spacing: 8) {
                        Button { state.openPrinterSettings() } label: {
                            Label("Printers & Scanners", systemImage: "printer")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        Button { state.openSharingSettings() } label: {
                            Label("Sharing settings", systemImage: "person.2")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        Button { state.openSystemQueue() } label: {
                            Label("Print queue", systemImage: "tray.full")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                    }
                    if state.epsonUtilityURL != nil {
                        Button { state.openEpsonUtility() } label: {
                            Label("Epson Printer Utility", systemImage: "wrench.and.screwdriver")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                    }
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(Theme.red)
                        Text("Avoid head cleaning when the print looks fine. Each cleaning uses a lot of ink. Print a test page first.")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(Theme.red)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    Button { state.printTestPage() } label: {
                        Label("Print test page", systemImage: "doc.badge.gearshape")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                }
            }
            .padding(pagePadding)
        }
        .onAppear {
            if !state.detailsChecked { state.loadDetails() }
        }
    }

    @ViewBuilder
    private var inkContent: some View {
        if state.detailsLoading {
            HStack(spacing: 10) {
                Spinner(size: 16)
                Text("Asking the printer")
                    .font(.system(size: 13))
                    .foregroundColor(Theme.textSecondary)
            }
        } else if let details = state.details, !details.supplies.isEmpty {
            VStack(spacing: 10) {
                ForEach(details.supplies) { supply in
                    HStack(spacing: 12) {
                        Text(inkName(supply.name))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(Theme.text)
                            .frame(width: 120, alignment: .leading)
                        if let percent = supply.percent {
                            GeometryReader { geometry in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Theme.surfaceStrong)
                                    Capsule()
                                        .fill(percent <= 10 ? Theme.red : Theme.strong)
                                        .frame(width: max(6, geometry.size.width * CGFloat(percent) / 100))
                                }
                            }
                            .frame(height: 10)
                            Text("\(percent)%")
                                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                .foregroundColor(percent <= 10 ? Theme.red : Theme.text)
                                .frame(width: 44, alignment: .trailing)
                        } else {
                            Text("The printer does not tell the level")
                                .font(.system(size: 12))
                                .foregroundColor(Theme.textSecondary)
                            Spacer()
                        }
                    }
                }
            }
            Text("On ink tank printers this number is an estimate. Always look at the tanks too.")
            .font(.system(size: 11))
            .foregroundColor(Theme.textSecondary)
        } else {
            Text("This printer does not report ink levels over the network. Look at the ink tanks on the printer.")
            .font(.system(size: 13))
            .foregroundColor(Theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func inkName(_ raw: String) -> String {
        let lower = raw.lowercased()
        if lower.contains("black") { return "Black" }
        if lower.contains("cyan") { return "Cyan" }
        if lower.contains("magenta") { return "Magenta" }
        if lower.contains("yellow") { return "Yellow" }
        if lower.contains("waste") || lower.contains("maintenance") { return "Maintenance box" }
        return raw
    }

    private var printerStatus: String {
        guard let printer = state.currentPrinter else { return "-" }
        switch printer.state {
        case .idle: return "Ready"
        case .printing: return "Printing"
        case .paused: return "Paused"
        case .unknown: return "Unknown"
        }
    }

    private var connection: String {
        guard let uri = state.currentPrinter?.deviceURI else { return "-" }
        if uri.hasPrefix("usb") { return "USB" }
        if uri.hasPrefix("dnssd") || uri.hasPrefix("ipp") || uri.hasPrefix("lpd") || uri.hasPrefix("socket") {
            return "Network (Wi-Fi or cable)"
        }
        return uri.split(separator: ":").first.map(String.init) ?? "-"
    }

    private var scannerStatus: String {
        if !state.manualHost.trimmingCharacters(in: .whitespaces).isEmpty {
            return "Address typed in Settings"
        }
        if let scanner = state.currentScanner {
            return "\(scanner.name)  -  \(scanner.kindLabel)"
        }
        return "Not found yet"
    }

    private func infoRow(_ symbol: String, _ label: String, _ value: String, problem: Bool, good: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(Theme.textSecondary)
                .frame(width: 22)
            Text(label)
                .font(.system(size: 13))
                .foregroundColor(Theme.textSecondary)
                .frame(width: 128, alignment: .leading)
            Text(value)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(problem ? Theme.red : (good ? Theme.green : Theme.text))
                .textSelection(.enabled)
            Spacer()
        }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PageHeader(
                    symbol: AppSection.settings.symbol,
                    title: "Settings",
                    subtitle: "The app works without changing anything here."
                )

                Card {
                    OptionRow(symbol: "printer", label: "Printer") {
                        Picker("", selection: $state.printerID) {
                            Text("Automatic (default printer)").tag("")
                            ForEach(state.printers) { printer in
                                Text(printer.displayName).tag(printer.id)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 320)
                    }
                    OptionRow(symbol: "scanner", label: "Scanner") {
                        Picker("", selection: $state.scannerName) {
                            Text("Automatic").tag("")
                            ForEach(state.scanners) { scanner in
                                Text(scanner.name).tag(scanner.name)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 320)
                    }
                    HStack(spacing: 8) {
                        Button { state.searchAgain() } label: {
                            Label("Search again", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        Button { state.testScanner() } label: {
                            Label("Test scanner", systemImage: "checkmark.shield")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        if let result = state.connectionTest {
                            Image(systemName: "checkmark.circle.fill").foregroundColor(Theme.green)
                            Text(result)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(Theme.text)
                        }
                    }
                }

                Card {
                    OptionRow(symbol: "folder", label: "Save scans in") {
                        Text(state.saveFolderPath)
                            .font(.system(size: 12))
                            .foregroundColor(Theme.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth: 300, alignment: .leading)
                        Button { state.chooseSaveFolder() } label: {
                            Label("Change", systemImage: "folder")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                    }
                    OptionRow(symbol: "checkmark.circle", label: "After saving") {
                        ChoiceBar(
                            options: [
                                (false, "Do nothing"),
                                (true, "Open the file"),
                            ],
                            selection: $state.openAfterSave
                        )
                    }
                }

                Card {
                    OptionRow(
                        symbol: "network",
                        label: "Scanner address",
                        note: "Only if the scanner is not found"
                    ) {
                        TextField("Example: 192.168.1.20", text: $state.manualHost)
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 220)
                            .disableAutocorrection(true)
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("Free. Not for sale. Copyright \u{00A9} 2026 CDAV.IO")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Theme.text)
                    Text("The only official source is github.com/CDAVIO/EpsonOs-Print. Not made by Epson or Apple. EPSON is a trademark of Seiko Epson Corporation.")
                    .font(.system(size: 11))
                    .foregroundColor(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(pagePadding)
        }
    }
}
