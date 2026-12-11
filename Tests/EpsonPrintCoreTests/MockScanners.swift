// EpsonOs Print - Copyright (c) 2026 CDAV.IO - https://github.com/CDAVIO/EpsonOs-Print
// Free. Not for sale and not for commercial use. License: PolyForm Noncommercial 1.0.0 (see LICENSE).

import Foundation
import Network
@testable import EpsonPrintCore

/// A pretend Epson network scanner that speaks the same protocol on a local port.
final class MockEpsonScanner {
    struct Behavior {
        var supportsJPEG = false
        var dummyBytes = 0
        var busyReplies = 0
        var refuseToneCurve = false
        var failWith: String? = nil // for example "FB  OPN "
        var maxWidth100 = 850
        var maxHeight100 = 1170
        var sendWelcome = true
        var model = "L3250 Series"
        /// nil = any resolution from 75 to 1200. A list = only these values.
        var resolutions: [Int]? = nil
        var grayOnly = false
        var alignment = "LEFT"

        /// Made-up profiles in the shape of other Epson families. They cover the choices the
        /// protocol allows (picture format, resolution list, glass size, paper position),
        /// not recordings of real devices.
        static func profile(_ name: String) -> Behavior {
            var behavior = Behavior()
            behavior.model = name
            switch name {
            case "ET-2850 Series": // ink tank, JPEG, free resolution
                behavior.supportsJPEG = true
            case "XP-4200 Series": // home model, raw pixels only, fixed list
                behavior.resolutions = [75, 100, 150, 300, 600]
            case "WF-2930 Series": // office model, JPEG, list without 150
                behavior.supportsJPEG = true
                behavior.resolutions = [100, 200, 300, 600, 1200]
            case "ET-15000 Series": // long glass, paper in the middle
                behavior.supportsJPEG = true
                behavior.maxHeight100 = 1400
                behavior.alignment = "CNTR"
            case "L1210 Mono": // only black and white, padding bytes in every line
                behavior.grayOnly = true
                behavior.dummyBytes = 3
                behavior.resolutions = [150, 300, 600]
            default:
                break
            }
            return behavior
        }
    }

    var behavior: Behavior
    private(set) var port: Int = 0
    private(set) var receivedParameters: [Data] = []
    private(set) var commands: [String] = []
    private(set) var unlocked = false

    private let listener: NWListener
    private let queue = DispatchQueue(label: "mock.epson")
    private var connection: NWConnection?
    private var buffer = Data()

    // Scan state
    private var pendingCommand: String?
    private var pendingBlock: Data?
    private var width = 0
    private var height = 0
    private var gray = false
    private var jpeg = false
    private var imageData = Data()
    private var imageOffset = 0
    private var sentStart = false
    private var busyLeft = 0

    init(behavior: Behavior = Behavior()) throws {
        self.behavior = behavior
        self.busyLeft = behavior.busyReplies
        listener = try NWListener(using: .tcp, on: .any)
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { state in
            if case .ready = state { ready.signal() }
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }
        listener.start(queue: queue)
        _ = ready.wait(timeout: .now() + 5)
        port = Int(listener.port?.rawValue ?? 0)
    }

    func stop() {
        listener.cancel()
        connection?.cancel()
    }

    private func accept(_ newConnection: NWConnection) {
        connection = newConnection
        buffer = Data()
        newConnection.start(queue: queue)
        if behavior.sendWelcome {
            sendPacket(type: 0x80, payload: Data([0x00, 0x00, 0x00, 0x00, 0x00]))
        }
        receive()
    }

