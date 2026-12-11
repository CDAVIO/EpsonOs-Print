// EpsonOs Print - Copyright (c) 2026 CDAV.IO - https://github.com/CDAVIO/EpsonOs-Print
// Free. Not for sale and not for commercial use. License: PolyForm Noncommercial 1.0.0 (see LICENSE).

import SwiftUI
import EpsonPrintCore

/// The crop screen for one scanned page: drag the frame, turn the page, make it straight.
/// The scanned picture itself is kept, so the crop can be changed again later.
struct CropEditor: View {
    @EnvironmentObject var state: AppState
    let item: PageItem
    let number: Int

    @State private var edit: PageEdit
    @State private var base: CGImage?
    @State private var preview: NSImage?
    @State private var note: String?
    @State private var dragStart: CGRect?
    @State private var saving = false

    init(item: PageItem, number: Int, base: CGImage? = nil) {
        self.item = item
        self.number = number
        _edit = State(initialValue: item.edit)
        _base = State(initialValue: base)
        _preview = State(initialValue: base.flatMap { CropEditor.picture(of: $0, edit: item.edit) })
    }

    var body: some View {
        ZStack {
            Theme.background.opacity(0.78)
            VStack(alignment: .leading, spacing: 14) {
                header
                canvas
                tools
                footer
            }
            .padding(22)
            .frame(maxWidth: 860, maxHeight: .infinity)
            .glassSurface(RoundedRectangle(cornerRadius: 30, style: .continuous))
            .padding(.horizontal, 36)
            .padding(.top, WindowChrome.topInset + 4)
            .padding(.bottom, 26)
        }
        .task {
            guard base == nil else { return }
            let jpeg = item.original.jpeg
            let loaded: CGImage? = await backgroundValue {
                guard let image = PageCropper.decode(jpeg) else { return nil }
                return PageCropper.render(image: image, edit: .none, maxPixel: 1400)
            }
            base = loaded
            refresh()
            if loaded == nil { note = "This page cannot be shown." }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "crop")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(Theme.onStrong)
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.strong))
            VStack(alignment: .leading, spacing: 2) {
                Text("Crop page \(number)")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(Theme.text)
                Text("Drag the corners to choose what to keep. Use Auto to find the paper again.")
                    .font(.system(size: 12))
                    .foregroundColor(Theme.textSecondary)
            }
            Spacer()
        }
    }

    private var canvas: some View {
        GeometryReader { geometry in
            if let preview {
                let frame = CropEditor.fitted(preview.size, in: geometry.size)
                let rect = CGRect(
                    x: frame.minX + edit.crop.minX * frame.width,
                    y: frame.minY + edit.crop.minY * frame.height,
                    width: edit.crop.width * frame.width,
                    height: edit.crop.height * frame.height
                )
                ZStack {
                    Image(nsImage: preview)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: frame.width, height: frame.height)
                        .position(x: frame.midX, y: frame.midY)

                    Path { path in
                        path.addRect(frame)
                        path.addRect(rect)
                    }
                    .fill(Color.black.opacity(0.5), style: FillStyle(eoFill: true))
                    .allowsHitTesting(false)

                    Rectangle()
                        .fill(Color.white.opacity(0.001))
                        .frame(width: max(1, rect.width), height: max(1, rect.height))
                        .position(x: rect.midX, y: rect.midY)
                        .gesture(drag(.move, in: frame))

                    Rectangle()
                        .strokeBorder(Color.white, lineWidth: 2)
                        .frame(width: max(1, rect.width), height: max(1, rect.height))
                        .position(x: rect.midX, y: rect.midY)
                        .shadow(color: Color.black.opacity(0.6), radius: 1.5)
                        .allowsHitTesting(false)

                    ForEach(CropHandle.resizing, id: \.self) { handle in
                        handleMark(handle)
                            .position(handle.point(in: rect))
                            .gesture(drag(handle, in: frame))
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
            } else {
                VStack(spacing: 10) {
                    Spinner(size: 26)
                    Text("Opening the page")
                        .font(.system(size: 12))
                        .foregroundColor(Theme.textSecondary)
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: Theme.cardCorner, style: .continuous).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardCorner, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
    }

    private func handleMark(_ handle: CropHandle) -> some View {
        Group {
            if handle.isCorner {
                Circle()
                    .fill(Color.white)
                    .frame(width: 16, height: 16)
                    .overlay(Circle().strokeBorder(Color.black.opacity(0.55), lineWidth: 1))
            } else {
                Capsule()
                    .fill(Color.white)
                    .frame(width: handle.isHorizontalEdge ? 30 : 8, height: handle.isHorizontalEdge ? 8 : 30)
                    .overlay(Capsule().strokeBorder(Color.black.opacity(0.55), lineWidth: 1))
            }
        }
        .shadow(color: Color.black.opacity(0.35), radius: 2, y: 1)
        .frame(width: 34, height: 34)
        .contentShape(Rectangle())
    }

    private var tools: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button { runAuto() } label: { Label("Auto", systemImage: "wand.and.stars") }
                    .buttonStyle(SecondaryButtonStyle())
                    .help("Find the paper, make it straight and cut the empty part")
                Button { turn(right: false) } label: { Label("Turn left", systemImage: "rotate.left") }
                    .buttonStyle(SecondaryButtonStyle())
                Button { turn(right: true) } label: { Label("Turn right", systemImage: "rotate.right") }
                    .buttonStyle(SecondaryButtonStyle())
                Button { fullPage() } label: { Label("Full page", systemImage: "arrow.up.left.and.arrow.down.right") }
                    .buttonStyle(SecondaryButtonStyle())
                    .help("Keep the whole scanned page")
                Spacer(minLength: 12)
                Image(systemName: "level")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(Theme.textSecondary)
                Text("Straighten")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(Theme.text)
                Slider(value: straightenBinding, in: -PageCropper.straightenLimit...PageCropper.straightenLimit)
                    .tint(Theme.text)
                    .frame(width: 150)
                    .accessibilityLabel("Straighten")
                Text(String(format: "%+.1f\u{00B0}", edit.straighten))
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundColor(Theme.text)
                    .frame(width: 46, alignment: .trailing)
            }
            .disabled(base == nil || saving)
            if let note {
                Label(note, systemImage: "info.circle")
                    .font(.system(size: 12))
                    .foregroundColor(Theme.textSecondary)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Text(sizeText)
                .font(.system(size: 12))
                .foregroundColor(Theme.textSecondary)
            Spacer()
            Button { state.cancelEdit() } label: { Label("Cancel", systemImage: "xmark") }
                .buttonStyle(SecondaryButtonStyle(large: true))
                .keyboardShortcut(.cancelAction)
                .disabled(saving)
            Button { done() } label: {
                HStack(spacing: 8) {
                    if saving { Spinner(size: 16) } else { Image(systemName: "checkmark") }
                    Text("Done")
                }
            }
            .buttonStyle(PrimaryButtonStyle(large: true))
            .keyboardShortcut(.defaultAction)
            .disabled(base == nil || saving)
        }
    }

    /// The size of the kept part on paper, so the user sees what will be saved.
    private var sizeText: String {
        let turned = edit.quarterTurns % 2 == 0
            ? (item.original.pixelWidth, item.original.pixelHeight)
            : (item.original.pixelHeight, item.original.pixelWidth)
        let dpi = Double(max(item.original.dpi, 1))
        let width = Double(turned.0) * edit.cropWidth / dpi * 2.54
        let height = Double(turned.1) * edit.cropHeight / dpi * 2.54
        return String(format: "Kept part: %.1f x %.1f cm", width, height)
    }

    // MARK: Actions

    private var straightenBinding: Binding<Double> {
        Binding(
            get: { edit.straighten },
            set: { value in
                let rounded = (value * 10).rounded() / 10
                guard rounded != edit.straighten else { return }
                edit.straighten = rounded
                note = nil
                refresh()
            }
        )
    }

    private func refresh() {
        guard let base else { preview = nil; return }
        preview = CropEditor.picture(of: base, edit: edit)
    }

    /// The whole turned page for the screen. The crop frame is drawn over it.
    static func picture(of base: CGImage, edit: PageEdit) -> NSImage? {
        let whole = PageEdit(quarterTurns: edit.quarterTurns, straighten: edit.straighten)
        guard let image = PageCropper.render(image: base, edit: whole) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }

    private func runAuto() {
        guard let base else { return }
        if let found = PageCropper.detect(image: base, quarterTurns: edit.quarterTurns) {
            edit = found
            note = nil
        } else {
            note = "No clear paper edge was found. Drag the corners yourself."
        }
        refresh()
    }

    private func turn(right: Bool) {
        edit = edit.turned(right: right)
        note = nil
        refresh()
    }

    private func fullPage() {
        edit = PageEdit(quarterTurns: edit.quarterTurns)
        note = nil
        refresh()
    }

    private func done() {
        guard !saving else { return }
        saving = true
        let chosen = edit
        let id = item.id
        Task { await state.applyEdit(chosen, to: id) }
    }

    private func drag(_ handle: CropHandle, in frame: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let start = dragStart ?? edit.crop
                if dragStart == nil { dragStart = start }
                guard frame.width > 1, frame.height > 1 else { return }
                edit.crop = handle.moved(
                    start,
                    dx: Double(value.translation.width / frame.width),
                    dy: Double(value.translation.height / frame.height)
                )
            }
            .onEnded { _ in dragStart = nil }
    }

    static func fitted(_ size: CGSize, in area: CGSize) -> CGRect {
        guard size.width > 0, size.height > 0, area.width > 0, area.height > 0 else { return .zero }
        let scale = min(area.width / size.width, area.height / size.height)
        let width = size.width * scale
        let height = size.height * scale
        return CGRect(x: (area.width - width) / 2, y: (area.height - height) / 2, width: width, height: height)
    }
}

