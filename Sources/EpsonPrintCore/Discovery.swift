// EpsonOs Print - Copyright (c) 2026 CDAV.IO - https://github.com/CDAVIO/EpsonOs-Print
// Free. Not for sale and not for commercial use. License: PolyForm Noncommercial 1.0.0 (see LICENSE).

import Foundation
import Network

/// A scanner or printer service found on the local network with Bonjour.
public struct NetworkService: Hashable, Identifiable, Sendable {
    public enum Kind: String, Sendable {
        case epsonScan = "_scanner._tcp"
        case airScan = "_uscan._tcp"
        case airScanSecure = "_uscans._tcp"
        case ipp = "_ipp._tcp"
        case ippSecure = "_ipps._tcp"
    }

    public let name: String
    public let kind: Kind
    public let domain: String
    public let txt: [String: String]

    public var id: String { "\(kind.rawValue)|\(name)" }

    public init(name: String, kind: Kind, domain: String = "local.", txt: [String: String] = [:]) {
        self.name = name
        self.kind = kind
        self.domain = domain
        self.txt = txt
    }

    public var endpoint: NWEndpoint {
        .service(name: name, type: kind.rawValue, domain: domain, interface: nil)
    }

    public static func == (lhs: NetworkService, rhs: NetworkService) -> Bool { lhs.id == rhs.id }
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// A scanner the user can pick. One device can offer more than one way to scan.
public struct ScannerDevice: Hashable, Identifiable, Sendable {
    public let name: String
    public let services: [NetworkService]
    public var id: String { name }

    public init(name: String, services: [NetworkService]) {
        self.name = name
        self.services = services
    }

    /// Short text for the settings list, for example "Epson network scan".
    public var kindLabel: String {
        if services.contains(where: { $0.kind == .epsonScan }) { return "Epson network scan" }
        return "AirScan"
    }
}

/// Watches the local network for scanners and printers.
public final class NetworkBrowser {
    public enum State: Equatable, Sendable {
        case searching
        case denied
        case failed(String)
    }

    public var onChange: (([NetworkService], State) -> Void)?

    private var browsers: [NWBrowser] = []
    private var results: [NetworkService.Kind: [NetworkService]] = [:]
    private var state: State = .searching
    private let queue = DispatchQueue(label: "io.cdav.epsonprint.browser")

    public init() {}

    public func start() {
        queue.async { [weak self] in
            guard let self, self.browsers.isEmpty else { return }
            let kinds: [NetworkService.Kind] = [.epsonScan, .airScan, .airScanSecure, .ipp, .ippSecure]
            for kind in kinds {
                let parameters = NWParameters()
                parameters.includePeerToPeer = false
                let browser = NWBrowser(
                    for: .bonjourWithTXTRecord(type: kind.rawValue, domain: "local."),
                    using: parameters
                )
                browser.stateUpdateHandler = { [weak self] newState in
                    guard let self else { return }
                    switch newState {
                    case .waiting(let error), .failed(let error):
                        if case .dns(let code) = error, code == -65570 {
                            self.state = .denied
                        } else {
                            self.state = .failed("\(error)")
                        }
                        self.publish()
                    case .ready:
                        if self.state != .searching {
                            self.state = .searching
                            self.publish()
                        }
                    default:
                        break
                    }
                }
                browser.browseResultsChangedHandler = { [weak self] found, _ in
                    guard let self else { return }
                    var list: [NetworkService] = []
                    for result in found {
                        guard case let .service(name, _, domain, _) = result.endpoint else { continue }
                        var txt: [String: String] = [:]
                        if case let .bonjour(record) = result.metadata {
                            for (key, entry) in record {
                                if case let .string(text) = entry { txt[key] = text }
                            }
                        }
                        list.append(NetworkService(name: name, kind: kind, domain: domain, txt: txt))
                    }
                    self.results[kind] = list
                    self.publish()
                }
                browser.start(queue: self.queue)
                self.browsers.append(browser)
            }
        }
    }

    public func stop() {
        queue.async { [weak self] in
            self?.browsers.forEach { $0.cancel() }
            self?.browsers.removeAll()
        }
    }

    public func restart() {
        queue.async { [weak self] in
            guard let self else { return }
            self.browsers.forEach { $0.cancel() }
            self.browsers.removeAll()
            self.results.removeAll()
            self.state = .searching
            self.publish()
        }
        start()
    }

    private func publish() {
        var all: [NetworkService] = []
        var seen = Set<String>()
        for list in results.values {
            for service in list where !seen.contains(service.id) {
                seen.insert(service.id)
                all.append(service)
            }
        }
        all.sort { $0.id < $1.id }
        onChange?(all, state)
    }

