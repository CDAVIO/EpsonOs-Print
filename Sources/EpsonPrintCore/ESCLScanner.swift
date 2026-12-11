// EpsonOs Print - Copyright (c) 2026 CDAV.IO - https://github.com/CDAVIO/EpsonOs-Print
// Free. Not for sale and not for commercial use. License: PolyForm Noncommercial 1.0.0 (see LICENSE).

import Foundation

/// AirScan (eSCL) scanner over HTTP. Most network printers with a scanner use this.
public final class ESCLScanner: NSObject, ScanBackend, URLSessionDelegate {
    public let backendName = "AirScan"

    private let baseURL: URL
    private var cachedCaps: ScannerCaps?
    private var version = "2.0"
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 15 * 60
        config.waitsForConnectivity = false
        config.httpMaximumConnectionsPerHost = 1
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()

    /// - Parameter baseURL: for example `http://192.168.1.20:80/eSCL`
    public init(baseURL: URL) {
        self.baseURL = baseURL
    }

    public convenience init?(host: String, port: Int, secure: Bool, resourcePath: String = "eSCL") {
        var components = URLComponents()
        components.scheme = secure ? "https" : "http"
        components.host = host
        components.port = port
        let path = resourcePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        components.path = "/" + (path.isEmpty ? "eSCL" : path)
        guard let url = components.url else { return nil }
        self.init(baseURL: url)
    }

    // The scanner is on the home network and signs its own certificate. Accept it.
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

    // MARK: Public

    public func capabilities() throws -> ScannerCaps {
        if let cachedCaps { return cachedCaps }
        var request = URLRequest(url: baseURL.appendingPathComponent("ScannerCapabilities"))
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        let (data, response) = try perform(request)
        guard response.statusCode == 200 else {
            throw ScanError.protocolError("capabilities HTTP \(response.statusCode)")
        }
        let parser = ESCLCapabilitiesParser()
        guard let parsed = parser.parse(data) else {
            throw ScanError.protocolError("capabilities not readable")
        }
        version = parser.version ?? "2.0"
        cachedCaps = parsed
        return parsed
    }

    public func scan(
        settings: ScanSettings,
        progress: @escaping (ScanProgress) -> Void,
        isCancelled: @escaping () -> Bool
    ) throws -> ScannedPage {
        let caps = try capabilities()
        if isCancelled() { throw ScanError.cancelled }

        let dpi = caps.bestDPI(for: settings.dpi)
        // eSCL measures in 1/300 inch.
        let maxWidth = caps.maxWidth100 * 3
        let maxHeight = caps.maxHeight100 * 3
        let width = min(Int((settings.area.widthMM / 25.4 * 300).rounded()), maxWidth)
        let height = min(Int((settings.area.heightMM / 25.4 * 300).rounded()), maxHeight)
        let gray = settings.color == .gray && caps.supportsGray || !caps.supportsColor

        let body = ESCLScanner.settingsXML(
            version: version, width: width, height: height,
            colorMode: gray ? "Grayscale8" : "RGB24", dpi: dpi
        )

        var create = URLRequest(url: baseURL.appendingPathComponent("ScanJobs"))
        create.httpMethod = "POST"
        create.setValue("text/xml", forHTTPHeaderField: "Content-Type")
        create.httpBody = Data(body.utf8)
        create.timeoutInterval = 30

        var jobURL: URL?
        var attempt = 0
        while jobURL == nil {
            let (_, response) = try perform(create)
            switch response.statusCode {
            case 201:
                guard let location = response.value(forHTTPHeaderField: "Location"),
                      let url = URL(string: location, relativeTo: baseURL)?.absoluteURL
                else { throw ScanError.protocolError("no job address") }
                jobURL = rewriteHost(url)
            case 503, 409:
                attempt += 1
                if attempt >= 15 { throw ScanError.busy }
                Thread.sleep(forTimeInterval: 2)
            case 400...499:
                throw ScanError.rejected("HTTP \(response.statusCode)")
            default:
                throw ScanError.protocolError("scan HTTP \(response.statusCode)")
            }
            if isCancelled() { throw ScanError.cancelled }
        }
        guard let jobURL else { throw ScanError.protocolError("no job") }
        defer { deleteJob(jobURL) }

        var next = URLRequest(url: jobURL.appendingPathComponent("NextDocument"))
        next.httpMethod = "GET"
        next.timeoutInterval = 300

        var tries = 0
        while true {
            if isCancelled() { throw ScanError.cancelled }
            let (data, response) = try perform(next)
            switch response.statusCode {
            case 200:
                guard let info = JPEGInfo(data: data) else { throw ScanError.badImage }
                progress(ScanProgress(fraction: 1, bytes: data.count))
                return ScannedPage(
                    jpeg: data, pixelWidth: info.width, pixelHeight: info.height,
                    dpi: dpi, isGray: info.components == 1
                )
            case 503:
                tries += 1
                if tries >= 60 { throw ScanError.timeout }
                Thread.sleep(forTimeInterval: 1)
            case 404, 410:
                throw ScanError.protocolError("scan ended without a page")
            case 409:
                throw ScanError.busy
            default:
                throw ScanError.protocolError("page HTTP \(response.statusCode)")
            }
        }
    }

    // MARK: Helpers

