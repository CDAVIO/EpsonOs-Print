// EpsonOs Print - Copyright (c) 2026 CDAV.IO - https://github.com/CDAVIO/EpsonOs-Print
// Free. Not for sale and not for commercial use. License: PolyForm Noncommercial 1.0.0 (see LICENSE).

import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct EpsonOsPrintApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var state = AppState(
        defaults: Autopilot.plan == nil
            ? .standard
            : (UserDefaults(suiteName: "io.cdav.epsonosprint.autopilot") ?? .standard),
        historyFile: Autopilot.plan == nil ? HistoryStore.defaultFile : nil
    )

    var body: some Scene {
        Window("EpsonOs Print", id: "main") {
            ContentView()
                .environmentObject(state)
                .onAppear {
                    state.start()
                    Autopilot.start(state: state)
                }
        }
        .defaultSize(width: 940, height: 780)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .help) {
                Button("EpsonOs Print on GitHub") {
                    NSWorkspace.shared.open(Theme.projectURL)
                }
            }
        }
    }
}
