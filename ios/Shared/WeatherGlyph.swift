import SwiftUI

/// The app's weather symbol for a WMO code (same set as Android's WxGlyph): line icons drawn in a
/// 24-unit box, one stroke width, one colour per phenomenon (cloud grey, rain teal, lightning and
/// sun amber, moon gold, dust sand).
struct WxGlyph: View {
    let glyph: WxCore.Glyph
    var size: CGFloat = 28
    /// Drawn on the dark hero card: clouds and ice turn light.
    var onDark = false

    init(_ glyph: WxCore.Glyph, size: CGFloat = 28, onDark: Bool = false) { self.glyph = glyph; self.size = size; self.onDark = onDark }
    init(code: Int, day: Bool = true, dusty: Bool = false, size: CGFloat = 28, onDark: Bool = false) {
        self.init(WxCore.glyph(code: code, day: day, dusty: dusty), size: size, onDark: onDark)
    }

    var body: some View {
        Canvas { ctx, sz in
            ctx.scaleBy(x: sz.width / 24, y: sz.height / 24)
            WxGlyph.draw(glyph, in: ctx, onDark: onDark)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private static let line = StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
    private static let thick = StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)

    private static func cloud(_ x: CGFloat = 0, _ y: CGFloat = 0, _ k: CGFloat = 1) -> Path {
        func p(_ a: CGFloat, _ b: CGFloat) -> CGPoint { CGPoint(x: x + a * k, y: y + b * k) }
        var path = Path()
        path.move(to: p(6.5, 16))
        path.addCurve(to: p(3, 13), control1: p(4, 16), control2: p(3, 14.5))
        path.addCurve(to: p(6.6, 9.8), control1: p(3, 11), control2: p(4.6, 9.6))
        path.addCurve(to: p(12, 5.5), control1: p(7.2, 7.2), control2: p(9.4, 5.5))
        path.addCurve(to: p(17.4, 10.2), control1: p(15, 5.5), control2: p(17.2, 7.6))
        path.addCurve(to: p(21, 13.2), control1: p(19.5, 10.4), control2: p(21, 12))
        path.addCurve(to: p(18, 16), control1: p(21, 14.8), control2: p(19.6, 16))
        path.closeSubpath()
        return path
    }

    private static func circle(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r))
    }

    private static func crescent(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, _ dx: CGFloat, _ dy: CGFloat, _ cutR: CGFloat) -> Path {
        circle(cx, cy, r).subtracting(circle(cx + dx, cy + dy, cutR))
    }

    private static func seg(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) -> Path {
        var p = Path(); p.move(to: CGPoint(x: x0, y: y0)); p.addLine(to: CGPoint(x: x1, y: y1)); return p
    }

    private static func rays(_ cx: CGFloat, _ cy: CGFloat, _ r0: CGFloat, _ r1: CGFloat, _ degs: [Double]) -> Path {
        var p = Path()
        for d in degs {
            let a = d * .pi / 180
            p.move(to: CGPoint(x: cx + r0 * CGFloat(cos(a)), y: cy + r0 * CGFloat(sin(a))))
            p.addLine(to: CGPoint(x: cx + r1 * CGFloat(cos(a)), y: cy + r1 * CGFloat(sin(a))))
        }
        return p
    }

    private static func wave(_ y: CGFloat, _ x0: CGFloat, _ x1: CGFloat) -> Path {
        var p = Path(); p.move(to: CGPoint(x: x0, y: y))
        var x = x0, up = true
        while x < x1 - 0.1 {
            let nx = min(x1, x + 3)
            p.addQuadCurve(to: CGPoint(x: nx, y: y), control: CGPoint(x: (x + nx) / 2, y: up ? y - 1.6 : y + 1.6))
            x = nx; up.toggle()
        }
        return p
    }

    private static func dots(_ pts: [(CGFloat, CGFloat)], _ r: CGFloat) -> Path {
        var p = Path(); for (x, y) in pts { p.addPath(circle(x, y, r)) }; return p
    }

    private static func draw(_ g: WxCore.Glyph, in ctx: GraphicsContext, onDark: Bool) {
        let cloudC = GraphicsContext.Shading.color(onDark ? Color(white: 0.9) : Theme.text2)
        let rainC = GraphicsContext.Shading.color(Theme.cyan)
        let sunC = GraphicsContext.Shading.color(Theme.amber)
        let moonC = GraphicsContext.Shading.color(Theme.gold)
        let dustC = GraphicsContext.Shading.color(Theme.dust)
        let iceC = GraphicsContext.Shading.color(onDark ? .white : Theme.text)
        switch g {
        case .sun:
            ctx.stroke(circle(12, 12, 4), with: sunC, style: line)
            ctx.stroke(rays(12, 12, 6.5, 8.5, [0, 45, 90, 135, 180, 225, 270, 315]), with: sunC, style: line)
        case .moon:
            ctx.stroke(crescent(12, 12, 7.5, 4.5, -4, 6.5), with: moonC, style: line)
        case .partlyDay:
            ctx.stroke(circle(8, 8, 2.8), with: sunC, style: line)
            ctx.stroke(rays(8, 8, 4.4, 5.9, [135, 180, 225, 270, 315]), with: sunC, style: line)
            ctx.stroke(cloud(5, 6, 0.75), with: cloudC, style: line)
        case .partlyNight:
            ctx.stroke(crescent(8, 8, 4, 2.5, -2.5, 3.5), with: moonC, style: line)
            ctx.stroke(cloud(5, 6, 0.75), with: cloudC, style: line)
        case .cloud:
            ctx.stroke(cloud(0, 1), with: cloudC, style: line)
        case .fog:
            var p = seg(4, 8, 17, 8); p.addPath(seg(7, 12, 20, 12)); p.addPath(seg(4, 16, 15, 16)); p.addPath(seg(9, 20, 18, 20))
            ctx.stroke(p, with: cloudC, style: line)
        case .drizzle:
            ctx.stroke(cloud(0, -2), with: cloudC, style: line)
            ctx.fill(dots([(8.5, 18), (12.5, 19.5), (16.5, 18)], 0.9), with: rainC)
        case .rain:
            ctx.stroke(cloud(0, -2), with: cloudC, style: line)
            var p = seg(10, 17, 9, 20); p.addPath(seg(14.5, 17, 13.5, 20))
            ctx.stroke(p, with: rainC, style: thick)
        case .heavyRain:
            ctx.stroke(cloud(0, -2), with: cloudC, style: line)
            var p = Path(); for x in [7.5, 11, 14.5, 18] as [CGFloat] { p.addPath(seg(x, 16.5, x - 1.4, 20.5)) }
            ctx.stroke(p, with: rainC, style: thick)
        case .thunder:
            ctx.stroke(cloud(0, -2), with: cloudC, style: line)
            var bolt = Path()
            bolt.move(to: CGPoint(x: 12.5, y: 11.5)); bolt.addLine(to: CGPoint(x: 10.4, y: 15.5))
            bolt.addLine(to: CGPoint(x: 12.8, y: 15.5)); bolt.addLine(to: CGPoint(x: 11.4, y: 20))
            ctx.stroke(bolt, with: sunC, style: thick)
            var d = seg(7, 17, 6.1, 19.6); d.addPath(seg(16.5, 17, 15.6, 19.6))
            ctx.stroke(d, with: rainC, style: thick)
        case .hail:
            ctx.stroke(cloud(0, -2), with: cloudC, style: line)
            ctx.fill(dots([(8.5, 18), (12.5, 20), (16, 17.6)], 1.3), with: iceC)
        case .snow:
            ctx.stroke(cloud(0, -2), with: cloudC, style: line)
            var p = Path()
            for (x, y) in [(8.5, 18.5), (12.5, 20), (16.5, 18.5)] as [(CGFloat, CGFloat)] {
                p.addPath(seg(x - 1.1, y, x + 1.1, y)); p.addPath(seg(x, y - 1.1, x, y + 1.1))
            }
            ctx.stroke(p, with: iceC, style: line)
        case .dust:
            var p = wave(8, 3, 21); p.addPath(wave(12.5, 3, 21)); p.addPath(wave(17, 5, 15))
            ctx.stroke(p, with: dustC, style: line)
        }
    }
}
