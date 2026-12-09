// "Studio Matte" (linee_guida_estetica_studio_matte.md): one dark, opaque theme of neutral greys
// (R = G = B), white text, no system blue. Colour only where it is data or a minimal state.
import AppKit
import SwiftUI

enum TypeScale {
    static let title: CGFloat = 18
    static let popup: CGFloat = 18
    static let large: CGFloat = 14
    static let body: CGFloat = 13
    static let small: CGFloat = 11
    static let micro: CGFloat = 10
}

// MARK: - Palette (§2)

extension Color {
    /// Deepest plane: wells, empty tracks, fields.
    static let well = Color(white: 0.06)
    /// Top bar, status bar, sidebar, frame.
    static let window = Color(white: 0.09)
    /// Main work area: batch list, panels.
    static let page = Color(white: 0.12)
    /// Odd rows and empty-area continuation stripes (2 % white over `page`).
    static let stripe = Color.white.opacity(0.02)
    /// Selected row: flat, square, edge to edge.
    static let selection = Color.white.opacity(0.12)
    /// Text fields, chosen segments, secondary buttons, handles.
    static let raised = Color(white: 0.165)
    static let raisedHover = Color(white: 0.20)
    /// The one colour of every 1 pt line.
    static let line = Color.white.opacity(0.09)
    static let edge = Color.line
    /// Focused field, active frame, panel edges.
    static let lineStrong = Color.white.opacity(0.18)
    static let shadow = Color.black.opacity(0.5)
    /// Titles, main items, active values.
    static let strong = Color(white: 0.94)
    /// Secondary text, button symbols at rest, labels.
    static let soft = Color(white: 0.68)
    /// Metadata, placeholders, counters, units.
    static let quiet = Color(white: 0.44)
    /// Disabled foreground.
    static let disabled = Color.white.opacity(0.24)

    // Functional states, desaturated (only where strictly needed).
    static let positive = Color(hex: 0x6BA38A)
    static let caution = Color(hex: 0xC9A45C)
    static let danger = Color(hex: 0xC96A63)

    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }
}

extension NSColor {
    static let matteWindow = NSColor(white: 0.09, alpha: 1)
}

extension View {
    /// A control on the `raised` plane: opaque fill, 1 pt `line` edge, no shadow (§3).
    func raised<S: InsettableShape>(_ shape: S, strong: Bool = false) -> some View {
        background(
            shape.fill(strong ? Color.raisedHover : Color.raised)
                .overlay(shape.strokeBorder(Color.line, lineWidth: 1))
        )
    }

    /// Modal panel over the page (§3): `page` fill, corners 12, `lineStrong` edge, deep shadow.
    func modalPanel() -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return background(shape.fill(Color.page))
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.lineStrong, lineWidth: 1))
            .shadow(color: .black.opacity(0.55), radius: 24, y: 10)
    }
}

/// Backdrop behind modal panels: the whole window darkened with 48 % black (§3).
let modalBackdrop = Color.black.opacity(0.48)

enum Motion {
    static let standard = Animation.timingCurve(0.3, 0, 0.2, 1, duration: 0.22)
    static let hover = Animation.easeOut(duration: 0.12)
    static let tab = Animation.timingCurve(0.3, 0, 0.2, 1, duration: 0.22)
    static let enter = Animation.timingCurve(0.3, 0, 0.2, 1, duration: 0.22)

    static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    static func anim(_ normal: Animation) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.15) : normal
    }
}

struct Hairline: View {
    var vertical = false
    var body: some View {
        Rectangle().fill(Color.line)
            .frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
    }
}

// MARK: - Buttons (§7)

/// Text button: `soft`, `strong` on 7 % white when hovered.
struct QuietButton: View {
    let title: String
    var symbol: String? = nil
    var size: CGFloat = TypeScale.body
    let action: () -> Void
    @State private var hover = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: max(10, size - 1), weight: .medium))
                }
                Text(title)
                    .font(.system(size: size, weight: .medium))
            }
            .foregroundStyle(!isEnabled ? Color.disabled : (hover ? Color.strong : Color.soft))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(isEnabled && hover ? 0.07 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(Motion.hover) { hover = h } }
    }
}

/// Secondary (raised, 1 pt edge) or primary (light fill, dark text) button. Never system blue.
struct RaisedButton: View {
    let title: String
    var size: CGFloat = TypeScale.body
    var primary: Bool = false
    let action: () -> Void
    @State private var hover = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        Button(action: action) {
            Group {
                if primary {
                    Text(title)
                        .foregroundStyle(Color(hex: 0x121212).opacity(isEnabled ? 1 : 0.6))
                        .padding(.horizontal, 14)
                        .frame(height: 28)
                        .background(shape.fill(isEnabled ? (hover ? Color.white : Color.strong) : Color.strong.opacity(0.35)))
                } else {
                    Text(title)
                        .foregroundStyle(isEnabled ? Color.strong : Color.quiet)
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .raised(shape, strong: isEnabled && hover)
                }
            }
            .font(.system(size: size, weight: .medium))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(Motion.hover) { hover = h } }
    }
}

