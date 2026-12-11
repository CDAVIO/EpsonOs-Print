// EpsonOs Print - Copyright (c) 2026 CDAV.IO - https://github.com/CDAVIO/EpsonOs-Print
// Free. Not for sale and not for commercial use. License: PolyForm Noncommercial 1.0.0 (see LICENSE).

import SwiftUI
import AppKit

/// Look of the app. It follows the current macOS design: glass panels, round controls,
/// light and dark mode. Colours are black, white and gray.
/// Green means complete or ready. Red means error or avoid.
enum Theme {
    /// Glass needs macOS 26 or newer. On older systems plain gray surfaces are used.
    static var glassEnabled = true

    private static func dynamic(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        })
    }

    private static func gray(_ value: CGFloat, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: value, green: value, blue: value, alpha: alpha)
    }

    static let background = dynamic(light: gray(0.955), dark: gray(0.085))
    static let panel = dynamic(light: gray(1.00), dark: gray(0.135))
    static let surface = dynamic(light: gray(0.94), dark: gray(0.185))
    static let surfaceStrong = dynamic(light: gray(0.885), dark: gray(0.25))
    static let border = dynamic(light: gray(0, 0.10), dark: gray(1, 0.12))
    static let text = dynamic(light: gray(0.05), dark: gray(0.96))
    static let textSecondary = dynamic(light: gray(0.38), dark: gray(0.66))
    static let textFaint = dynamic(light: gray(0.58), dark: gray(0.46))
    /// Fill of the main button: black on a light window, white on a dark window.
    static let strong = dynamic(light: gray(0.07), dark: gray(0.96))
    static let onStrong = dynamic(light: gray(1.00), dark: gray(0.05))
    static let red = dynamic(
        light: NSColor(srgbRed: 0.86, green: 0.13, blue: 0.11, alpha: 1),
        dark: NSColor(srgbRed: 1.00, green: 0.30, blue: 0.26, alpha: 1)
    )
    static let onRed = Color.white
    static let green = dynamic(
        light: NSColor(srgbRed: 0.10, green: 0.62, blue: 0.30, alpha: 1),
        dark: NSColor(srgbRed: 0.24, green: 0.84, blue: 0.44, alpha: 1)
    )

    /// Public home of the project.
    static let projectURL = URL(string: "https://github.com/CDAVIO/EpsonOs-Print")!
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.1"
    }

    static let cardCorner: CGFloat = 22
    static let panelCorner: CGFloat = 20
}

/// Glass on current macOS, a soft gray surface on older systems.
private struct GlassSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    let interactive: Bool

    func body(content: Content) -> some View {
        if Theme.glassEnabled, #available(macOS 26.0, *) {
            content.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            content
                .background(shape.fill(Theme.panel).shadow(color: Color.black.opacity(0.07), radius: 8, y: 2))
                .overlay(shape.strokeBorder(Theme.border, lineWidth: 1))
        }
    }
}

extension View {
    func glassSurface<S: InsettableShape>(_ shape: S, interactive: Bool = false) -> some View {
        modifier(GlassSurface(shape: shape, interactive: interactive))
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var large = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: large ? 16 : 13, weight: .semibold))
            .foregroundColor(Theme.onStrong)
            .padding(.horizontal, large ? 26 : 16)
            .frame(minHeight: large ? 48 : 32)
            .background(
                Capsule()
                    .fill(Theme.strong.opacity(configuration.isPressed ? 0.75 : 1))
                    .shadow(color: Color.black.opacity(large ? 0.18 : 0.10), radius: large ? 8 : 4, y: 2)
            )
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(enabled ? 1 : 0.35)
            .contentShape(Capsule())
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    var large = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: large ? 16 : 13, weight: .medium))
            .foregroundColor(Theme.text)
            .padding(.horizontal, large ? 22 : 14)
            .frame(minHeight: large ? 48 : 32)
            .glassSurface(Capsule(), interactive: true)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .opacity(enabled ? 1 : 0.4)
            .contentShape(Capsule())
    }
}

/// White button used on top of a red banner.
struct OnRedButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(Color.black)
            .padding(.horizontal, 14)
            .frame(minHeight: 30)
            .background(Capsule().fill(Color.white.opacity(configuration.isPressed ? 0.8 : 1)))
            .contentShape(Capsule())
    }
}

/// A big button with an icon, used for the main actions.
struct TileButtonStyle: ButtonStyle {
    var filled: Bool
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        Group {
            if filled {
                configuration.label
                    .foregroundColor(Theme.onStrong)
                    .frame(maxWidth: .infinity, minHeight: 160)
                    .background(
                        shape
                            .fill(Theme.strong.opacity(configuration.isPressed ? 0.75 : 1))
                            .shadow(color: Color.black.opacity(0.18), radius: 10, y: 3)
                    )
            } else {
                configuration.label
                    .foregroundColor(Theme.text)
                    .frame(maxWidth: .infinity, minHeight: 160)
                    .glassSurface(shape, interactive: true)
                    .opacity(configuration.isPressed ? 0.7 : 1)
            }
        }
        .scaleEffect(configuration.isPressed ? 0.985 : 1)
        .opacity(enabled ? 1 : 0.4)
        .contentShape(shape)
    }
}

