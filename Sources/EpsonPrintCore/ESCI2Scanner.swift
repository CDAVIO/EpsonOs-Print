// EpsonOs Print - Copyright (c) 2026 CDAV.IO - https://github.com/CDAVIO/EpsonOs-Print
// Free. Not for sale and not for commercial use. License: PolyForm Noncommercial 1.0.0 (see LICENSE).

import Foundation
import Network

/// One "#XXXvalue" item in an answer from the scanner.
struct ESCI2Token: Equatable {
    let name: String
    let value: [UInt8]

    var text: String { String(bytes: value, encoding: .ascii) ?? "" }
}

enum ESCI2Codec {
    /// Splits an answer block into tokens. A block ends at "#---" or at the first zero byte run.
    static func parseTokens(_ data: Data) -> [ESCI2Token] {
        let bytes = [UInt8](data)
        var tokens: [ESCI2Token] = []
        var i = 0
        while i < bytes.count {
            guard bytes[i] == 0x23 else { i += 1; continue } // '#'
            guard i + 3 < bytes.count else { break }
            let name = String(bytes: bytes[(i + 1)...(i + 3)], encoding: .ascii) ?? "???"
            if name == "---" { break }
            var j = i + 4

            // Some tokens carry raw bytes ("h" + 3 hex digits = length). Raw bytes may contain '#',
            // so they must be skipped by length, not searched.
            if name == "GMT" || name == "CMX" {
                if j + 8 <= bytes.count, bytes[j + 4] == 0x68, let n = hexValue(bytes[(j + 5)..<(j + 8)]) {
                    j = min(bytes.count, j + 8 + n)
                }
            } else if name == "PRD" || name == "VER" || name == "S/N" {
                if j + 4 <= bytes.count, bytes[j] == 0x68, let n = hexValue(bytes[(j + 1)..<(j + 4)]) {
                    j = min(bytes.count, j + 4 + n)
                }
            }
            while j < bytes.count, bytes[j] != 0x23, bytes[j] != 0x00 { j += 1 }
            tokens.append(ESCI2Token(name: name, value: Array(bytes[(i + 4)..<j])))
            i = j
        }
        return tokens
    }

    static func hexValue(_ slice: ArraySlice<UInt8>) -> Int? {
        guard let text = String(bytes: slice, encoding: .ascii) else { return nil }
        return Int(text, radix: 16)
    }

    /// Reads typed numbers one after another: d123, i1234567, x00000FF, h0FF.
    static func decodeNumbers(_ bytes: ArraySlice<UInt8>) -> [Int] {
        var numbers: [Int] = []
        var i = bytes.startIndex
        while i < bytes.endIndex {
            let kind = bytes[i]
            let digits: Int
            let radix: Int
            switch kind {
            case 0x64: digits = 3; radix = 10 // d
            case 0x69: digits = 7; radix = 10 // i
            case 0x78: digits = 7; radix = 16 // x
            case 0x68: digits = 3; radix = 16 // h
            default: return numbers
            }
            guard i + 1 + digits <= bytes.endIndex,
                  let text = String(bytes: bytes[(i + 1)..<(i + 1 + digits)], encoding: .ascii),
                  let number = Int(text.trimmingCharacters(in: .whitespaces), radix: radix)
            else { return numbers }
            numbers.append(number)
            i += 1 + digits
        }
        return numbers
    }

