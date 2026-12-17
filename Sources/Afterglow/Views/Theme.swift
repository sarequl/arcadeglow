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
        Text("AFTERGLOW").font(Theme.display(size, .black)).tracking(size * 0.12)
    }

    var body: some View {
        let bloom = text.foregroundStyle(Theme.rose).blur(radius: size * 0.5).opacity(0.65)
        text.foregroundStyle(Theme.sunset).background(bloom)
    }
}

/// Backdrop: deep ink, two drifting color blooms, a synthwave horizon grid and scanlines.
struct AmbientBackground: View {
    var accent: Color = Theme.rose

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            Canvas { g, size in Self.draw(&g, size: size, t: t, accent: accent) }
        }
        .ignoresSafeArea()
    }

    private static func draw(_ g: inout GraphicsContext, size: CGSize, t: Double, accent: Color) {
        g.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Theme.ink))

        // Blooms
        let w = size.width, h = size.height
        let b1 = CGPoint(x: w * (0.72 + 0.06 * sin(t / 9)), y: h * (0.12 + 0.05 * cos(t / 11)))
        let b2 = CGPoint(x: w * (0.18 + 0.05 * cos(t / 13)), y: h * (0.95 + 0.03 * sin(t / 7)))
        let g1 = Gradient(colors: [accent.opacity(0.28), .clear])
        let g2 = Gradient(colors: [Theme.violet.opacity(0.22), .clear])
        g.fill(Path(ellipseIn: CGRect(x: b1.x - 380, y: b1.y - 300, width: 760, height: 600)),
               with: .radialGradient(g1, center: b1, startRadius: 0, endRadius: 380))
        g.fill(Path(ellipseIn: CGRect(x: b2.x - 420, y: b2.y - 320, width: 840, height: 640)),
               with: .radialGradient(g2, center: b2, startRadius: 0, endRadius: 420))

        // Horizon grid in the bottom third
        let horizon: CGFloat = h * 0.68
        let vanish = CGPoint(x: w / 2, y: horizon)
        var grid = Path()
        for i in -14...14 {
            let x: CGFloat = w / 2 + CGFloat(i) * w / 9
            grid.move(to: vanish)
            grid.addLine(to: CGPoint(x: x, y: h))
        }
        let phase = CGFloat(t.truncatingRemainder(dividingBy: 4) / 4)
        for i in 0..<12 {
            let p: CGFloat = (CGFloat(i) + phase) / 12
            let y: CGFloat = horizon + (h - horizon) * p * p
            grid.move(to: CGPoint(x: 0, y: y))
            grid.addLine(to: CGPoint(x: w, y: y))
        }
        let fade = Gradient(colors: [.clear, accent.opacity(0.10)])
        g.stroke(grid, with: .linearGradient(fade, startPoint: CGPoint(x: 0, y: horizon), endPoint: CGPoint(x: 0, y: h)), lineWidth: 1)

        // Scanlines
        var lines = Path()
        var y: CGFloat = 0
        while y < h { lines.addRect(CGRect(x: 0, y: y, width: w, height: 1)); y += 3 }
        g.fill(lines, with: .color(.black.opacity(0.18)))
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