    /// Groups scan services by device name.
    public static func scanners(from services: [NetworkService]) -> [ScannerDevice] {
        var grouped: [String: [NetworkService]] = [:]
        for service in services {
            switch service.kind {
            case .epsonScan, .airScan, .airScanSecure:
                grouped[service.name, default: []].append(service)
            default:
                break
            }
        }
        return grouped
            .map { ScannerDevice(name: $0.key, services: $0.value.sorted { $0.kind.rawValue < $1.kind.rawValue }) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

/// Finds the real IP address and port behind a Bonjour service.
public enum ServiceResolver {
    public static func resolve(_ endpoint: NWEndpoint, timeout: TimeInterval = 8) throws -> (host: String, port: Int) {
        // Prefer IPv4: it is simple to use in an address and every home printer has it.
        for version in [NWProtocolIP.Options.Version.v4, .any] {
            let tcp = NWProtocolTCP.Options()
            tcp.connectionTimeout = Int(timeout)
            let parameters = NWParameters(tls: nil, tcp: tcp)
            if let ip = parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options {
                ip.version = version
            }
            let connection = NWConnection(to: endpoint, using: parameters)
            let semaphore = DispatchSemaphore(value: 0)
            let box = ResultBox<(String, Int)>()
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if case let .hostPort(host, port)? = connection.currentPath?.remoteEndpoint {
                        var text: String
                        switch host {
                        case .ipv4(let address): text = "\(address)"
                        case .ipv6(let address): text = "\(address)"
                        case .name(let name, _): text = name
                        @unknown default: text = "\(host)"
                        }
                        if !text.contains(":"), let percent = text.firstIndex(of: "%") {
                            text = String(text[..<percent])
                        }
                        if box.set(.success((text, Int(port.rawValue)))) { semaphore.signal() }
                    } else if box.set(.failure(.cannotConnect("no address"))) {
                        semaphore.signal()
                    }
                case .failed(let error):
                    if box.set(.failure(TCPChannel.map(error))) { semaphore.signal() }
                case .waiting(let error):
                    if case .dns = error, box.set(.failure(TCPChannel.map(error))) { semaphore.signal() }
                default:
                    break
                }
            }
            connection.start(queue: DispatchQueue.global(qos: .userInitiated))
            let timedOut = semaphore.wait(timeout: .now() + timeout) == .timedOut
            connection.stateUpdateHandler = nil
            connection.cancel()
            if !timedOut, let value = try? box.get() {
                return (value.0, value.1)
            }
            if version == .any {
                if timedOut { throw ScanError.timeout }
                _ = try box.get()
            }
        }
        throw ScanError.cannotConnect("unreachable")
    }
}

/// Builds the right scan connection for a device, best choice first.
public enum ScannerConnector {
    /// Ways to scan with a found device. Epson's own protocol is tried first when present.
    public static func backends(for device: ScannerDevice) -> [() throws -> ScanBackend] {
        var list: [() throws -> ScanBackend] = []
        let ordered = device.services.sorted { rank($0.kind) < rank($1.kind) }
        for service in ordered {
            switch service.kind {
            case .epsonScan:
                list.append { ESCI2Scanner(endpoint: service.endpoint) }
            case .airScan, .airScanSecure:
                list.append {
                    let address = try ServiceResolver.resolve(service.endpoint)
                    guard let scanner = ESCLScanner(
                        host: address.host, port: address.port,
                        secure: service.kind == .airScanSecure,
                        resourcePath: service.txt["rs"] ?? "eSCL"
                    ) else { throw ScanError.cannotConnect("bad address") }
                    return scanner
                }
            default:
                break
            }
        }
        return list
    }

    /// Ways to scan when the user typed an IP address by hand.
    public static func backends(forHost host: String) -> [() throws -> ScanBackend] {
        var list: [() throws -> ScanBackend] = [{ ESCI2Scanner(host: host, port: 1865) }]
        for (port, secure) in [(443, true), (80, false), (8080, false)] {
            list.append {
                guard let scanner = ESCLScanner(host: host, port: port, secure: secure) else {
                    throw ScanError.cannotConnect("bad address")
                }
                return scanner
            }
        }
        return list
    }

    private static func rank(_ kind: NetworkService.Kind) -> Int {
        switch kind {
        case .epsonScan: return 0
        case .airScanSecure: return 1
        case .airScan: return 2
        default: return 9
        }
    }

    /// Scans one page. If the first way does not work, the next one is tried.
    public static func scan(
        using factories: [() throws -> ScanBackend],
        settings: ScanSettings,
        progress: @escaping (ScanProgress) -> Void,
        isCancelled: @escaping () -> Bool
    ) throws -> ScannedPage {
        guard !factories.isEmpty else { throw ScanError.scannerNotFound }
        var firstError: ScanError?
        for factory in factories {
            do {
                let backend = try factory()
                return try backend.scan(settings: settings, progress: progress, isCancelled: isCancelled)
            } catch let error as ScanError {
                switch error {
                case .cancelled, .busy, .coverOpen, .paperJam, .localNetworkDenied, .timeout:
                    throw error // trying another way will not help
                case .cannotConnect(let why) where why == "unreachable":
                    throw error // the device is off or not on this network
                default:
                    if firstError == nil { firstError = error }
                }
            } catch {
                if firstError == nil { firstError = .protocolError("\(error)") }
            }
            if isCancelled() { throw ScanError.cancelled }
        }
        throw firstError ?? ScanError.scannerNotFound
    }
}