    /// Text stored as "h" + 3 hex digits (length) + characters.
    static func decodeString(_ bytes: [UInt8]) -> String {
        guard bytes.count >= 4, bytes[0] == 0x68, let n = hexValue(bytes[1..<4]) else { return "" }
        let end = min(bytes.count, 4 + n)
        let text = String(bytes: bytes[4..<end], encoding: .ascii) ?? ""
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func requestHeader(_ command: String, payloadLength: Int) -> Data {
        let name = command.padding(toLength: 4, withPad: " ", startingAt: 0)
        let hex = String(payloadLength, radix: 16)
        let padded = String(repeating: "0", count: max(0, 7 - hex.count)) + hex
        return Data("\(name)x\(padded)".utf8)
    }

    static func pad(_ value: Int, _ width: Int) -> String {
        let text = String(max(0, value))
        return String(repeating: "0", count: max(0, width - text.count)) + text
    }

    /// Tone curve: paper white becomes clean white and black ink becomes real black.
    static func toneCurve(blackPoint: Int = 40, whitePoint: Int = 225) -> [UInt8] {
        (0..<256).map { x in
            let t = Double(x - blackPoint) / Double(whitePoint - blackPoint)
            return UInt8(max(0, min(255, (t * 255).rounded())))
        }
    }

    static func parameterBlock(
        gray: Bool, jpeg: Bool, jpegQuality: Int, dpi: Int,
        left: Int, top: Int, width: Int, height: Int, withCurve: Bool
    ) -> Data {
        var text = "#FB "
        text += gray ? "#COLM008" : "#COLC024"
        text += jpeg ? "#FMTJPG #JPGd\(pad(min(100, max(1, jpegQuality)), 3))" : "#FMTRAW "
        text += "#GMMUG18"
        if dpi > 999 {
            text += "#RSMi\(pad(dpi, 7))#RSSi\(pad(dpi, 7))"
        } else {
            text += "#RSMd\(pad(dpi, 3))#RSSd\(pad(dpi, 3))"
        }
        text += "#BSZi1048576"
        text += "#ACQi\(pad(left, 7))i\(pad(top, 7))i\(pad(width, 7))i\(pad(height, 7))"
        var block = Data(text.utf8)
        if withCurve {
            let curve = Data(toneCurve())
            let names = gray ? ["MONO"] : ["RED ", "GRN ", "BLU "]
            for name in names {
                block.append(Data("#GMT\(name)h100".utf8))
                block.append(curve)
            }
        }
        return block
    }
}

/// Epson network scan protocol (ESC/I-2 over TCP port 1865).
/// This is the protocol used by EcoTank L-series and many other Epson models
/// that do not offer AirScan.
public final class ESCI2Scanner: ScanBackend {
    public let backendName = "Epson network scan"

    private let endpoint: NWEndpoint
    private var channel: TCPChannel?
    private var sessionOpen = false
    private var cachedCaps: ScannerCaps?

    public init(endpoint: NWEndpoint) {
        self.endpoint = endpoint
    }

