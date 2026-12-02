import SwiftUI

/// Muzn 1.5: a light animated sky behind «الآن»: falling rain or snow, drifting dust or clouds, a sun glow or stars.
/// Still when Reduce Motion is on or the user turned it off.
struct SkyBackdrop: View {
    let scene: String
    let isDay: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if reduceMotion {
                Canvas { ctx, size in Sky.draw(&ctx, size, scene: scene, day: isDay, t: 0) }
            } else {
                TimelineView(.animation(minimumInterval: 1 / 30)) { tl in
                    Canvas { ctx, size in Sky.draw(&ctx, size, scene: scene, day: isDay, t: tl.date.timeIntervalSinceReferenceDate) }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

enum Sky {
    /// Stable pseudo-random 0…1 for particle i.
    static func r(_ i: Int, _ salt: Double) -> Double {
        let v = sin(Double(i) * 12.9898 + salt * 78.233) * 43758.5453
        return v - floor(v)
    }

    static func draw(_ ctx: inout GraphicsContext, _ size: CGSize, scene: String, day: Bool, t: Double) {
        let w = size.width, h = size.height
        switch scene {
        case "rain":
            var p = Path()
            for i in 0..<70 {
                let speed = 260 + r(i, 1) * 220, x0 = r(i, 2) * (w + 40)
                let y = (t * speed + r(i, 3) * (h + 40)).truncatingRemainder(dividingBy: h + 40) - 20
                let x = x0 - y * 0.18
                p.move(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x - 2.5, y: y + 12 + r(i, 4) * 8))
            }
            ctx.stroke(p, with: .color(.white.opacity(0.22)), lineWidth: 1.2)
        case "snow":
            for i in 0..<50 {
                let speed = 22 + r(i, 1) * 30
                let y = (t * speed + r(i, 3) * (h + 20)).truncatingRemainder(dividingBy: h + 20) - 10
                let x = r(i, 2) * w + sin(t * (0.6 + r(i, 5)) + Double(i)) * 10
                let d = 2 + r(i, 4) * 3
                ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: d, height: d)), with: .color(.white.opacity(0.55)))
            }
        case "dust":
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.78, green: 0.6, blue: 0.4).opacity(0.10)))
            for i in 0..<45 {
                let speed = 14 + r(i, 1) * 26
                let x = (t * speed + r(i, 2) * (w + 60)).truncatingRemainder(dividingBy: w + 60) - 30
                let y = r(i, 3) * h + sin(t * 0.5 + Double(i)) * 6
                let d = 3 + r(i, 4) * 9
                ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: d, height: d)), with: .color(Color(red: 0.85, green: 0.68, blue: 0.45).opacity(0.16)))
            }
        case "cloud":
            for i in 0..<4 {
                let cw = w * (0.5 + r(i, 1) * 0.4), ch = h * (0.18 + r(i, 2) * 0.12)
                let x = (t * (5 + r(i, 3) * 6) + r(i, 4) * (w + cw)).truncatingRemainder(dividingBy: w + cw) - cw
                let y = h * (0.05 + r(i, 5) * 0.45)
                ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: cw, height: ch)), with: .color(.white.opacity(0.05)))
            }
        default:
            if day {
                let pulse = 0.16 + 0.05 * sin(t * 0.8)
                let c = CGPoint(x: w * 0.12, y: h * 0.08)
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - w * 0.45, y: c.y - w * 0.45, width: w * 0.9, height: w * 0.9)),
                         with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.82, blue: 0.4).opacity(pulse), .clear]),
                                               center: c, startRadius: 0, endRadius: w * 0.45))
            } else {
                for i in 0..<36 {
                    let a = 0.25 + 0.35 * (0.5 + 0.5 * sin(t * (0.7 + r(i, 1) * 1.5) + Double(i)))
                    let d = 1 + r(i, 4) * 1.6
                    ctx.fill(Path(ellipseIn: CGRect(x: r(i, 2) * w, y: r(i, 3) * h * 0.7, width: d, height: d)), with: .color(.white.opacity(a)))
                }
            }
        }
    }
}
