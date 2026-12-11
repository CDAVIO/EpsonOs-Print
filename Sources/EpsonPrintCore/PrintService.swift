// EpsonOs Print - Copyright (c) 2026 CDAV.IO - https://github.com/CDAVIO/EpsonOs-Print
// Free. Not for sale and not for commercial use. License: PolyForm Noncommercial 1.0.0 (see LICENSE).

import Foundation

public struct PrinterInfo: Identifiable, Hashable, Sendable {
    public enum State: String, Sendable {
        case idle
        case printing
        case paused
        case unknown
    }

    /// The system queue name, for example "EPSON_L3250_Series".
    public let id: String
    /// The name shown to people, for example "EPSON L3250 Series".
    public var displayName: String
    public var deviceURI: String
    public var state: State
    public var isDefault: Bool
    public var statusText: String

    public init(id: String, displayName: String, deviceURI: String, state: State, isDefault: Bool, statusText: String = "") {
        self.id = id
        self.displayName = displayName
        self.deviceURI = deviceURI
        self.state = state
        self.isDefault = isDefault
        self.statusText = statusText
    }
}

public struct PrintJob: Identifiable, Hashable, Sendable {
    public let id: Int
    public let printer: String
    public let title: String
    public let owner: String
    public let sizeBytes: Int
    public let isActive: Bool

    public init(id: Int, printer: String, title: String, owner: String, sizeBytes: Int, isActive: Bool) {
        self.id = id
        self.printer = printer
        self.title = title
        self.owner = owner
        self.sizeBytes = sizeBytes
        self.isActive = isActive
    }
}

public struct PrintOptions: Equatable, Sendable {
    public var copies: Int
    public var monochrome: Bool
    public var fitToPage: Bool
    public var title: String
    public var bestQuality: Bool

    public init(copies: Int = 1, monochrome: Bool = false, fitToPage: Bool = false, title: String = "EpsonOs Print", bestQuality: Bool = false) {
        self.copies = copies
        self.monochrome = monochrome
        self.fitToPage = fitToPage
        self.title = title
        self.bestQuality = bestQuality
    }
}

/// Printing through the macOS print system (the same one every Mac app uses).
/// It works with any printer that is added in System Settings.
public enum PrintService {
    public struct CommandResult {
        public let status: Int32
        public let output: String
        public let errorOutput: String
    }

    /// Replaceable in tests.
    public static var runner: (_ tool: String, _ arguments: [String]) -> CommandResult = PrintService.runTool

