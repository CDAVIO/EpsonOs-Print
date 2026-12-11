// EpsonOs Print - Copyright (c) 2026 CDAV.IO - https://github.com/CDAVIO/EpsonOs-Print
// Free. Not for sale and not for commercial use. License: PolyForm Noncommercial 1.0.0 (see LICENSE).

import Foundation

/// Ink or toner level reported by the printer itself.
public struct SupplyLevel: Identifiable, Hashable, Sendable {
    public let name: String
    /// 0...100, or nil when the printer does not tell.
    public let percent: Int?
    public let colorHex: String?
    public var id: String { name }

    public init(name: String, percent: Int?, colorHex: String?) {
        self.name = name
        self.percent = percent
        self.colorHex = colorHex
    }
}

public struct PrinterDetails: Equatable, Sendable {
    public var model: String = ""
    public var stateReasons: [String] = []
    public var supplies: [SupplyLevel] = []
    public init() {}
}

/// Asks a printer for its details with the standard Internet Printing Protocol.
public final class IPPClient: NSObject, URLSessionDelegate {
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 15
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()

    public override init() {}

    public func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
    }

    public func details(host: String, port: Int, secure: Bool, path: String) throws -> PrinterDetails {
        let cleanPath = "/" + path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        var components = URLComponents()
        components.scheme = secure ? "https" : "http"
        components.host = host
        components.port = port
        components.path = cleanPath
        guard let url = components.url else { throw ScanError.cannotConnect("bad address") }

        let printerURI = "\(secure ? "ipps" : "ipp")://\(host):\(port)\(cleanPath)"
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/ipp", forHTTPHeaderField: "Content-Type")
        request.httpBody = IPPCodec.getPrinterAttributes(printerURI: printerURI, attributes: [
            "printer-make-and-model", "printer-state-reasons",
            "marker-names", "marker-levels", "marker-colors",
        ])

        let semaphore = DispatchSemaphore(value: 0)
        let box = ResultBox<Data>()
        let task = session.dataTask(with: request) { data, response, error in
            if let http = response as? HTTPURLResponse, http.statusCode == 200, let data {
                box.set(.success(data))
            } else if let http = response as? HTTPURLResponse {
                box.set(.failure(.protocolError("IPP HTTP \(http.statusCode)")))
            } else if let error = error as? URLError {
                box.set(.failure(ESCLScanner.map(error)))
            } else {
                box.set(.failure(.cannotConnect("no answer")))
            }
            semaphore.signal()
        }
        task.resume()
        if semaphore.wait(timeout: .now() + 20) == .timedOut {
            task.cancel()
            throw ScanError.timeout
        }
        return IPPCodec.details(from: IPPCodec.parse(try box.get()))
    }
}

enum IPPCodec {
    static func getPrinterAttributes(printerURI: String, attributes: [String]) -> Data {
        var data = Data([0x02, 0x00, 0x00, 0x0B, 0x00, 0x00, 0x00, 0x01]) // IPP 2.0, Get-Printer-Attributes, request 1
        data.append(0x01) // operation attributes
        append(&data, tag: 0x47, name: "attributes-charset", value: "utf-8")
        append(&data, tag: 0x48, name: "attributes-natural-language", value: "en")
        append(&data, tag: 0x45, name: "printer-uri", value: printerURI)
        for (index, attribute) in attributes.enumerated() {
            append(&data, tag: 0x44, name: index == 0 ? "requested-attributes" : "", value: attribute)
        }
        data.append(0x03) // end
        return data
    }

    private static func append(_ data: inout Data, tag: UInt8, name: String, value: String) {
        let nameBytes = Array(name.utf8)
        let valueBytes = Array(value.utf8)
        data.append(tag)
        data.append(UInt8(nameBytes.count >> 8)); data.append(UInt8(nameBytes.count & 0xff))
        data.append(contentsOf: nameBytes)
        data.append(UInt8(valueBytes.count >> 8)); data.append(UInt8(valueBytes.count & 0xff))
        data.append(contentsOf: valueBytes)
    }

    enum Value: Equatable {
        case integer(Int)
        case text(String)
    }

