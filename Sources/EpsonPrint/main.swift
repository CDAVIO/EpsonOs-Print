// EpsonOs Print - Copyright (c) 2026 CDAV.IO - https://github.com/CDAVIO/EpsonOs-Print
// Free. Not for sale and not for commercial use. License: PolyForm Noncommercial 1.0.0 (see LICENSE).

import Foundation
import EpsonPrintCore

let arguments = CommandLine.arguments

func value(after flag: String) -> String? {
    guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
    return arguments[index + 1]
}

if let folder = value(after: "--selftest") {
    // Checks the scanner connection and writes a text report. Used for support and testing.
    exit(SelfTest.run(
        outputFolder: URL(fileURLWithPath: folder),
        manualHost: value(after: "--host"),
        fullPage: arguments.contains("--full")
    ))
}

if let folder = value(after: "--screenshots") {
    // Draws every screen with example data and saves pictures for the README.
    MainActor.assumeIsolated {
        Screenshots.run(outputFolder: URL(fileURLWithPath: folder))
    }
    exit(0)
}

EpsonOsPrintApp.main()