    private func receive() {
        connection?.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data { self.buffer.append(data) }
            self.process()
            if error == nil && !isComplete { self.receive() }
        }
    }

    private func process() {
        while buffer.count >= 12 {
            let bytes = [UInt8](buffer.prefix(12))
            let size = (Int(bytes[6]) << 24) | (Int(bytes[7]) << 16) | (Int(bytes[8]) << 8) | Int(bytes[9])
            guard buffer.count >= 12 + size else { return }
            let body = Data(buffer.dropFirst(12).prefix(size))
            buffer = Data(buffer.dropFirst(12 + size))
            handle(type: bytes[2], subtype: bytes[3], body: body)
        }
    }

    private func handle(type: UInt8, subtype: UInt8, body: Data) {
        if type == 0x21 {
            if subtype == 0x00 { sendPacket(type: 0xA1, payload: Data([0x06])) }
            if subtype == 0x01 { unlocked = true }
            return
        }
        guard type == 0x20, body.count >= 8 else { return }
        let head = [UInt8](body.prefix(8))
        let payloadLength = (Int(head[0]) << 24) | (Int(head[1]) << 16) | (Int(head[2]) << 8) | Int(head[3])
        let replyLength = (Int(head[4]) << 24) | (Int(head[5]) << 16) | (Int(head[6]) << 8) | Int(head[7])
        let payload = Data(body.dropFirst(8).prefix(payloadLength))

        if payload == Data([0x1C, 0x58]) {
            sendPacket(type: 0xA0, payload: Data([0x06]))
            return
        }
        if payload.isEmpty {
            // The client asks for the data block that the last header announced.
            let block = pendingBlock ?? Data()
            pendingBlock = nil
            sendPacket(type: 0xA0, payload: Data(block.prefix(replyLength)))
            return
        }
        if let command = pendingCommand {
            pendingCommand = nil
            receivedParameters.append(payload)
            sendPacket(type: 0xA0, payload: run(command: command, parameters: payload))
            return
        }
        guard payload.count == 12, let text = String(data: payload, encoding: .ascii) else { return }
        let name = String(text.prefix(4))
        let length = Int(text.dropFirst(5), radix: 16) ?? 0
        commands.append(name)
        if length > 0 {
            pendingCommand = name
            sendPacket(type: 0xA0, payload: Data())
        } else {
            sendPacket(type: 0xA0, payload: run(command: name, parameters: Data()))
        }
    }

    private func header(_ name: String, tokens: String, block: Data? = nil) -> Data {
        let hex = String(block?.count ?? 0, radix: 16)
        let length = String(repeating: "0", count: 7 - hex.count) + hex
        var data = Data("\(name)x\(length)\(tokens)#---".utf8)
        if data.count < 64 { data.append(Data(repeating: 0, count: 64 - data.count)) }
        pendingBlock = block
        return Data(data.prefix(64))
    }

    private func run(command: String, parameters: Data) -> Data {
        if busyLeft > 0, command != "FIN ", command != "CAN " {
            busyLeft -= 1
            return header(command, tokens: "#nrdBUSY")
        }
        switch command {
        case "INFO":
            let model = behavior.model
            let hex = String(model.count, radix: 16)
            let prd = "#PRDh" + String(repeating: "0", count: 3 - hex.count) + hex + model
            let area = "#FB AREAi\(ESCI2Codec.pad(behavior.maxWidth100, 7))i\(ESCI2Codec.pad(behavior.maxHeight100, 7))"
            let block = Data("\(prd)#VERh0041.00\(area)#FB ALGN\(behavior.alignment)#FB RESOi0001200".utf8)
            return header("INFO", tokens: "", block: block)
        case "CAPA":
            let formats = behavior.supportsJPEG ? "#FMTRAW JPG " : "#FMTRAW "
            let colors = behavior.grayOnly ? "#COLLISTM008" : "#COLLISTC024M008"
            var resolution = "RANGi0000075i0001200"
            if let list = behavior.resolutions {
                resolution = "LIST" + list.map { "i\(ESCI2Codec.pad($0, 7))" }.joined()
            }
            let block = Data("\(formats)\(colors)#RSM\(resolution)#RSS\(resolution)".utf8)
            return header("CAPA", tokens: "", block: block)
        case "PARA":
            let text = String(decoding: parameters, as: UTF8.self)
            if behavior.refuseToneCurve, parameters.range(of: Data("#GMT".utf8)) != nil {
                return header("PARA", tokens: "#parFAIL")
            }
            gray = text.contains("#COLM008")
            jpeg = text.contains("#FMTJPG")
            if let range = text.range(of: "#ACQ") {
                let numbers = ESCI2Codec.decodeNumbers(Array(text[range.upperBound...].utf8.prefix(32))[...])
                if numbers.count == 4 {
                    width = numbers[2]
                    height = numbers[3]
                }
            }
            return header("PARA", tokens: "#parOK  ")
        case "TRDT":
            prepareImage()
            return header("TRDT", tokens: "")
        case "IMG ":
            if let failure = behavior.failWith {
                return header("IMG ", tokens: "#err\(failure)")
            }
            var tokens = ""
            if !sentStart {
                sentStart = true
                tokens += "#pst" + "i\(ESCI2Codec.pad(width, 7))" + "i\(ESCI2Codec.pad(behavior.dummyBytes, 7))" + "i\(ESCI2Codec.pad(height, 7))"
            }
            let chunk = Data(imageData.dropFirst(imageOffset).prefix(60_000))
            imageOffset += chunk.count
            if imageOffset >= imageData.count {
                tokens += "#pen" + "i\(ESCI2Codec.pad(width, 7))" + "i\(ESCI2Codec.pad(height, 7))"
            }
            return header("IMG ", tokens: tokens, block: chunk.isEmpty ? nil : chunk)
        case "FIN ", "CAN ":
            return header(command, tokens: "")
        default:
            return header("UNKN", tokens: "")
        }
    }

    private func prepareImage() {
        imageOffset = 0
        sentStart = false
        let channels = gray ? 1 : 3
        var raw = Data(capacity: (width * channels + behavior.dummyBytes) * height)
        for y in 0..<height {
            for x in 0..<width {
                let value = UInt8((x * 255) / max(1, width - 1))
                if gray {
                    raw.append(value)
                } else {
                    raw.append(value)
                    raw.append(UInt8((y * 255) / max(1, height - 1)))
                    raw.append(128)
                }
            }
            if !jpeg, behavior.dummyBytes > 0 {
                raw.append(Data(repeating: 0xEE, count: behavior.dummyBytes))
            }
        }
        if jpeg {
            imageData = ImageTools.encodeJPEG(raw: raw, width: width, height: height, gray: gray, dpi: 300, quality: 80) ?? Data()
        } else {
            imageData = raw
        }
    }

    private func sendPacket(type: UInt8, payload: Data) {
        var packet = Data(count: 12)
        packet[0] = 0x49
        packet[1] = 0x53
        packet[2] = type
        packet[5] = 0x0C
        ESCI2Scanner.putBE32(&packet, at: 6, UInt32(payload.count))
        packet.append(payload)
        connection?.send(content: packet, completion: .contentProcessed { _ in })
    }
}