/// The eight points of the crop frame that can be dragged, and the frame itself.
enum CropHandle: Hashable {
    case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left, move

    static let resizing: [CropHandle] = [.top, .right, .bottom, .left, .topLeft, .topRight, .bottomRight, .bottomLeft]

    var isCorner: Bool {
        switch self {
        case .topLeft, .topRight, .bottomRight, .bottomLeft: return true
        default: return false
        }
    }

    var isHorizontalEdge: Bool { self == .top || self == .bottom }

    private var movesLeft: Bool { self == .topLeft || self == .left || self == .bottomLeft }
    private var movesRight: Bool { self == .topRight || self == .right || self == .bottomRight }
    private var movesTop: Bool { self == .topLeft || self == .top || self == .topRight }
    private var movesBottom: Bool { self == .bottomLeft || self == .bottom || self == .bottomRight }

    func point(in rect: CGRect) -> CGPoint {
        let x: CGFloat = movesLeft ? rect.minX : (movesRight ? rect.maxX : rect.midX)
        let y: CGFloat = movesTop ? rect.minY : (movesBottom ? rect.maxY : rect.midY)
        return CGPoint(x: x, y: y)
    }

    /// The crop after this handle is dragged by a part of the page (dx, dy from -1 to 1).
    func moved(_ start: CGRect, dx: Double, dy: Double) -> CGRect {
        let least = 0.04
        var minX = Double(start.minX)
        var minY = Double(start.minY)
        var maxX = Double(start.maxX)
        var maxY = Double(start.maxY)
        if self == .move {
            let shiftX = min(max(dx, -minX), 1 - maxX)
            let shiftY = min(max(dy, -minY), 1 - maxY)
            return CGRect(x: minX + shiftX, y: minY + shiftY, width: maxX - minX, height: maxY - minY)
        }
        if movesLeft { minX = min(max(0, minX + dx), maxX - least) }
        if movesRight { maxX = max(min(1, maxX + dx), minX + least) }
        if movesTop { minY = min(max(0, minY + dy), maxY - least) }
        if movesBottom { maxY = max(min(1, maxY + dy), minY + least) }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}
