// EpsonOs Print - Copyright (c) 2026 CDAV.IO - https://github.com/CDAVIO/EpsonOs-Print
// Free. Not for sale and not for commercial use. License: PolyForm Noncommercial 1.0.0 (see LICENSE).

import SwiftUI
import EpsonPrintCore

struct ContentView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                TopBar()
                if state.networkDenied {
                    NetworkDeniedBar()
                        .frame(maxWidth: Self.pageWidth)
                        .padding(.horizontal, 28)
                        .padding(.bottom, 12)
                }
                if let banner = state.banner {
                    BannerView(banner: banner)
                        .frame(maxWidth: Self.pageWidth)
                        .padding(.horizontal, 28)
                }
                detail
                    .frame(maxWidth: Self.pageWidth + 56, maxHeight: .infinity, alignment: .top)
                    .frame(maxWidth: .infinity)
                BottomMenu()
                FooterBar()
                    .padding(.top, 8)
            }
            .disabled(state.isBusy)

            if let activity = state.activity {
                ActivityOverlay(activity: activity)
            }
            if state.flipPromptVisible {
                FlipPrompt()
            }
            if let id = state.editingPageID, let index = state.pages.firstIndex(where: { $0.id == id }) {
                CropEditor(item: state.pages[index], number: index + 1, base: state.editorPreview)
                    .id(id)
            }
        }
        .frame(minWidth: 860, minHeight: 720)
        .background(Theme.background)
        .background(WindowChromeInstaller())
        .ignoresSafeArea()
        .foregroundColor(Theme.text)
        .tint(Theme.strong)
    }

    /// Pages stay readable on a very wide window.
    static let pageWidth: CGFloat = 900

    @ViewBuilder
    private var detail: some View {
        switch state.section {
        case .scan: ScanView()
        case .copy: CopyView()
        case .print: PrintView()
        case .queue: QueueView()
        case .history: HistoryView()
        case .printer: PrinterView()
        case .settings: SettingsView()
        }
    }
}

/// The strip at the top of the window: app name in the middle, device status on the right.
struct TopBar: View {
    var body: some View {
        ZStack {
            HStack(spacing: 6) {
                Text("EpsonOs Print")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(Theme.text)
                Text("CDAV.IO")
                    .font(.system(size: 9, weight: .semibold))
                    .kerning(1.2)
                    .foregroundColor(Theme.textFaint)
            }
            HStack {
                Spacer()
                DeviceStatus()
            }
            .padding(.trailing, 16)
        }
        .frame(height: WindowChrome.topInset)
    }
}

/// The main menu: a floating bar at the bottom, in the middle of the window.
struct BottomMenu: View {
    var body: some View {
        HStack(spacing: 2) {
            ForEach(AppSection.allCases) { section in
                MenuButton(section: section)
            }
        }
        .padding(6)
        .glassSurface(Capsule())
    }
}

struct MenuButton: View {
    @EnvironmentObject var state: AppState
    let section: AppSection