/// Round symbol button: top bar 32 pt / 15 pt symbol, inline 24-26 pt. `soft`, `strong` on 10 % white.
struct IconButton: View {
    let symbol: String
    var size: CGFloat = 26
    var symbolSize: CGFloat = 12
    var weight: Font.Weight = .medium
    var rotation: Double = 0
    let label: String
    let action: () -> Void
    @State private var hover = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: symbolSize, weight: weight))
                .rotationEffect(.degrees(rotation))
                .foregroundStyle(!isEnabled ? Color.disabled : (hover ? Color.strong : Color.soft))
                .frame(width: size, height: size)
                .background(Circle().fill(Color.white.opacity(isEnabled && hover ? 0.10 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .onHover { h in withAnimation(Motion.hover) { hover = h } }
    }
}

/// Round symbol menu matching `IconButton`.
struct IconMenu<Content: View>: View {
    let symbol: String
    var size: CGFloat = 26
    var symbolSize: CGFloat = 12
    var weight: Font.Weight = .medium
    let label: String
    @ViewBuilder let content: () -> Content
    @State private var hover = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Menu {
            content()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: symbolSize, weight: weight))
                .foregroundStyle(!isEnabled ? Color.disabled : (hover ? Color.strong : Color.soft))
                .frame(width: size, height: size)
                .background(Circle().fill(Color.white.opacity(isEnabled && hover ? 0.10 : 0)))
                .contentShape(Circle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .frame(width: size, height: size)
        .help(label)
        .accessibilityLabel(label)
        .onHover { h in withAnimation(Motion.hover) { hover = h } }
    }
}

/// Raised neutral pop-up menu (template, format and parameter pickers).
struct RaisedMenu<Content: View>: View {
    let title: String
    var minWidth: CGFloat? = nil
    var maxWidth: CGFloat? = nil
    var compact: Bool = false
    @ViewBuilder let content: () -> Content
    @State private var hover = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        Menu {
            content()
        } label: {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: TypeScale.body, weight: .medium))
                    .foregroundStyle(isEnabled ? Color.strong : Color.quiet)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: maxWidth, alignment: .leading)
                    .fixedSize(horizontal: maxWidth == nil, vertical: true)
                if minWidth != nil { Spacer(minLength: 4) }
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(isEnabled ? Color.soft : Color.disabled)
            }
            .padding(.horizontal, compact ? 9 : 10)
            .padding(.vertical, compact ? 4 : 5)
            .frame(minWidth: minWidth)
            .raised(shape, strong: isEnabled && hover)
            .contentShape(shape)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize(horizontal: minWidth == nil, vertical: true)
        .onHover { h in withAnimation(Motion.hover) { hover = h } }
    }
}

// MARK: - Indicators & neutral controls (§7, §9, §10)

/// One spinner per zone: 12 pt, stroke 1.6, `soft`, one turn in 0.9 s (never the system one).
struct Spinner: View {
    var size: CGFloat = 12
    var color: Color = .soft
    @State private var turning = false

    var body: some View {
        Circle()
            .trim(from: 0.15, to: 0.85)
            .stroke(color, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
            .frame(width: size, height: size)
            .rotationEffect(.degrees(turning ? 360 : 0))
            .onAppear {
                guard !Motion.reduceMotion else { return }
                withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) { turning = true }
            }
    }
}

/// Batch progress: 3 pt, 10 % white track, `strong` fill (§9).
struct NeutralProgressBar: View {
    let value: Double
    var height: CGFloat = 3

    var body: some View {
        GeometryReader { geo in
            let clamped = min(max(value, 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.10))
                Capsule()
                    .fill(Color.strong)
                    .frame(width: max(clamped > 0 ? height : 0, geo.size.width * clamped))
            }
        }
        .frame(height: height)
        .animation(Motion.anim(Motion.hover), value: value)
    }
}

/// Neutral switch: white and greys, never the accent colour.
struct NeutralSwitchStyle: ToggleStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let on = configuration.isOn
        Button {
            withAnimation(Motion.anim(Motion.hover)) { configuration.isOn.toggle() }
        } label: {
            ZStack(alignment: on ? .trailing : .leading) {
                Capsule()
                    .fill(on ? Color.white.opacity(0.62) : Color.well)
                    .overlay(Capsule().strokeBorder(Color.line, lineWidth: 1))
                Circle()
                    .fill(on ? Color(white: 0.10) : Color.soft)
                    .frame(width: 12, height: 12)
                    .padding(3)
            }
            .frame(width: 30, height: 18)
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(on ? "On" : "Off")
    }
}