    public convenience init(host: String, port: Int = 1865) {
        let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)) ?? 1865
        self.init(endpoint: .hostPort(host: NWEndpoint.Host(host), port: nwPort))
    }

    // MARK: Public

    public func capabilities() throws -> ScannerCaps {
        if let cachedCaps { return cachedCaps }
        try openSession()
        defer { closeSession() }
        return try readCapabilities()
    }

    public func scan(
        settings: ScanSettings,
        progress: @escaping (ScanProgress) -> Void,
        isCancelled: @escaping () -> Bool
    ) throws -> ScannedPage {
        try openSession()
        defer { closeSession() }

        let caps = try readCapabilities()
        if isCancelled() { throw ScanError.cancelled }

        let dpi = caps.bestDPI(for: settings.dpi)
        let maxWidth = max(8, caps.maxWidth100 * dpi / 100)
        let maxHeight = max(8, caps.maxHeight100 * dpi / 100)
        var width = min(Int((settings.area.widthMM / 25.4 * Double(dpi)).rounded()), maxWidth)
        width &= ~7 // the scanner wants a width that is a multiple of 8
        let height = min(Int((settings.area.heightMM / 25.4 * Double(dpi)).rounded()), maxHeight)
        guard width >= 8, height >= 8 else { throw ScanError.rejected("area too small") }

        var left = 0
        if caps.alignment == 1 { left = max(0, (maxWidth - width) / 2) }
        if caps.alignment == 2 { left = max(0, maxWidth - width) }

        let gray = settings.color == .gray || !caps.supportsColor
        let useJPEG = caps.supportsJPEG

        // Send the scan settings. If the scanner refuses the tone curve, send again without it.
        var accepted = false
        for withCurve in [true, false] {
            let block = ESCI2Codec.parameterBlock(
                gray: gray, jpeg: useJPEG, jpegQuality: settings.jpegQuality, dpi: dpi,
                left: left, top: 0, width: width, height: height, withCurve: withCurve
            )
            let reply = try retryWhileBusy { try self.command("PARA", payload: block) }
            let par = reply.tokens.first(where: { $0.name == "par" })?.text ?? "OK"
            if par.hasPrefix("OK") { accepted = true; break }
        }
        guard accepted else { throw ScanError.rejected("settings") }

        let start = try retryWhileBusy { try self.command("TRDT") }
        try throwIfError(start.tokens)

        var image = Data()
        var lineWidth = width
        var dummy = 0
        var finalHeight = 0
        var finished = false
        var emptyReplies = 0
        let channels = gray ? 1 : 3
        let expectedBytes = useJPEG ? 0 : (width * channels) * height
        let deadline = Date().addingTimeInterval(15 * 60)

        while !finished {
            if isCancelled() {
                _ = try? command("CAN ", timeout: 10)
                throw ScanError.cancelled
            }
            if Date() > deadline { throw ScanError.timeout }

            let reply = try command("IMG ", timeout: 120)
            for token in reply.tokens {
                switch token.name {
                case "pst":
                    let n = ESCI2Codec.decodeNumbers(token.value[...])
                    if n.count >= 3 {
                        if n[0] > 0 { lineWidth = n[0] }
                        dummy = n[1]
                    }
                case "pen":
                    let n = ESCI2Codec.decodeNumbers(token.value[...])
                    if n.count >= 2 { finalHeight = n[1] }
                    finished = true
                case "err":
                    throw ESCI2Scanner.mapDeviceError(token.text)
                case "atn":
                    if token.text.hasPrefix("CAN") { throw ScanError.cancelled }
                default:
                    break
                }
            }
            if reply.block.isEmpty {
                emptyReplies += 1
                if emptyReplies > 6000 { throw ScanError.protocolError("no image data") }
                if !finished { Thread.sleep(forTimeInterval: 0.05) }
            } else {
                emptyReplies = 0
                image.append(reply.block)
                let fraction: Double? = expectedBytes > 0
                    ? min(1.0, Double(image.count) / Double(expectedBytes + dummy * height))
                    : nil
                progress(ScanProgress(fraction: fraction, bytes: image.count))
            }
        }

        if useJPEG {
            guard let info = JPEGInfo(data: image) else { throw ScanError.badImage }
            return ScannedPage(
                jpeg: image, pixelWidth: info.width, pixelHeight: info.height,
                dpi: dpi, isGray: info.components == 1
            )
        }

        let lineBytes = lineWidth * channels
        let hardwareLine = lineBytes + dummy
        guard hardwareLine > 0 else { throw ScanError.badImage }
        var rows = image.count / hardwareLine
        if finalHeight > 0 { rows = min(rows, finalHeight) }
        guard rows > 0 else { throw ScanError.badImage }

        var packed = Data(capacity: lineBytes * rows)
        if dummy == 0 {
            packed = image.prefix(lineBytes * rows)
        } else {
            image.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
                for row in 0..<rows {
                    let begin = row * hardwareLine
                    packed.append(contentsOf: raw[begin..<(begin + lineBytes)])
                }
            }
        }
        guard let jpeg = ImageTools.encodeJPEG(
            raw: packed, width: lineWidth, height: rows, gray: gray,
            dpi: dpi, quality: settings.jpegQuality
        ) else { throw ScanError.badImage }
        return ScannedPage(jpeg: jpeg, pixelWidth: lineWidth, pixelHeight: rows, dpi: dpi, isGray: gray)
    }

    // MARK: Session

    private func openSession() throws {
        if sessionOpen { return }
        var lastError: ScanError = .timeout

        for useTLS in [false, true] {
            let candidate = TCPChannel(endpoint: endpoint, tls: useTLS)
            do {
                try candidate.open(timeout: 12)
            } catch let error as ScanError {
                candidate.close()
                // A scanner that is off or blocked will not answer on TLS either.
                if !useTLS { throw error }
                throw lastError
            }
            channel = candidate
            do {
                // The scanner greets first. Newer models greet only after TLS is set up.
                _ = try readPacket(timeout: 6)
            } catch let error as ScanError {
                candidate.close()
                channel = nil
                lastError = error
                if useTLS { throw error }
                continue
            }

            do {
                // Reserve the scanner for this Mac (0x012c = 300 seconds).
                try writePacket(type: 0x2100, payload: Data([0x01, 0xa0, 0x04, 0x00, 0x00, 0x01, 0x2c]), replyLength: 0)
                let lockReply = try readPacket(timeout: 10)
                if lockReply.first == 0x15 { throw ScanError.busy }

                // Switch the scanner to the ESC/I-2 command set.
                let answer = try exchange(Data([0x1C, 0x58]), replyLength: 1, timeout: 10)
                guard let code = answer.first else { throw ScanError.protocolError("no answer") }
                if code == 0x15 { throw ScanError.busy }
                guard code == 0x06 else { throw ScanError.protocolError("mode switch \(code)") }
                sessionOpen = true
                return
            } catch {
                try? writePacket(type: 0x2101, payload: Data(), replyLength: 0)
                candidate.close()
                channel = nil
                throw error
            }
        }
        throw lastError
    }

    private func closeSession() {
        guard let channel else { return }
        if sessionOpen {
            _ = try? command("FIN ", timeout: 8)
        }
        try? writePacket(type: 0x2101, payload: Data(), replyLength: 0)
        // Give the scanner a moment to take the unlock before the socket closes.
        Thread.sleep(forTimeInterval: 0.15)
        channel.close()
        self.channel = nil
        sessionOpen = false
    }

    private func readCapabilities() throws -> ScannerCaps {
        if let cachedCaps { return cachedCaps }
        var caps = ScannerCaps()
        caps.supportsRAW = false

        let info = try retryWhileBusy { try self.command("INFO") }
        for token in info.tokens + ESCI2Codec.parseTokens(info.block) {
            switch token.name {
            case "PRD":
                caps.model = ESCI2Codec.decodeString(token.value)
            case "FB ":
                let text = token.text
                if text.hasPrefix("AREA") {
                    let n = ESCI2Codec.decodeNumbers(token.value.dropFirst(4))
                    if n.count >= 2, n[0] > 0, n[1] > 0 {
                        caps.maxWidth100 = n[0]
                        caps.maxHeight100 = n[1]
                    }
                } else if text.hasPrefix("ALGNCNTR") {
                    caps.alignment = 1
                } else if text.hasPrefix("ALGNRIGT") {
                    caps.alignment = 2
                }
            default:
                break
            }
        }

        let capa = try retryWhileBusy { try self.command("CAPA") }
        var sawColorList = false
        for token in capa.tokens + ESCI2Codec.parseTokens(capa.block) {
            switch token.name {
            case "FMT":
                let text = token.text
                if text.contains("RAW") { caps.supportsRAW = true }
                if text.contains("JPG") { caps.supportsJPEG = true }
            case "COL":
                let text = token.text
                if text.hasPrefix("LIST") {
                    sawColorList = true
                    caps.supportsColor = text.contains("C024")
                    caps.supportsGray = text.contains("M008")
                }
            case "RSM":
                let text = token.text
                let numbers = ESCI2Codec.decodeNumbers(token.value.dropFirst(4))
                if text.hasPrefix("RANG"), numbers.count >= 2 {
                    caps.minDPI = numbers[0]
                    caps.maxDPI = numbers[1]
                } else if text.hasPrefix("LIST"), !numbers.isEmpty {
                    caps.dpiList = numbers.sorted()
                    caps.minDPI = caps.dpiList.first ?? caps.minDPI
                    caps.maxDPI = caps.dpiList.last ?? caps.maxDPI
                }
            default:
                break
            }
        }
        if !sawColorList {
            caps.supportsColor = true
            caps.supportsGray = true
        }
        if !caps.supportsRAW && !caps.supportsJPEG { caps.supportsRAW = true }
        cachedCaps = caps
        return caps
    }

    // MARK: Commands

    private struct Reply {
        var tokens: [ESCI2Token]
        var block: Data
    }

    private func command(_ name: String, payload: Data = Data(), timeout: TimeInterval = 30) throws -> Reply {
        let padded = name.padding(toLength: 4, withPad: " ", startingAt: 0)
        let request = ESCI2Codec.requestHeader(padded, payloadLength: payload.count)

        let header: Data
        if payload.isEmpty {
            header = try exchange(request, replyLength: 64, timeout: timeout)
        } else {
            _ = try exchange(request, replyLength: 0, timeout: timeout)
            header = try exchange(payload, replyLength: 64, timeout: timeout)
        }

        let bytes = [UInt8](header)
        guard bytes.count >= 12 else { throw ScanError.protocolError("short answer to \(padded)") }
        let echoed = String(bytes: bytes[0..<4], encoding: .ascii) ?? ""
        guard echoed == padded else {
            throw ScanError.protocolError("answer \(echoed) to \(padded)")
        }
        guard bytes[4] == 0x78, let more = ESCI2Codec.hexValue(bytes[5..<12]) else {
            throw ScanError.protocolError("bad length in \(padded)")
        }
        let tokens = ESCI2Codec.parseTokens(Data(bytes[12...]))

        var block = Data()
        if more > 0 {
            guard more <= 64 * 1024 * 1024 else { throw ScanError.protocolError("block too large") }
            block = try exchange(Data(), replyLength: more, timeout: timeout)
            guard block.count >= more else { throw ScanError.protocolError("short data block") }
            if block.count > more { block = block.prefix(more) }
        }

        for token in tokens where token.name == "nrd" {
            let state = token.text.trimmingCharacters(in: .whitespaces)
            if !state.isEmpty && state != "NONE" { throw ScanError.busy }
        }
        return Reply(tokens: tokens, block: block)
    }

    private func throwIfError(_ tokens: [ESCI2Token]) throws {
        if let error = tokens.first(where: { $0.name == "err" }) {
            throw ESCI2Scanner.mapDeviceError(error.text)
        }
    }

    static func mapDeviceError(_ text: String) -> ScanError {
        // Format: 4 characters for the part (ADF, FB, TPU) and then the cause.
        let cause = text.count > 4 ? String(text.dropFirst(4)).trimmingCharacters(in: .whitespaces) : text
        if cause.hasPrefix("PJ") { return .paperJam }
        if cause.hasPrefix("PE") { return .noDocument }
        if cause.hasPrefix("OPN") { return .coverOpen }
        return .protocolError("scanner error \(text.trimmingCharacters(in: .whitespaces))")
    }

    /// A scanner that is warming up answers "busy". Wait and ask again for up to 30 seconds.
    private func retryWhileBusy<T>(_ work: () throws -> T) throws -> T {
        var attempt = 0
        while true {
            do {
                return try work()
            } catch ScanError.busy {
                attempt += 1
                if attempt >= 20 { throw ScanError.busy }
                Thread.sleep(forTimeInterval: 1.5)
            }
        }
    }

    // MARK: Network packets

    /// Sends one packet to the scanner and reads the one packet it sends back.
    private func exchange(_ payload: Data, replyLength: Int, timeout: TimeInterval) throws -> Data {
        try writePacket(type: 0x2000, payload: payload, replyLength: replyLength)
        return try readPacket(timeout: timeout)
    }

    private func writePacket(type: UInt16, payload: Data, replyLength: Int) throws {
        guard let channel else { throw ScanError.connectionLost }
        var packet = Data(count: 12)
        packet[0] = 0x49 // I
        packet[1] = 0x53 // S
        packet[2] = UInt8(type >> 8)
        packet[3] = UInt8(type & 0xff)
        packet[4] = 0x00
        packet[5] = 0x0C

        let passthrough = (type >> 8) == 0x20
        let size = passthrough ? payload.count + 8 : payload.count
        ESCI2Scanner.putBE32(&packet, at: 6, UInt32(size))

        if passthrough {
            var second = Data(count: 8)
            ESCI2Scanner.putBE32(&second, at: 0, UInt32(payload.count))
            ESCI2Scanner.putBE32(&second, at: 4, UInt32(replyLength))
            packet.append(second)
        }
        packet.append(payload)
        try channel.send(packet)
    }

    private func readPacket(timeout: TimeInterval) throws -> Data {
        guard let channel else { throw ScanError.connectionLost }
        let header = [UInt8](try channel.receive(12, timeout: timeout))
        guard header.count == 12, header[0] == 0x49, header[1] == 0x53 else {
            throw ScanError.protocolError("not an Epson scan answer")
        }
        let size = (Int(header[6]) << 24) | (Int(header[7]) << 16) | (Int(header[8]) << 8) | Int(header[9])
        guard size <= 64 * 1024 * 1024 else { throw ScanError.protocolError("answer too large") }
        return try channel.receive(size, timeout: timeout)
    }

    static func putBE32(_ data: inout Data, at offset: Int, _ value: UInt32) {
        data[data.startIndex + offset] = UInt8((value >> 24) & 0xff)
        data[data.startIndex + offset + 1] = UInt8((value >> 16) & 0xff)
        data[data.startIndex + offset + 2] = UInt8((value >> 8) & 0xff)
        data[data.startIndex + offset + 3] = UInt8(value & 0xff)
    }
}
