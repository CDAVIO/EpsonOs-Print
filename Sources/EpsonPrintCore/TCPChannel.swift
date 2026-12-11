// EpsonOs Print - Copyright (c) 2026 CDAV.IO - https://github.com/CDAVIO/EpsonOs-Print
// Free. Not for sale and not for commercial use. License: PolyForm Noncommercial 1.0.0 (see LICENSE).

import Foundation
import Network

/// A small blocking TCP connection. It is used from a background thread only.
/// Every call has a time limit, so the app can never hang forever.
final class TCPChannel {
    private let connection: NWConnection
    private let queue: DispatchQueue
    private let lock = NSLock()
    private var waitingError: NWError?

    init(endpoint: NWEndpoint, tls: Bool) {
        let ioQueue = DispatchQueue(label: "io.cdav.epsonprint.tcp")
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = 10

        let parameters: NWParameters
        if tls {
            // Scanners use a self-made certificate on the home network, so it cannot be checked
            // against a public authority. The connection stays inside the local network.
            let options = NWProtocolTLS.Options()
            sec_protocol_options_set_verify_block(
                options.securityProtocolOptions,
                { _, _, complete in complete(true) },
                ioQueue
            )
            parameters = NWParameters(tls: options, tcp: tcp)
        } else {
            parameters = NWParameters(tls: nil, tcp: tcp)
        }
        parameters.includePeerToPeer = false

        queue = ioQueue
        connection = NWConnection(to: endpoint, using: parameters)
    }

    /// The IP address and port the connection really uses (known after `open`).
    var remoteHostPort: (host: String, port: Int)? {
        guard let endpoint = connection.currentPath?.remoteEndpoint else { return nil }
        if case let .hostPort(host, port) = endpoint {
            var text: String
            switch host {
            case .ipv4(let address): text = "\(address)"
            case .ipv6(let address): text = "\(address)"
            case .name(let name, _): text = name
            @unknown default: text = "\(host)"
            }
            // "192.168.1.5%en0" -> "192.168.1.5"
            if !text.contains(":"), let percent = text.firstIndex(of: "%") {
                text = String(text[..<percent])
            }
            return (text, Int(port.rawValue))
        }
        return nil
    }

    func open(timeout: TimeInterval) throws {
        let semaphore = DispatchSemaphore(value: 0)
        let box = ResultBox<Void>()

        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                if box.set(.success(())) { semaphore.signal() }
            case .failed(let error):
                if box.set(.failure(TCPChannel.map(error))) { semaphore.signal() }
            case .waiting(let error):
                self?.setWaiting(error)
                if case .posix(let code) = error, code == .ECONNREFUSED {
                    if box.set(.failure(TCPChannel.map(error))) { semaphore.signal() }
                }
            case .cancelled:
                if box.set(.failure(.connectionLost)) { semaphore.signal() }
            default:
                break
            }
        }
        connection.start(queue: queue)

        if semaphore.wait(timeout: .now() + timeout) == .timedOut {
            let waiting = currentWaiting()
            connection.stateUpdateHandler = nil
            connection.cancel()
            if let waiting { throw TCPChannel.map(waiting) }
            throw ScanError.timeout
        }
        do {
            try box.get()
        } catch {
            connection.stateUpdateHandler = nil
            connection.cancel()
            throw error
        }
        connection.stateUpdateHandler = nil
    }

    func send(_ data: Data, timeout: TimeInterval = 20) throws {
        if data.isEmpty { return }
        let semaphore = DispatchSemaphore(value: 0)
        let box = ResultBox<Void>()
        connection.send(content: data, completion: .contentProcessed { error in
            if let error {
                box.set(.failure(TCPChannel.map(error)))
            } else {
                box.set(.success(()))
            }
            semaphore.signal()
        })
        if semaphore.wait(timeout: .now() + timeout) == .timedOut {
            connection.cancel()
            throw ScanError.timeout
        }
        try box.get()
    }

    /// Reads exactly `count` bytes. `timeout` is the longest silence allowed between two pieces.
    func receive(_ count: Int, timeout: TimeInterval) throws -> Data {
        if count <= 0 { return Data() }
        var output = Data()
        output.reserveCapacity(count)

        while output.count < count {
            let semaphore = DispatchSemaphore(value: 0)
            let box = ResultBox<Data>()
            let want = min(count - output.count, 1 << 20)
            connection.receive(minimumIncompleteLength: 1, maximumLength: want) { data, _, isComplete, error in
                if let data, !data.isEmpty {
                    box.set(.success(data))
                } else if let error {
                    box.set(.failure(TCPChannel.map(error)))
                } else if isComplete {
                    box.set(.failure(.connectionLost))
                } else {
                    box.set(.success(Data()))
                }
                semaphore.signal()
            }
            if semaphore.wait(timeout: .now() + timeout) == .timedOut {
                connection.cancel()
                throw ScanError.timeout
            }
            output.append(try box.get())
        }
        return output
    }

    func close() {
        connection.stateUpdateHandler = nil
        connection.cancel()
    }

    private func setWaiting(_ error: NWError) {
        lock.lock(); waitingError = error; lock.unlock()
    }

    private func currentWaiting() -> NWError? {
        lock.lock(); defer { lock.unlock() }
        return waitingError
    }

    static func map(_ error: NWError) -> ScanError {
        switch error {
        case .posix(let code):
            switch code {
            case .ECONNREFUSED: return .cannotConnect("refused")
            case .EHOSTUNREACH, .ENETUNREACH, .EHOSTDOWN, .ENETDOWN: return .cannotConnect("unreachable")
            case .ETIMEDOUT: return .timeout
            case .ECONNRESET, .EPIPE, .ENOTCONN, .ECONNABORTED: return .connectionLost
            case .ECANCELED: return .connectionLost
            default: return .cannotConnect("posix \(code.rawValue)")
            }
        case .dns(let code):
            // -65570 = kDNSServiceErr_PolicyDenied: macOS "Local Network" permission is off.
            if code == -65570 { return .localNetworkDenied }
            return .cannotConnect("dns \(code)")
        case .tls(let status):
            return .cannotConnect("tls \(status)")
        default:
            return .cannotConnect("network")
        }
    }
}