    /// Some printers answer with their own host name in the job address. Keep the address that works.
    private func rewriteHost(_ url: URL) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let base = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)
        else { return url }
        components.scheme = base.scheme
        components.host = base.host
        components.port = base.port
        return components.url ?? url
    }

    private func deleteJob(_ url: URL) {
        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        request.timeoutInterval = 8
        _ = try? perform(request)
    }

    private func perform(_ request: URLRequest) throws -> (Data, HTTPURLResponse) {
        let semaphore = DispatchSemaphore(value: 0)
        let box = ResultBox<(Data, HTTPURLResponse)>()
        let task = session.dataTask(with: request) { data, response, error in
            if let http = response as? HTTPURLResponse {
                box.set(.success((data ?? Data(), http)))
            } else if let error = error as? URLError {
                box.set(.failure(ESCLScanner.map(error)))
            } else {
                box.set(.failure(.cannotConnect("no answer")))
            }
            semaphore.signal()
        }
        task.resume()
        let limit = request.timeoutInterval + 30
        if semaphore.wait(timeout: .now() + limit) == .timedOut {
            task.cancel()
            throw ScanError.timeout
        }
        return try box.get()
    }

    static func map(_ error: URLError) -> ScanError {
        switch error.code {
        case .timedOut: return .timeout
        case .cannotConnectToHost: return .cannotConnect("refused")
        case .cannotFindHost, .dnsLookupFailed: return .cannotConnect("unreachable")
        case .networkConnectionLost: return .connectionLost
        case .notConnectedToInternet: return .cannotConnect("unreachable")
        case .cancelled: return .cancelled
        default: return .cannotConnect("http \(error.code.rawValue)")
        }
    }

    static func settingsXML(version: String, width: Int, height: Int, colorMode: String, dpi: Int) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <scan:ScanSettings xmlns:scan="http://schemas.hp.com/imaging/escl/2011/05/03" xmlns:pwg="http://www.pwg.org/schemas/2010/12/sm">
          <pwg:Version>\(version)</pwg:Version>
          <scan:Intent>Document</scan:Intent>
          <pwg:ScanRegions>
            <pwg:ScanRegion>
              <pwg:ContentRegionUnits>escl:ThreeHundredthsOfInches</pwg:ContentRegionUnits>
              <pwg:XOffset>0</pwg:XOffset>
              <pwg:YOffset>0</pwg:YOffset>
              <pwg:Width>\(width)</pwg:Width>
              <pwg:Height>\(height)</pwg:Height>
            </pwg:ScanRegion>
          </pwg:ScanRegions>
          <pwg:InputSource>Platen</pwg:InputSource>
          <scan:ColorMode>\(colorMode)</scan:ColorMode>
          <scan:XResolution>\(dpi)</scan:XResolution>
          <scan:YResolution>\(dpi)</scan:YResolution>
          <pwg:DocumentFormat>image/jpeg</pwg:DocumentFormat>
          <scan:DocumentFormatExt>image/jpeg</scan:DocumentFormatExt>
        </scan:ScanSettings>
        """
    }
}

/// Reads the scanner's ability list (XML).
final class ESCLCapabilitiesParser: NSObject, XMLParserDelegate {
    private(set) var version: String?
    private var caps = ScannerCaps()
    private var path: [String] = []
    private var text = ""
    private var sawPlaten = false
    private var colorModes: Set<String> = []
    private var resolutions: Set<Int> = []
    private var rangeMin: Int?
    private var rangeMax: Int?
    private var formats: Set<String> = []

    func parse(_ data: Data) -> ScannerCaps? {
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.shouldProcessNamespaces = false
        guard parser.parse(), path.isEmpty else { return nil }

        caps.supportsColor = colorModes.isEmpty || colorModes.contains("RGB24")
        caps.supportsGray = colorModes.isEmpty || colorModes.contains("Grayscale8")
        caps.supportsJPEG = formats.isEmpty || formats.contains("image/jpeg")
        caps.supportsRAW = false
        if !resolutions.isEmpty {
            caps.dpiList = resolutions.sorted()
            caps.minDPI = caps.dpiList.first ?? 75
            caps.maxDPI = caps.dpiList.last ?? 600
        } else if let rangeMin, let rangeMax {
            caps.minDPI = rangeMin
            caps.maxDPI = rangeMax
        }
        return caps
    }

    private func local(_ name: String) -> String {
        if let colon = name.lastIndex(of: ":") { return String(name[name.index(after: colon)...]) }
        return name
    }

    private var insideADF: Bool { path.contains("Adf") }
    private var insidePlaten: Bool { path.contains("Platen") }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let name = local(elementName)
        path.append(name)
        text = ""
        if name == "Platen" { sawPlaten = true }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let name = local(elementName)
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let usable = insidePlaten || (!insideADF && !sawPlaten)

        switch name {
        case "Version":
            if path.count == 2 { version = value }
        case "MakeAndModel":
            caps.model = value
        case "MaxWidth":
            if usable, let n = Int(value), n > 0 { caps.maxWidth100 = n / 3 }
        case "MaxHeight":
            if usable, let n = Int(value), n > 0 { caps.maxHeight100 = n / 3 }
        case "ColorMode":
            if usable { colorModes.insert(value) }
        case "DocumentFormat", "DocumentFormatExt":
            if usable { formats.insert(value.lowercased()) }
        case "XResolution":
            if usable, path.contains("DiscreteResolution"), let n = Int(value) { resolutions.insert(n) }
        case "MinXResolution", "Min":
            if usable, path.contains("XResolutionRange") || name == "MinXResolution", let n = Int(value) { rangeMin = n }
        case "MaxXResolution", "Max":
            if usable, path.contains("XResolutionRange") || name == "MaxXResolution", let n = Int(value) { rangeMax = n }
        default:
            break
        }
        if !path.isEmpty { path.removeLast() }
        text = ""
    }
}
