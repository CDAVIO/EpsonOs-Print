// EpsonOs Print - Copyright (c) 2026 CDAV.IO - https://github.com/CDAVIO/EpsonOs-Print
// Free. Not for sale and not for commercial use. License: PolyForm Noncommercial 1.0.0 (see LICENSE).

import Foundation

/// What was done: a scan saved as a file, a copy, or a print.
enum HistoryKind: String, Codable, CaseIterable {
    case scanPDF, scanJPG, scanBoth, copyBW, copyColor, printBW, printColor, testPage

    var label: String {
        switch self {
        case .scanPDF: return "Scan to PDF"
        case .scanJPG: return "Scan to JPG"
        case .scanBoth: return "Scan to PDF + JPG"
        case .copyBW: return "Copy black and white"
        case .copyColor: return "Copy color"
        case .printBW: return "Print black and white"
        case .printColor: return "Print color"
        case .testPage: return "Test page"
        }
    }

    var symbol: String {
        switch self {
        case .scanPDF: return "doc.richtext"
        case .scanJPG: return "photo"
        case .scanBoth: return "doc.on.doc"
        case .copyBW: return "circle.lefthalf.filled"
        case .copyColor: return "paintpalette"
        case .printBW, .printColor: return "printer"
        case .testPage: return "doc.badge.gearshape"
        }
    }

    var group: HistoryGroup {
        switch self {
        case .scanPDF, .scanJPG, .scanBoth: return .scan
        case .copyBW, .copyColor: return .copy
        case .printBW, .printColor, .testPage: return .print
        }
    }
}

enum HistoryGroup: String { case all, scan, copy, print }

enum HistoryResult: String, Codable { case complete, failed, stopped }

struct HistoryEntry: Identifiable, Codable, Equatable {
    var id = UUID()
    var date = Date()
    var kind: HistoryKind
    var result: HistoryResult
    /// File name or what was copied.
    var title: String
    /// Short facts: pages, copies, printer, or the reason of an error.
    var detail: String
    /// Paths of the saved files. Empty for copies and prints.
    var files: [String] = []
}

/// Keeps the list of past jobs in one small file on this Mac. Nothing is sent anywhere.
/// Only names and paths are stored, never the scanned pictures.
final class HistoryStore {
    static let limit = 200
    private let file: URL?

    /// `file` nil keeps the list in memory only (used for demos and tests).
    init(file: URL?) {
        self.file = file
    }

    static var defaultFile: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return base.appendingPathComponent("EpsonOs Print", isDirectory: true).appendingPathComponent("history.json")
    }

    func load() -> [HistoryEntry] {
        guard let file, let data = try? Data(contentsOf: file) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([HistoryEntry].self, from: data)) ?? []
    }

    func save(_ entries: [HistoryEntry]) {
        guard let file else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted]
        guard let data = try? encoder.encode(Array(entries.prefix(HistoryStore.limit))) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }
}