/// A row of choices where exactly one is active.
struct ChoiceBar<Value: Hashable>: View {
    let options: [(value: Value, label: String)]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                let active = option.value == selection
                Button {
                    selection = option.value
                } label: {
                    Text(option.label)
                        .font(.system(size: 13, weight: active ? .semibold : .regular))
                        .foregroundColor(active ? Theme.onStrong : Theme.text)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 15)
                        .frame(minWidth: 62, minHeight: 28)
                        .background(Capsule().fill(active ? Theme.strong : Color.clear))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Capsule().fill(Theme.surface))
        .overlay(Capsule().strokeBorder(Theme.border, lineWidth: 1))
    }
}

/// One line in an options list: icon and name on the left, control on the right.
struct OptionRow<Content: View>: View {
    let symbol: String
    let label: String
    var note: String? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(Theme.textSecondary)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(Theme.text)
                if let note {
                    Text(note)
                        .font(.system(size: 11))
                        .foregroundColor(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(width: 128, alignment: .leading)
            content()
            Spacer(minLength: 0)
        }
    }
}

struct CopiesStepper: View {
    @Binding var value: Int
    var range: ClosedRange<Int> = 1...20

    var body: some View {
        HStack(spacing: 0) {
            button("minus", enabled: value > range.lowerBound) { value = max(range.lowerBound, value - 1) }
            Text("\(value)")
                .font(.system(size: 15, weight: .semibold).monospacedDigit())
                .foregroundColor(Theme.text)
                .frame(width: 46)
            button("plus", enabled: value < range.upperBound) { value = min(range.upperBound, value + 1) }
        }
        .padding(3)
        .background(Capsule().fill(Theme.surface))
        .overlay(Capsule().strokeBorder(Theme.border, lineWidth: 1))
    }

    private func button(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(Theme.text)
                .frame(width: 34, height: 28)
                .background(Capsule().fill(Theme.surfaceStrong))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(symbol == "minus" ? "Fewer copies" : "More copies")
    }
}

/// A white (or dark) rounded panel that groups related things.
struct Card<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cardCorner, style: .continuous)
        VStack(alignment: .leading, spacing: 14) {
            content()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(Theme.panel).shadow(color: Color.black.opacity(0.05), radius: 10, y: 3))
        .overlay(shape.strokeBorder(Theme.border, lineWidth: 1))
    }
}

struct PageHeader: View {
    let symbol: String
    let title: String
    let subtitle: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(Theme.onStrong)
                .frame(width: 44, height: 44)
                .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Theme.strong))
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 26, weight: .bold))
                    .foregroundColor(Theme.text)
                Text(subtitle)
                    .font(.system(size: 13))
                    .foregroundColor(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// An empty area with a dashed outline and a hint in the middle.
struct EmptyPlaceholder: View {
    let symbol: String
    let text: String

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cardCorner, style: .continuous)
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 38, weight: .light))
                .foregroundColor(Theme.textFaint)
            Text(text)
                .font(.system(size: 13))
                .foregroundColor(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(shape.strokeBorder(Theme.border, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
    }
}

/// A turning ring that shows the app is working.
struct Spinner: View {
    var size: CGFloat = 18
    var lineWidth: CGFloat = 2.5
    var color: Color = Theme.text
    @State private var turning = false

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.15), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: 0.28)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(turning ? 360 : 0))
                .animation(.linear(duration: 0.9).repeatForever(autoreverses: false), value: turning)
        }
        .frame(width: size, height: size)
        .onAppear { turning = true }
        .accessibilityLabel("Working")
    }
}

/// A small coloured label: Complete, Error, Stopped.
struct StatusBadge: View {
    let text: String
    let symbol: String
    let color: Color

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold))
            Text(text).font(.system(size: 11, weight: .semibold))
        }
        .foregroundColor(color)
        .padding(.horizontal, 9)
        .frame(height: 22)
        .background(Capsule().fill(color.opacity(0.13)))
        .fixedSize()
    }
}

/// A monochrome progress bar. `fraction` nil shows a moving bar.
struct ProgressLine: View {
    let fraction: Double?
    @State private var phase: CGFloat = 0

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.surfaceStrong)
                if let fraction {
                    Capsule()
                        .fill(Theme.strong)
                        .frame(width: max(8, geometry.size.width * CGFloat(min(1, max(0, fraction)))))
                        .animation(.linear(duration: 0.2), value: fraction)
                } else {
                    Capsule()
                        .fill(Theme.strong)
                        .frame(width: geometry.size.width * 0.3)
                        .offset(x: phase * geometry.size.width * 0.7)
                        .onAppear {
                            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
                                phase = 1
                            }
                        }
                }
            }
        }
        .frame(height: 8)
        .clipShape(Capsule())
    }
}

/// Window frame in the current macOS style: no title text, content up to the top edge,
/// window buttons sitting inside the sidebar panel.
enum WindowChrome {
    /// Height kept free at the top of the page for the window bar.
    static let topInset: CGFloat = 52

    static func apply(to window: NSWindow) {
        window.styleMask.insert(.fullSizeContentView)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        if window.toolbar == nil {
            let toolbar = NSToolbar(identifier: "EpsonOsPrintMain")
            toolbar.showsBaselineSeparator = false
            toolbar.allowsUserCustomization = false
            window.toolbar = toolbar
        }
        window.toolbarStyle = .unified
    }
}

/// Applies `WindowChrome` to the window that shows a SwiftUI view.
struct WindowChromeInstaller: NSViewRepresentable {
    final class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { WindowChrome.apply(to: window) }
        }
    }

    func makeNSView(context: Context) -> NSView { Probe() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