/// Segmented control: `well` track with a 1 pt edge, chosen segment `raised` (§7).
struct NeutralSegmentedControl<T: Hashable & Identifiable>: View {
    let items: [T]
    @Binding var selection: T
    let title: (T) -> String
    var fontSize: CGFloat = TypeScale.body
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items) { item in
                SegmentItem(title: title(item), selected: selection == item, fontSize: fontSize, ns: ns) {
                    withAnimation(Motion.anim(Motion.standard)) { selection = item }
                }
            }
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.well)
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.line, lineWidth: 1))
        )
        .fixedSize()
    }

    private struct SegmentItem: View {
        let title: String
        let selected: Bool
        let fontSize: CGFloat
        let ns: Namespace.ID
        let action: () -> Void
        @State private var hover = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
            Button(action: action) {
                Text(title)
                    .font(.system(size: fontSize, weight: selected ? .medium : .regular))
                    .foregroundStyle(selected || hover ? Color.strong : Color.soft)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background {
                        if selected {
                            shape.fill(Color.raised)
                                .overlay(shape.strokeBorder(Color.line, lineWidth: 1))
                                .matchedGeometryEffect(id: "segment", in: ns)
                        } else if hover {
                            shape.fill(Color.white.opacity(0.04))
                        }
                    }
                    .contentShape(shape)
            }
            .buttonStyle(.plain)
            .onHover { h in withAnimation(Motion.hover) { hover = h } }
        }
    }
}

/// Neutral slider (§7): 3 pt track at 14 % white, fill 65 % white (`strong` while dragging),
/// 12 pt `strong` handle, no shadow.
struct NeutralSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double? = nil
    @State private var dragging = false
    @Environment(\.isEnabled) private var isEnabled

    private let thumbSize: CGFloat = 12

    var body: some View {
        GeometryReader { geo in
            let span = max(range.upperBound - range.lowerBound, 1e-9)
            let fraction = min(max((value - range.lowerBound) / span, 0), 1)
            let travel = max(geo.size.width - thumbSize, 1)
            let x = fraction * travel

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.14))
                    .frame(height: 3)
                Capsule()
                    .fill(!isEnabled ? Color.white.opacity(0.25) : (dragging ? Color.strong : Color.white.opacity(0.65)))
                    .frame(width: x + thumbSize / 2, height: 3)
                Circle()
                    .fill(isEnabled ? Color.strong : Color.soft)
                    .frame(width: thumbSize, height: thumbSize)
                    .offset(x: x)
            }
            .frame(height: max(thumbSize, geo.size.height))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        guard isEnabled else { return }
                        dragging = true
                        let p = min(max((g.location.x - thumbSize / 2) / travel, 0), 1)
                        var v = range.lowerBound + p * span
                        if let step, step > 0 {
                            v = (v / step).rounded() * step
                            v = min(max(v, range.lowerBound), range.upperBound)
                        }
                        value = v
                    }
                    .onEnded { _ in dragging = false }
            )
        }
        .frame(height: 18)
        .accessibilityRepresentation {
            Slider(value: $value, in: range)
        }
    }
}

/// Compact neutral stepper (- / value / +) for integer parameters.
struct NeutralStepper: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    var labelText: String? = nil

    var body: some View {
        HStack(spacing: 6) {
            if let labelText {
                Text(labelText)
                    .font(.system(size: TypeScale.body))
                    .monospacedDigit()
                    .foregroundStyle(Color.soft)
            }
            HStack(spacing: 0) {
                stepBtn("minus", disabled: value <= range.lowerBound) { value = max(range.lowerBound, value - 1) }
                Hairline(vertical: true).frame(height: 14)
                stepBtn("plus", disabled: value >= range.upperBound) { value = min(range.upperBound, value + 1) }
            }
            .raised(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
    }

    private func stepBtn(_ sym: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: sym)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(disabled ? Color.disabled : Color.soft)
                .frame(width: 24, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }
}

extension View {
    /// Text field surface (§7): `well` fill, corners 7, 1 pt `line` edge, `lineStrong` with focus.
    func matteField(focused: Bool, cornerRadius: CGFloat = 7) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return background(shape.fill(Color.well))
            .overlay(shape.strokeBorder(focused ? Color.lineStrong : Color.line, lineWidth: 1))
    }
}

/// Text field with a `quiet` placeholder and no blue focus ring (§7).
struct RaisedTextField: View {
    let placeholder: String
    @Binding var text: String
    var alignment: TextAlignment = .leading
    var autoFocus: Bool = false
    var onSubmit: (() -> Void)? = nil
    var onBlur: (() -> Void)? = nil
    var onCancel: (() -> Void)? = nil
    @FocusState private var focused: Bool