    /// Returns attribute name -> list of values.
    static func parse(_ data: Data) -> [String: [Value]] {
        let bytes = [UInt8](data)
        var result: [String: [Value]] = [:]
        guard bytes.count > 8 else { return result }
        var i = 8
        var currentName = ""
        while i < bytes.count {
            let tag = bytes[i]
            i += 1
            if tag == 0x03 { break }
            if tag < 0x10 { continue } // start of a new group
            guard i + 2 <= bytes.count else { break }
            let nameLength = (Int(bytes[i]) << 8) | Int(bytes[i + 1])
            i += 2
            guard i + nameLength + 2 <= bytes.count else { break }
            if nameLength > 0 {
                currentName = String(bytes: bytes[i..<(i + nameLength)], encoding: .utf8) ?? ""
            }
            i += nameLength
            let valueLength = (Int(bytes[i]) << 8) | Int(bytes[i + 1])
            i += 2
            guard i + valueLength <= bytes.count else { break }
            let valueBytes = bytes[i..<(i + valueLength)]
            i += valueLength

            let value: Value?
            switch tag {
            case 0x21, 0x23: // integer, enum
                if valueLength == 4 {
                    let raw = valueBytes.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
                    value = .integer(Int(Int32(bitPattern: raw)))
                } else {
                    value = nil
                }
            case 0x41, 0x42, 0x44, 0x45, 0x47, 0x48, 0x49: // text, name, keyword, uri, charset, language, mime
                value = .text(String(bytes: valueBytes, encoding: .utf8) ?? "")
            default:
                value = nil
            }
            if let value, !currentName.isEmpty {
                result[currentName, default: []].append(value)
            }
        }
        return result
    }

    static func details(from attributes: [String: [Value]]) -> PrinterDetails {
        var details = PrinterDetails()
        if case .text(let model)? = attributes["printer-make-and-model"]?.first {
            details.model = model
        }
        details.stateReasons = (attributes["printer-state-reasons"] ?? []).compactMap {
            if case .text(let reason) = $0, reason != "none" { return reason }
            return nil
        }
        let names = attributes["marker-names"] ?? []
        let levels = attributes["marker-levels"] ?? []
        let colors = attributes["marker-colors"] ?? []
        for (index, entry) in names.enumerated() {
            guard case .text(let name) = entry else { continue }
            var percent: Int?
            if index < levels.count, case .integer(let level) = levels[index], (0...100).contains(level) {
                percent = level
            }
            var hex: String?
            if index < colors.count, case .text(let color) = colors[index], color.hasPrefix("#") {
                hex = color
            }
            details.supplies.append(SupplyLevel(name: name, percent: percent, colorHex: hex))
        }
        return details
    }
}

/// Finds where a system printer lives on the network.
public enum PrinterLocator {
    public struct Address: Equatable {
        public var host: String
        public var port: Int
        public var secure: Bool
        public var path: String

        public init(host: String, port: Int, secure: Bool, path: String) {
            self.host = host
            self.port = port
            self.secure = secure
            self.path = path
        }
    }

    /// Reads addresses like `ipp://192.168.1.5/ipp/print` directly.
    public static func directAddress(deviceURI: String) -> Address? {
        guard let components = URLComponents(string: deviceURI),
              let scheme = components.scheme, scheme == "ipp" || scheme == "ipps",
              let host = components.host, !host.isEmpty
        else { return nil }
        let path = components.path.isEmpty ? "/ipp/print" : components.path
        return Address(host: host, port: components.port ?? 631, secure: scheme == "ipps", path: path)
    }

    /// Reads the Bonjour name from addresses like `dnssd://EPSON%20L3250._ipps._tcp.local./?uuid=...`.
    public static func bonjourService(deviceURI: String) -> NetworkService? {
        guard deviceURI.hasPrefix("dnssd://") else { return nil }
        let rest = deviceURI.dropFirst("dnssd://".count)
        let hostPart = rest.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
        guard let decoded = hostPart.removingPercentEncoding else { return nil }
        for kind in [NetworkService.Kind.ippSecure, .ipp] {
            if let range = decoded.range(of: ".\(kind.rawValue).") {
                let name = String(decoded[..<range.lowerBound])
                let domain = String(decoded[range.upperBound...])
                return NetworkService(name: name, kind: kind, domain: domain.isEmpty ? "local." : domain)
            }
        }
        return nil
    }
}