    public static func runTool(_ tool: String, _ arguments: [String]) -> CommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["LANG"] = "C"
        environment["LC_ALL"] = "C"
        process.environment = environment
        let out = Pipe()
        let err = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return CommandResult(status: -1, output: "", errorOutput: error.localizedDescription)
        }
        // Read both pipes fully before waiting, so a long answer can never block the tool.
        var outData = Data()
        var errData = Data()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global().async {
            outData = out.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        group.enter()
        DispatchQueue.global().async {
            errData = err.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        if group.wait(timeout: .now() + 30) == .timedOut {
            process.terminate()
            return CommandResult(status: -2, output: "", errorOutput: "timeout")
        }
        process.waitUntilExit()
        return CommandResult(
            status: process.terminationStatus,
            output: String(data: outData, encoding: .utf8) ?? "",
            errorOutput: String(data: errData, encoding: .utf8) ?? ""
        )
    }

    // MARK: Printers

    public static func printers() -> [PrinterInfo] {
        // Only printers that are added in System Settings (not every printer seen on the network).
        let uriText = runner("/usr/bin/lpstat", ["-v"]).output
        let uris = parseDeviceURIs(uriText)
        let names: [String] = uriText.split(separator: "\n").compactMap { line in
            guard line.hasPrefix("device for "), let colon = line.firstIndex(of: ":") else { return nil }
            return String(line[line.index(line.startIndex, offsetBy: 11)..<colon])
        }
        if names.isEmpty { return [] }

        let defaultName = parseDefault(runner("/usr/bin/lpstat", ["-d"]).output)
        let states = parseStates(runner("/usr/bin/lpstat", ["-p"]).output)

        return names.map { name in
            let state = states[name] ?? (.unknown, "")
            let info = parseOption("printer-info", in: runner("/usr/bin/lpoptions", ["-p", name]).output)
            return PrinterInfo(
                id: name,
                displayName: (info?.isEmpty == false ? info! : name.replacingOccurrences(of: "_", with: " ")),
                deviceURI: uris[name] ?? "",
                state: state.0,
                isDefault: name == defaultName,
                statusText: state.1
            )
        }
    }

    static func parseDefault(_ text: String) -> String? {
        // "system default destination: EPSON_L3250_Series"
        guard let colon = text.firstIndex(of: ":") else { return nil }
        let name = text[text.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }

    static func parseDeviceURIs(_ text: String) -> [String: String] {
        // "device for EPSON_L3250_Series: dnssd://..."
        var map: [String: String] = [:]
        for line in text.split(separator: "\n") {
            guard line.hasPrefix("device for "), let colon = line.firstIndex(of: ":") else { continue }
            let name = line[line.index(line.startIndex, offsetBy: 11)..<colon]
            let uri = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            map[String(name)] = uri
        }
        return map
    }

    static func parseStates(_ text: String) -> [String: (PrinterInfo.State, String)] {
        // "printer NAME is idle.  enabled since ..."
        // "printer NAME now printing NAME-12.  enabled since ..."
        // "printer NAME disabled since ... -" followed by an indented reason line
        var map: [String: (PrinterInfo.State, String)] = [:]
        var current: String?
        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine)
            if line.hasPrefix("printer ") {
                let parts = line.split(separator: " ", maxSplits: 2).map(String.init)
                guard parts.count >= 3 else { continue }
                let name = parts[1]
                let rest = parts[2]
                current = name
                if rest.hasPrefix("disabled") {
                    map[name] = (.paused, "")
                } else if rest.hasPrefix("now printing") {
                    map[name] = (.printing, "")
                } else if rest.hasPrefix("is idle") {
                    map[name] = (.idle, "")
                } else {
                    map[name] = (.unknown, "")
                }
            } else if let name = current, line.hasPrefix("\t") || line.hasPrefix(" ") {
                let reason = line.trimmingCharacters(in: .whitespaces)
                if !reason.isEmpty, var entry = map[name], entry.1.isEmpty {
                    entry.1 = reason
                    map[name] = entry
                }
            }
        }
        return map
    }

    static func parseOption(_ key: String, in text: String) -> String? {
        // lpoptions prints: key=value key='value with spaces' ...
        guard let range = text.range(of: "\(key)=") else { return nil }
        let rest = text[range.upperBound...]
        if rest.hasPrefix("'") {
            let body = rest.dropFirst()
            if let end = body.firstIndex(of: "'") { return String(body[..<end]) }
            return String(body)
        }
        let end = rest.firstIndex(where: { $0 == " " || $0 == "\n" }) ?? rest.endIndex
        return String(rest[..<end])
    }

    // MARK: Printing

    /// Driver options that make the printer use only black ink.
    public static func monochromeOptions(printer: String) -> [String] {
        let listing = runner("/usr/bin/lpoptions", ["-p", printer, "-l"]).output
        return monochromeOptions(fromListing: listing)
    }

    static func monochromeOptions(fromListing listing: String) -> [String] {
        var options = ["print-color-mode=monochrome"]
        for line in listing.split(separator: "\n") {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].split(separator: "/").first.map(String.init) ?? ""
            let choices = line[line.index(after: colon)...]
                .split(separator: " ").map { $0.replacingOccurrences(of: "*", with: "") }
            switch key {
            case "EPIJ_Ink_":
                // Epson driver: 0 means "Grayscale: On".
                if choices.contains("0") { options.append("EPIJ_Ink_=0") }
            case "ColorModel":
                if let choice = ["Gray", "Grayscale", "Mono", "KGray"].first(where: { choices.contains($0) }) {
                    options.append("ColorModel=\(choice)")
                }
            case "Ink":
                if let choice = ["MONO", "Mono", "Black"].first(where: { choices.contains($0) }) {
                    options.append("Ink=\(choice)")
                }
            case "ColorMode", "HPColorMode", "CNColorMode", "BRMonoColor":
                if let choice = ["Mono", "Monochrome", "Grayscale", "grayscale", "mono", "Gray"].first(where: { choices.contains($0) }) {
                    options.append("\(key)=\(choice)")
                }
            default:
                break
            }
        }
        return options
    }

    @discardableResult
    public static func printFile(_ file: URL, printer: String, options: PrintOptions) throws -> Int {
        var arguments = ["-d", printer, "-n", String(max(1, min(99, options.copies))), "-t", options.title]
        arguments += ["-o", "media=A4"]
        if options.fitToPage { arguments += ["-o", "fit-to-page"] }
        if options.monochrome {
            for option in monochromeOptions(printer: printer) { arguments += ["-o", option] }
        }
        if options.bestQuality { arguments += ["-o", "print-quality=5"] }
        arguments += ["--", file.path]

        let result = runner("/usr/bin/lp", arguments)
        guard result.status == 0 else {
            let message = result.errorOutput.trimmingCharacters(in: .whitespacesAndNewlines)
            throw ScanError.printFailed(message.isEmpty ? "lp \(result.status)" : message)
        }
        return parseJobID(result.output) ?? 0
    }

    static func parseJobID(_ text: String) -> Int? {
        // "request id is EPSON_L3250_Series-12 (1 file(s))"
        guard let range = text.range(of: "request id is ") else { return nil }
        let token = text[range.upperBound...].split(separator: " ").first.map(String.init) ?? ""
        guard let dash = token.lastIndex(of: "-") else { return nil }
        return Int(token[token.index(after: dash)...])
    }

    // MARK: Queue

    public static func jobs(printer: String) -> [PrintJob] {
        parseQueue(runner("/usr/bin/lpq", ["-P", printer]).output, printer: printer)
    }

    static func parseQueue(_ text: String, printer: String) -> [PrintJob] {
        // Rank    Owner   Job     File(s)                         Total Size
        // active  you     12      Scan copy                       1024 bytes
        var jobs: [PrintJob] = []
        var inTable = false
        for rawLine in text.split(separator: "\n") {
            let line = String(rawLine)
            if line.hasPrefix("Rank") { inTable = true; continue }
            guard inTable else { continue }
            let parts = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            guard parts.count >= 5, let jobID = Int(parts[2]) else { continue }
            var size = 0
            var titleParts = Array(parts[3...])
            if titleParts.count >= 2, titleParts.last == "bytes", let n = Int(titleParts[titleParts.count - 2]) {
                size = n
                titleParts.removeLast(2)
            }
            let title = titleParts.joined(separator: " ")
            jobs.append(PrintJob(
                id: jobID, printer: printer, title: title.isEmpty ? "-" : title,
                owner: parts[1], sizeBytes: size, isActive: parts[0] == "active"
            ))
        }
        return jobs
    }

    public static func cancel(job: PrintJob) -> Bool {
        runner("/usr/bin/cancel", ["\(job.printer)-\(job.id)"]).status == 0
    }

    public static func cancelAll(printer: String) -> Bool {
        runner("/usr/bin/cancel", ["-a", printer]).status == 0
    }

    /// Starts a paused printer queue again.
    public static func resume(printer: String) -> Bool {
        runner("/usr/sbin/cupsenable", [printer]).status == 0
    }
}