    var body: some View {
        ZStack(alignment: alignment == .trailing ? .trailing : .leading) {
            if text.isEmpty {
                Text(placeholder)
                    .font(.system(size: TypeScale.body))
                    .foregroundStyle(Color.quiet)
                    .allowsHitTesting(false)
            }
            TextField("", text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: TypeScale.body))
                .foregroundStyle(Color.strong)
                .multilineTextAlignment(alignment)
                .focused($focused)
                .onSubmit { onSubmit?() }
                .onKeyPress(.escape) {
                    if let onCancel {
                        onCancel()
                        focused = false
                        return .handled
                    }
                    return .ignored
                }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .matteField(focused: focused)
        .onAppear {
            if autoFocus {
                DispatchQueue.main.async { focused = true }
            }
        }
        .onChange(of: focused) {
            if !focused { onBlur?() }
        }
    }
}

// MARK: - Status badges (§2, §9)

/// Functional state of a badge: a small desaturated dot, never a saturated fill.
enum StatusTone {
    case neutral, positive, caution, danger

    var color: Color? {
        switch self {
        case .neutral: nil
        case .positive: .positive
        case .caution: .caution
        case .danger: .danger
        }
    }
}

/// Matte capsule badge: `raised` fill, `line` edge, `strong` text, optional 6 pt state dot.
struct StatusPill: View {
    let text: String
    var tone: StatusTone = .neutral
    var cornerRadius: CGFloat = 5

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        HStack(spacing: 5) {
            if let c = tone.color {
                Circle().fill(c).frame(width: 6, height: 6)
            }
            Text(text)
                .font(.system(size: TypeScale.small, weight: .medium))
                .foregroundStyle(tone == .neutral ? Color.soft : Color.strong)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(shape.fill(Color.raised))
        .overlay(shape.strokeBorder(Color.line, lineWidth: 1))
        .lineLimit(1)
    }
}

/// Compact round state mark: symbol in the desaturated state colour on a `raised` disc.
struct StatusDot: View {
    let symbol: String
    let tone: StatusTone
    var size: CGFloat = 17

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.48, weight: .bold))
            .foregroundStyle(tone.color ?? Color.soft)
            .frame(width: size, height: size)
            .background(Circle().fill(Color.raised))
            .overlay(Circle().strokeBorder(Color.line, lineWidth: 1))
    }
}

/// Continues the faint 2 % alternating stripes below the last row (§9).
struct EmptyStripes: View {
    let startIndex: Int
    let rowHeight: CGFloat

    var body: some View {
        Canvas { ctx, size in
            guard rowHeight > 4 else { return }
            var i = startIndex
            var y: CGFloat = 0
            while y < size.height {
                if i % 2 == 1 {
                    ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: rowHeight)),
                             with: .color(Color.stripe))
                }
                y += rowHeight
                i += 1
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Overlay Scroller (§16)

/// The scroll bar floats over the content as a bare knob (no track), whatever the system's
/// "show scroll bars" setting: a bar that takes room would narrow the list and reflow it.
struct OverlayScroller: NSViewRepresentable {
    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ v: Probe, context: Context) { v.apply() }

    final class Probe: NSView {
        private var observers: [Any] = []
        private var styleWatch: NSKeyValueObservation?
        private weak var watched: NSScrollView?

        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            apply()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
        }

        func apply() {
            guard let sv = enclosingScrollView else { return }
            if sv.scrollerStyle != .overlay { sv.scrollerStyle = .overlay }
            sv.autohidesScrollers = true
            if sv.hasHorizontalScroller { sv.hasHorizontalScroller = false }
            if sv.borderType != .noBorder { sv.borderType = .noBorder }
            guard watched !== sv else { return }
            watched = sv
            styleWatch = sv.observe(\.scrollerStyle, options: [.new]) { [weak self] sv, _ in
                guard sv.scrollerStyle != .overlay else { return }
                DispatchQueue.main.async { self?.apply() }
            }
            let nc = NotificationCenter.default
            observers.append(nc.addObserver(forName: NSScroller.preferredScrollerStyleDidChangeNotification,
                                            object: nil, queue: .main) { [weak self] _ in
                DispatchQueue.main.async { self?.apply() }
            })
            if let doc = sv.documentView {
                doc.postsFrameChangedNotifications = true
                observers.append(nc.addObserver(forName: NSView.frameDidChangeNotification, object: doc, queue: nil) { [weak sv] _ in
                    MainActor.assumeIsolated {
                        if let sv, sv.scrollerStyle != .overlay { sv.scrollerStyle = .overlay }
                    }
                })
            }
        }

        deinit { observers.forEach(NotificationCenter.default.removeObserver) }
    }
}

extension View {
    /// Put inside a ScrollView's content: see OverlayScroller.
    func overlayScroller() -> some View { background(OverlayScroller().frame(width: 0, height: 0)) }
}