    var body: some View {
        let active = state.section == section
        Button {
            state.section = section
        } label: {
            VStack(spacing: 3) {
                Image(systemName: section.symbol)
                    .font(.system(size: 17, weight: .medium))
                    .frame(height: 22)
                Text(section.title)
                    .font(.system(size: 11, weight: active ? .semibold : .medium))
                    .lineLimit(1)
            }
            .foregroundColor(active ? Theme.onStrong : Theme.text)
            .frame(width: 82, height: 52)
            .background(Capsule().fill(active ? Theme.strong : Color.clear))
            .overlay(alignment: .topTrailing) {
                if section == .queue, !state.jobs.isEmpty {
                    Text("\(state.jobs.count)")
                        .font(.system(size: 10, weight: .bold).monospacedDigit())
                        .foregroundColor(Theme.onRed)
                        .padding(.horizontal, 5)
                        .frame(minWidth: 17, minHeight: 17)
                        .background(Capsule().fill(Theme.red))
                        .offset(x: -14, y: 3)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(section.title)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

/// Small status pill at the top right: printer and scanner.
struct DeviceStatus: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        HStack(spacing: 12) {
            item(
                title: "Printer",
                value: printerText,
                problem: state.currentPrinter == nil || state.currentPrinter?.state == .paused
            )
            Rectangle().fill(Theme.border).frame(width: 1, height: 14)
            item(
                title: "Scanner",
                value: scannerText,
                problem: !scannerReady,
                searching: !scannerReady && !state.networkDenied
            )
        }
        .padding(.horizontal, 12)
        .frame(height: 28)
        .background(Capsule().fill(Theme.panel))
        .overlay(Capsule().strokeBorder(Theme.border, lineWidth: 1))
        .fixedSize()
    }

    private var scannerReady: Bool {
        !state.manualHost.trimmingCharacters(in: .whitespaces).isEmpty || state.currentScanner != nil
    }

    private var printerText: String {
        guard let printer = state.currentPrinter else { return "Not added" }
        switch printer.state {
        case .paused: return "Paused"
        case .printing: return "Printing"
        default: return "Ready"
        }
    }

    private var scannerText: String {
        if !state.manualHost.trimmingCharacters(in: .whitespaces).isEmpty { return "Address set" }
        if state.currentScanner != nil { return "Ready" }
        return state.networkDenied ? "Not allowed" : "Searching"
    }

    private func item(title: String, value: String, problem: Bool, searching: Bool = false) -> some View {
        HStack(spacing: 6) {
            if searching {
                Spinner(size: 10, lineWidth: 2, color: Theme.textSecondary)
            } else {
                Circle()
                    .fill(problem ? Theme.red : Theme.green)
                    .frame(width: 8, height: 8)
            }
            Text(title)
                .font(.system(size: 11))
                .foregroundColor(Theme.textSecondary)
            Text(value)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(searching ? Theme.textSecondary : (problem ? Theme.red : Theme.text))
        }
    }
}

struct NetworkDeniedBar: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text("The app is not allowed to use the local network. It cannot find the printer.")
            .font(.system(size: 13, weight: .semibold))
            Spacer()
            Button("Open settings") { state.openLocalNetworkSettings() }
                .buttonStyle(OnRedButtonStyle())
        }
        .foregroundColor(Theme.onRed)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.red))
    }
}

struct BannerView: View {
    @EnvironmentObject var state: AppState
    let banner: Banner

