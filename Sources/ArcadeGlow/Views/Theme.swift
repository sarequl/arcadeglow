import SwiftUI

enum Theme {
    static let ink = Color(red: 0.027, green: 0.024, blue: 0.047)
    static let panel = Color(red: 0.067, green: 0.058, blue: 0.098)
    static let raised = Color(red: 0.098, green: 0.086, blue: 0.137)
    static let stroke = Color.white.opacity(0.08)
    static let dim = Color.white.opacity(0.55)
    static let faint = Color.white.opacity(0.32)

    static let ember = Color(red: 1.0, green: 0.55, blue: 0.26)
    static let rose = Color(red: 1.0, green: 0.27, blue: 0.53)
    static let violet = Color(red: 0.55, green: 0.36, blue: 1.0)
    static let cyan = Color(red: 0.32, green: 0.9, blue: 1.0)

    static let sunset = LinearGradient(colors: [ember, rose, violet], startPoint: .leading, endPoint: .trailing)

    static func display(_ size: CGFloat, _ weight: Font.Weight = .heavy) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

/// The wordmark: sunset gradient with a soft bloom behind it.
struct Wordmark: View {
    var size: CGFloat = 22
    private var text: Text {
        Text("ARCADEGLOW").font(Theme.display(size, .black)).tracking(size * 0.12)
    }

    var body: some View {
        let bloom = text.foregroundStyle(Theme.rose).blur(radius: size * 0.5).opacity(0.65)
        text.foregroundStyle(Theme.sunset).background(bloom)
    }
}

/// Backdrop: deep ink, two drifting color blooms, a synthwave horizon grid and scanlines.
///
/// Drawn by a plain AppKit view on its own timer, deliberately outside SwiftUI.
/// A SwiftUI TimelineView here keeps the view graph permanently dirty, and on
/// macOS 27 that sends AppKit's drag-region pass for full-size-content windows
/// into a loop ("needing another Update Structural Regions pass") that aborts the app.
struct AmbientBackground: NSViewRepresentable {
    var accent: Color = Theme.rose

    func makeNSView(context: Context) -> AmbientNSView {
        let v = AmbientNSView()
        v.accent = NSColor(accent)
        return v
    }

    func updateNSView(_ v: AmbientNSView, context: Context) {
        let c = NSColor(accent)
        if v.accent != c { v.accent = c; v.needsDisplay = true }
    }
}

final class AmbientNSView: NSView {
    var accent: NSColor = NSColor(Theme.rose)
    private var timer: Timer?
    private let start = CACurrentMediaTime()

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil } // decorative only
    override var mouseDownCanMoveWindow: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        timer?.invalidate()
        guard window != nil else { return }
        let t = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] _ in self?.needsDisplay = true }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    override func removeFromSuperview() {
        timer?.invalidate()
        super.removeFromSuperview()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let t = CACurrentMediaTime() - start + 1000
        let w = bounds.width, h = bounds.height
        let space = CGColorSpaceCreateDeviceRGB()

        ctx.setFillColor(NSColor(Theme.ink).cgColor)
        ctx.fill(bounds)

        func bloom(_ center: CGPoint, _ radius: CGFloat, _ color: NSColor) {
            let colors = [color.cgColor, color.withAlphaComponent(0).cgColor] as CFArray
            guard let g = CGGradient(colorsSpace: space, colors: colors, locations: [0, 1]) else { return }
            ctx.drawRadialGradient(g, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
        }
        bloom(CGPoint(x: w * (0.72 + 0.06 * sin(t / 9)), y: h * (0.12 + 0.05 * cos(t / 11))), 380, accent.withAlphaComponent(0.28))
        bloom(CGPoint(x: w * (0.18 + 0.05 * cos(t / 13)), y: h * (0.95 + 0.03 * sin(t / 7))), 420, NSColor(Theme.violet).withAlphaComponent(0.22))

        // Horizon grid in the bottom third, fading in toward the viewer.
        let horizon = h * 0.68
        let grid = CGMutablePath()
        for i in -14...14 {
            grid.move(to: CGPoint(x: w / 2, y: horizon))
            grid.addLine(to: CGPoint(x: w / 2 + CGFloat(i) * w / 9, y: h))
        }
        let phase = CGFloat(t.truncatingRemainder(dividingBy: 4) / 4)
        for i in 0..<12 {
            let p = (CGFloat(i) + phase) / 12
            let y = horizon + (h - horizon) * p * p
            grid.move(to: CGPoint(x: 0, y: y)); grid.addLine(to: CGPoint(x: w, y: y))
        }
        ctx.saveGState()
        ctx.addPath(grid)
        ctx.setLineWidth(1)
        ctx.replacePathWithStrokedPath()
        ctx.clip()
        let fade = [accent.withAlphaComponent(0).cgColor, accent.withAlphaComponent(0.10).cgColor] as CFArray
        if let g = CGGradient(colorsSpace: space, colors: fade, locations: [0, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: horizon), end: CGPoint(x: 0, y: h), options: [])
        }
        ctx.restoreGState()

        // Scanlines
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.18).cgColor)
        var y: CGFloat = 0
        while y < h { ctx.fill(CGRect(x: 0, y: y, width: w, height: 1)); y += 3 }
    }
}

