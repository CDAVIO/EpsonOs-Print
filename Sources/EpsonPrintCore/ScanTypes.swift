// EpsonOs Print - Copyright (c) 2026 CDAV.IO - https://github.com/CDAVIO/EpsonOs-Print
// Free. Not for sale and not for commercial use. License: PolyForm Noncommercial 1.0.0 (see LICENSE).

import Foundation

/// Everything that can go wrong while talking to a scanner or printer.
/// The app turns each case into a short, clear message for the user.
public enum ScanError: Error, Equatable {
    case scannerNotFound
    case localNetworkDenied
    case cannotConnect(String)
    case timeout
    case busy
    case coverOpen
    case paperJam
    case noDocument
    case rejected(String)
    case protocolError(String)
    case cancelled
    case connectionLost
    case badImage
    case saveFailed(String)
    case printFailed(String)
}

public enum ColorMode: String, CaseIterable, Codable, Sendable {
    case color
    case gray
}

/// Area on the scanner glass, measured from the start corner, in millimetres.
public struct ScanArea: Equatable, Codable, Sendable {
    public var widthMM: Double
    public var heightMM: Double

    public init(widthMM: Double, heightMM: Double) {
        self.widthMM = widthMM
        self.heightMM = heightMM
    }

    public static let a4 = ScanArea(widthMM: 210, heightMM: 297)
    public static let a5 = ScanArea(widthMM: 148, heightMM: 210)
    public static let letter = ScanArea(widthMM: 215.9, heightMM: 279.4)
    public static let photo10x15 = ScanArea(widthMM: 102, heightMM: 152)
    /// An ID card is 85.6 x 54 mm. A small margin is added so the edges are not cut.
    public static let idCard = ScanArea(widthMM: 95, heightMM: 64)
}

public struct ScanSettings: Equatable, Sendable {
    public var color: ColorMode
    public var dpi: Int
    public var area: ScanArea
    public var jpegQuality: Int

    public init(color: ColorMode = .color, dpi: Int = 300, area: ScanArea = .a4, jpegQuality: Int = 90) {
        self.color = color
        self.dpi = dpi
        self.area = area
        self.jpegQuality = jpegQuality
    }
}

/// What the scanner can do. Filled from the scanner's own answer.
public struct ScannerCaps: Equatable, Sendable {
    public var model: String = ""
    /// Size of the glass in hundredths of an inch.
    public var maxWidth100: Int = 850
    public var maxHeight100: Int = 1170
    public var minDPI: Int = 75
    public var maxDPI: Int = 600
    public var dpiList: [Int] = []
    public var supportsJPEG: Bool = false
    public var supportsRAW: Bool = true
    public var supportsColor: Bool = true
    public var supportsGray: Bool = true
    /// 0 = left, 1 = centre, 2 = right (where the paper sits on the glass).
    public var alignment: Int = 0

    public init() {}

    /// The closest resolution the scanner accepts.
    public func bestDPI(for wanted: Int) -> Int {
        if !dpiList.isEmpty {
            return dpiList.min(by: { abs($0 - wanted) < abs($1 - wanted) }) ?? wanted
        }
        return max(minDPI, min(maxDPI, wanted))
    }
}

/// One scanned page, always stored as JPEG data.
public struct ScannedPage: Equatable, Sendable {
    public let jpeg: Data
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let dpi: Int
    public let isGray: Bool

    public init(jpeg: Data, pixelWidth: Int, pixelHeight: Int, dpi: Int, isGray: Bool) {
        self.jpeg = jpeg
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.dpi = dpi
        self.isGray = isGray
    }

    public var widthPoints: Double { Double(pixelWidth) / Double(max(dpi, 1)) * 72.0 }
    public var heightPoints: Double { Double(pixelHeight) / Double(max(dpi, 1)) * 72.0 }
}

/// Progress of a running scan. `fraction` is nil when the total size is not known.
public struct ScanProgress: Sendable {
    public var fraction: Double?
    public var bytes: Int
    public init(fraction: Double?, bytes: Int) {
        self.fraction = fraction
        self.bytes = bytes
    }
}

/// A scanner connection that can read its abilities and scan one page.
public protocol ScanBackend: AnyObject {
    var backendName: String { get }
    func capabilities() throws -> ScannerCaps
    func scan(
        settings: ScanSettings,
        progress: @escaping (ScanProgress) -> Void,
        isCancelled: @escaping () -> Bool
    ) throws -> ScannedPage
}

/// Thread-safe one-time result holder used to wait for callbacks.
final class ResultBox<T> {
    private let lock = NSLock()
    private var value: Result<T, ScanError>?

    @discardableResult
    func set(_ result: Result<T, ScanError>) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if value != nil { return false }
        value = result
        return true
    }

    func get() throws -> T {
        lock.lock()
        let current = value
        lock.unlock()
        switch current {
        case .success(let v): return v
        case .failure(let e): throw e
        case .none: throw ScanError.timeout
        }
    }
}

/// A simple thread-safe flag, used for Cancel.
public final class CancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false
    public init() {}
    public func cancel() {
        lock.lock(); flag = true; lock.unlock()
    }
    public var isCancelled: Bool {
        lock.lock(); defer { lock.unlock() }
        return flag
    }
}
