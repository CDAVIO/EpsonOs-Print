// EpsonOs Print - Copyright (c) 2026 CDAV.IO - https://github.com/CDAVIO/EpsonOs-Print
// Free. Not for sale and not for commercial use. License: PolyForm Noncommercial 1.0.0 (see LICENSE).

import Foundation
import EpsonPrintCore

/// A problem explained for people: what happened and what to do.
struct Problem: Equatable {
    var title: String
    var steps: [String]
    var detail: String? = nil
    var offerNetworkSettings = false
    var offerPrinterSettings = false
}

enum Problems {
    static func describe(_ error: Error) -> Problem {
        guard let scanError = error as? ScanError else {
            return Problem(
                title: "Something went wrong",
                steps: ["Press Try again."],
                detail: error.localizedDescription
            )
        }
        switch scanError {
        case .scannerNotFound:
            return Problem(
                title: "Scanner not found",
                steps: [
                    "Check that the printer is turned on.",
                    "Check that the Mac and the printer use the same Wi-Fi.",
                    "Then press Try again.",
                ],
                offerNetworkSettings: true
            )
        case .localNetworkDenied:
            return Problem(
                title: "The app is not allowed to use the local network",
                steps: [
                    "Press Open settings.",
                    "Turn on the switch next to EpsonOs Print.",
                    "Come back and press Try again.",
                ],
                offerNetworkSettings: true
            )
        case .cannotConnect(let why):
            if why == "refused" {
                return Problem(
                    title: "The printer does not accept the scan connection",
                    steps: [
                        "Turn the printer off, wait 10 seconds, turn it on.",
                        "Then press Try again.",
                    ]
                )
            }
            return Problem(
                title: "Cannot reach the printer",
                steps: [
                    "Check that the printer is turned on.",
                    "Check that the Mac and the printer use the same Wi-Fi.",
                    "Check that EpsonOs Print is allowed in Local Network settings.",
                ],
                detail: why == "unreachable" ? nil : why,
                offerNetworkSettings: true
            )
        case .timeout:
            return Problem(
                title: "The printer did not answer in time",
                steps: [
                    "Turn the printer off, wait 10 seconds, turn it on.",
                    "Then press Try again.",
                ]
            )
        case .busy:
            return Problem(
                title: "The scanner is busy",
                steps: [
                    "Wait until the printer stops moving.",
                    "If a phone or another computer is scanning, wait until it is finished.",
                    "Then press Try again.",
                ]
            )
        case .coverOpen:
            return Problem(
                title: "The scanner cover is open",
                steps: ["Close the cover and press Try again."]
            )
        case .paperJam:
            return Problem(
                title: "Paper is stuck in the scanner",
                steps: ["Take the paper out and press Try again."]
            )
        case .noDocument:
            return Problem(
                title: "No paper in the scanner",
                steps: ["Put the paper on the glass and press Try again."]
            )
        case .rejected:
            return Problem(
                title: "The scanner did not accept these settings",
                steps: ["Choose Quality: Normal and Size: A4, then press Try again."]
            )
        case .protocolError(let detail):
            return Problem(
                title: "The scanner gave an answer the app does not understand",
                steps: [
                    "Turn the printer off, wait 10 seconds, turn it on.",
                    "Then press Try again.",
                ],
                detail: detail
            )
        case .cancelled:
            return Problem(title: "Stopped", steps: [])
        case .connectionLost:
            return Problem(
                title: "The connection to the printer was lost",
                steps: [
                    "Check the Wi-Fi on the Mac and on the printer.",
                    "Then press Try again.",
                ]
            )
        case .badImage:
            return Problem(
                title: "The scanned picture is not complete",
                steps: ["Press Try again."]
            )
        case .saveFailed(let detail):
            return Problem(
                title: "The file could not be saved",
                steps: ["Choose another folder in Settings, then save again."],
                detail: detail
            )
        case .printFailed(let detail):
            return Problem(
                title: "The print could not start",
                steps: [
                    "Open the Printer page and check that the printer is ready.",
                    "Check that a printer is chosen in Settings.",
                ],
                detail: detail,
                offerPrinterSettings: true
            )
        }
    }
}