/// A pretend AirScan (eSCL) scanner: a very small HTTP server.
final class MockAirScanner {
    private(set) var port: Int = 0
    private(set) var requests: [String] = []
    private(set) var lastSettings = ""
    var busyPolls = 1

    private let listener: NWListener
    private let queue = DispatchQueue(label: "mock.airscan")
    private var pollsLeft = 0

    init() throws {
        listener = try NWListener(using: .tcp, on: .any)
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { state in
            if case .ready = state { ready.signal() }
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.serve(connection, buffer: Data())
        }
        listener.start(queue: queue)
        _ = ready.wait(timeout: .now() + 5)
        port = Int(listener.port?.rawValue ?? 0)
    }

    func stop() { listener.cancel() }

    private func serve(_ connection: NWConnection, buffer: Data) {
        if connection.state == .setup { connection.start(queue: queue) }
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            var all = buffer
            if let data { all.append(data) }
            if let request = self.completeRequest(in: all) {
                let response = self.respond(to: request.head, body: request.body)
                connection.send(content: response, completion: .contentProcessed { _ in
                    connection.cancel()
                })
            } else if error == nil && !isComplete {
                self.serve(connection, buffer: all)
            } else {
                connection.cancel()
            }
        }
    }

    private func completeRequest(in data: Data) -> (head: String, body: Data)? {
        guard let separator = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let head = String(decoding: data[..<separator.lowerBound], as: UTF8.self)
        var length = 0
        for line in head.split(separator: "\r\n") where line.lowercased().hasPrefix("content-length:") {
            length = Int(line.split(separator: ":")[1].trimmingCharacters(in: .whitespaces)) ?? 0
        }
        let body = data[separator.upperBound...]
        guard body.count >= length else { return nil }
        return (head, Data(body.prefix(length)))
    }

    private func respond(to head: String, body: Data) -> Data {
        let first = head.split(separator: "\r\n").first.map(String.init) ?? ""
        requests.append(first)
        let parts = first.split(separator: " ").map(String.init)
        let method = parts.first ?? ""
        let path = parts.count > 1 ? parts[1] : ""

        func reply(_ status: String, headers: [String] = [], body: Data = Data()) -> Data {
            var text = "HTTP/1.1 \(status)\r\nConnection: close\r\nContent-Length: \(body.count)\r\n"
            for header in headers { text += header + "\r\n" }
            text += "\r\n"
            var data = Data(text.utf8)
            data.append(body)
            return data
        }

        if method == "GET", path == "/eSCL/ScannerCapabilities" {
            return reply("200 OK", headers: ["Content-Type: text/xml"], body: Data(MockAirScanner.capabilities.utf8))
        }
        if method == "POST", path == "/eSCL/ScanJobs" {
            lastSettings = String(decoding: body, as: UTF8.self)
            pollsLeft = busyPolls
            return reply("201 Created", headers: ["Location: http://printer.local/eSCL/ScanJobs/7"])
        }
        if method == "GET", path == "/eSCL/ScanJobs/7/NextDocument" {
            if pollsLeft > 0 {
                pollsLeft -= 1
                return reply("503 Service Unavailable")
            }
            let gray = lastSettings.contains("Grayscale8")
            let width = 320
            let height = 200
            var raw = Data()
            for _ in 0..<height {
                for x in 0..<width {
                    let value = UInt8(x * 255 / (width - 1))
                    if gray { raw.append(value) } else { raw.append(contentsOf: [value, 90, 200]) }
                }
            }
            let jpeg = ImageTools.encodeJPEG(raw: raw, width: width, height: height, gray: gray, dpi: 300, quality: 80) ?? Data()
            return reply("200 OK", headers: ["Content-Type: image/jpeg"], body: jpeg)
        }
        if method == "DELETE" {
            return reply("200 OK")
        }
        return reply("404 Not Found")
    }

    static let capabilities = """
    <?xml version="1.0" encoding="UTF-8"?>
    <scan:ScannerCapabilities xmlns:scan="http://schemas.hp.com/imaging/escl/2011/05/03" xmlns:pwg="http://www.pwg.org/schemas/2010/12/sm">
      <pwg:Version>2.63</pwg:Version>
      <pwg:MakeAndModel>Test Printer 9000</pwg:MakeAndModel>
      <scan:Platen>
        <scan:PlatenInputCaps>
          <scan:MinWidth>16</scan:MinWidth>
          <scan:MaxWidth>2550</scan:MaxWidth>
          <scan:MinHeight>16</scan:MinHeight>
          <scan:MaxHeight>3508</scan:MaxHeight>
          <scan:SettingProfiles>
            <scan:SettingProfile>
              <scan:ColorModes>
                <scan:ColorMode>Grayscale8</scan:ColorMode>
                <scan:ColorMode>RGB24</scan:ColorMode>
              </scan:ColorModes>
              <scan:DocumentFormats>
                <pwg:DocumentFormat>image/jpeg</pwg:DocumentFormat>
                <pwg:DocumentFormat>application/pdf</pwg:DocumentFormat>
              </scan:DocumentFormats>
              <scan:SupportedResolutions>
                <scan:DiscreteResolutions>
                  <scan:DiscreteResolution><scan:XResolution>100</scan:XResolution><scan:YResolution>100</scan:YResolution></scan:DiscreteResolution>
                  <scan:DiscreteResolution><scan:XResolution>300</scan:XResolution><scan:YResolution>300</scan:YResolution></scan:DiscreteResolution>
                  <scan:DiscreteResolution><scan:XResolution>600</scan:XResolution><scan:YResolution>600</scan:YResolution></scan:DiscreteResolution>
                </scan:DiscreteResolutions>
              </scan:SupportedResolutions>
            </scan:SettingProfile>
          </scan:SettingProfiles>
        </scan:PlatenInputCaps>
      </scan:Platen>
      <scan:Adf>
        <scan:AdfSimplexInputCaps>
          <scan:MaxWidth>1000</scan:MaxWidth>
          <scan:MaxHeight>1000</scan:MaxHeight>
        </scan:AdfSimplexInputCaps>
      </scan:Adf>
    </scan:ScannerCapabilities>
    """
}