    var body: some View {
        switch banner {
        case .complete(let title, let detail, let files):
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 24))
                    .foregroundColor(Theme.green)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(Theme.text)
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundColor(Theme.textSecondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    if !files.isEmpty {
                        HStack(spacing: 8) {
                            Button { state.reveal(files) } label: {
                                Label("Show in Finder", systemImage: "folder")
                            }
                            .buttonStyle(PrimaryButtonStyle())
                            Button { NSWorkspace.shared.open(files[0]) } label: {
                                Label("Open", systemImage: "arrow.up.forward.square")
                            }
                            .buttonStyle(SecondaryButtonStyle())
                        }
                        .padding(.top, 6)
                    }
                }
                Spacer(minLength: 0)
                closeButton(color: Theme.textSecondary)
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Theme.panel)
                    .shadow(color: Color.black.opacity(0.06), radius: 10, y: 3)
            )
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.green, lineWidth: 2))

        case .problem(let problem):
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "xmark.octagon.fill")
                    .font(.system(size: 24))
                VStack(alignment: .leading, spacing: 5) {
                    Text(problem.title)
                        .font(.system(size: 15, weight: .bold))
                    ForEach(Array(problem.steps.enumerated()), id: \.offset) { index, step in
                        Text(problem.steps.count > 1 ? "\(index + 1). \(step)" : step)
                            .font(.system(size: 13))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let detail = problem.detail, !detail.isEmpty {
                        Text(detail)
                            .font(.system(size: 11, design: .monospaced))
                            .opacity(0.8)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(spacing: 8) {
                        Button { state.retryLastAction() } label: {
                            Label("Try again", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(OnRedButtonStyle())
                        if problem.offerNetworkSettings {
                            Button("Open settings") { state.openLocalNetworkSettings() }
                                .buttonStyle(OnRedButtonStyle())
                        }
                        if problem.offerPrinterSettings {
                            Button("Open printer settings") { state.openPrinterSettings() }
                                .buttonStyle(OnRedButtonStyle())
                        }
                    }
                    .padding(.top, 6)
                }
                Spacer(minLength: 0)
                closeButton(color: Theme.onRed)
            }
            .foregroundColor(Theme.onRed)
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Theme.red)
                    .shadow(color: Color.black.opacity(0.10), radius: 10, y: 3)
            )

        case .info(let text):
            HStack(spacing: 12) {
                Image(systemName: "info.circle.fill")
                    .font(.system(size: 18))
                    .foregroundColor(Theme.textSecondary)
                Text(text)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Theme.text)
                Spacer()
                closeButton(color: Theme.textSecondary)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.panel))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
        }
    }

    private func closeButton(color: Color) -> some View {
        Button {
            state.dismissBanner()
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(color)
                .frame(width: 26, height: 26)
                .background(Circle().fill(color.opacity(0.14)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help("Close")
    }
}

/// Covers the window while the scanner or printer works, with a clear Stop button.
struct ActivityOverlay: View {
    @EnvironmentObject var state: AppState
    let activity: Activity

    var body: some View {
        ZStack {
            Theme.background.opacity(0.72)
            VStack(spacing: 18) {
                ZStack {
                    Spinner(size: 68, lineWidth: 3.5)
                    Image(systemName: activity.symbol)
                        .font(.system(size: 26, weight: .medium))
                        .foregroundColor(Theme.text)
                }
                Text(activity.title)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(Theme.text)
                    .multilineTextAlignment(.center)
                Text(activity.detail)
                    .font(.system(size: 13))
                    .foregroundColor(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)

                TimelineView(.periodic(from: .now, by: 0.25)) { timeline in
                    let elapsed = timeline.date.timeIntervalSince(activity.startedAt)
                    VStack(spacing: 8) {
                        ProgressLine(fraction: fraction(elapsed: elapsed))
                        Text(seconds(elapsed))
                            .font(.system(size: 12).monospacedDigit())
                            .foregroundColor(Theme.textSecondary)
                    }
                }

                if activity.cancellable {
                    Button { state.cancelActivity() } label: {
                        Label("Stop", systemImage: "stop.fill")
                    }
                    .buttonStyle(SecondaryButtonStyle(large: true))
                    .keyboardShortcut(.cancelAction)
                }
            }
            .padding(30)
            .frame(width: 400)
            .glassSurface(RoundedRectangle(cornerRadius: 30, style: .continuous))
        }
    }

    private func fraction(elapsed: Double) -> Double? {
        guard let expected = activity.expectedSeconds, expected > 1 else { return nil }
        return min(0.97, max(0.02, elapsed / expected))
    }

    private func seconds(_ elapsed: Double) -> String {
        let value = max(0, Int(elapsed))
        return "\(value) seconds"
    }
}

/// Asks the user to turn the ID card over before the second side is scanned.
struct FlipPrompt: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        ZStack {
            Theme.background.opacity(0.72)
            VStack(spacing: 16) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 34, weight: .medium))
                    .foregroundColor(Theme.text)
                Text("Side 1 is scanned")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(Theme.text)
                Text("Turn the card over. Put it in the same corner of the glass. Close the cover. Then press Scan side 2.")
                .font(.system(size: 13))
                .foregroundColor(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

                Button { state.answerFlip(.scanBack) } label: {
                    Label("Scan side 2", systemImage: "doc.viewfinder")
                }
                .buttonStyle(PrimaryButtonStyle(large: true))
                    .keyboardShortcut(.defaultAction)
                HStack(spacing: 8) {
                    Button { state.answerFlip(.oneSide) } label: {
                        Label("Print side 1 only", systemImage: "printer")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    Button { state.answerFlip(.cancel) } label: {
                        Label("Stop", systemImage: "stop.fill")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                        .keyboardShortcut(.cancelAction)
                }
            }
            .padding(30)
            .frame(width: 430)
            .glassSurface(RoundedRectangle(cornerRadius: 30, style: .continuous))
        }
    }
}

/// The line at the bottom of every page: name, version, copyright and the project link.
struct FooterBar: View {
    var body: some View {
        HStack(spacing: 8) {
            Text("EpsonOs Print v\(Theme.version)")
                .fontWeight(.semibold)
                .foregroundColor(Theme.textSecondary)
            Text("·")
            Text("Copyright \u{00A9} 2026 CDAV.IO")
            Text("|")
            Link(destination: Theme.projectURL) {
                HStack(spacing: 4) {
                    Image(systemName: "link")
                    Text("GitHub")
                }
                .fontWeight(.semibold)
                .foregroundColor(Theme.text)
            }
            .help(Theme.projectURL.absoluteString)
        }
        .font(.system(size: 11))
        .foregroundColor(Theme.textFaint)
        .frame(maxWidth: .infinity)
        .padding(.bottom, 12)
    }
}