/// A capsule-ish button with an optional glow, used for primary actions.
struct GlowButtonStyle: ButtonStyle {
    var tint: Color = Theme.rose
    var prominent = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .padding(.horizontal, 16).padding(.vertical, 9)
            .background {
                if prominent {
                    Capsule().fill(LinearGradient(colors: [tint, tint.opacity(0.75)], startPoint: .top, endPoint: .bottom))
                        .shadow(color: tint.opacity(configuration.isPressed ? 0.2 : 0.55), radius: 14, y: 4)
                } else {
                    Capsule().fill(Color.white.opacity(configuration.isPressed ? 0.14 : 0.08))
                        .overlay(Capsule().strokeBorder(Theme.stroke))
                }
            }
            .foregroundStyle(.white)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}

struct Pill: View {
    let text: String
    var color: Color = Theme.dim
    var body: some View {
        Text(text).font(Theme.mono(10, .semibold)).tracking(0.8)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.14)))
            .overlay(Capsule().strokeBorder(color.opacity(0.35), lineWidth: 0.5))
            .foregroundStyle(color)
    }
}

// MARK: - Scroll bar

/// A vertical ScrollView whose scroll bar matches the app: a thin sunset-gradient
/// knob, no grey track, fading out like macOS overlay scroll bars.
struct GlowScrollView<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView { content.background(GlowScrollerInstaller()) }
    }
}

/// SwiftUI can't style scroll bars, so this finds the NSScrollView hosting the
/// content and swaps in `GlowScroller`. It forces overlay style, so the bar also
/// stays slim when "Show scroll bars: Always" is on or a mouse is attached.
private struct GlowScrollerInstaller: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Marker() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    final class Marker: NSView {
        private var observer: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            DispatchQueue.main.async { [weak self] in self?.install() }
            if observer == nil {
                // AppKit resets the style when the system scroll bar preference changes.
                observer = NotificationCenter.default.addObserver(
                    forName: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil, queue: .main
                ) { [weak self] _ in self?.install() }
            }
        }

        private func install() {
            guard let scrollView = enclosingScrollView else { return }
            scrollView.scrollerStyle = .overlay
            if !(scrollView.verticalScroller is GlowScroller) {
                let scroller = GlowScroller()
                scroller.scrollerStyle = .overlay
                scrollView.verticalScroller = scroller
            }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }
    }
}

final class GlowScroller: NSScroller {
    override class var isCompatibleWithOverlayScrollers: Bool { true }

    /// No track: the knob floats over the ambient background.
    override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {}

    override func drawKnob() {
        let knob = rect(for: .knob)
        guard knob.height > 0 else { return }
        // Slim by default, a little wider while the pointer is over the bar (AppKit widens the slot).
        let width: CGFloat = bounds.width > 12 ? 7 : 5
        let r = NSRect(x: knob.midX - width / 2, y: knob.minY + 3, width: width, height: max(knob.height - 6, width))
        let path = NSBezierPath(roundedRect: r, xRadius: width / 2, yRadius: width / 2)
        NSGradient(colors: [NSColor(Theme.rose).withAlphaComponent(0.9), NSColor(Theme.violet).withAlphaComponent(0.9)])?
            .draw(in: path, angle: 90)
        NSColor.white.withAlphaComponent(0.18).setStroke()
        path.lineWidth = 0.5
        path.stroke()
    }
}
