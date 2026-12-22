import SwiftUI

/// "وضع الشاشة": a large always-on board for a tablet or a docked phone.
struct DeskView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    var closable = false
    private let tick = Timer.publish(every: 30, on: .main, in: .common).autoconnect()
    @State private var now = Date()

    var body: some View {
        GeometryReader { g in
            let wide = g.size.width > g.size.height
            ZStack(alignment: .topLeading) {
                Theme.fixed(0x0E1016).ignoresSafeArea()
                if let f = store.forecast {
                    content(f, wide: wide, scale: min(g.size.width, g.size.height) / 400)
                        .padding(28)
                } else {
                    ProgressView().tint(.white).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                if closable {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 16, weight: .bold)).foregroundStyle(Color(white: 0.7))
                            .frame(width: 40, height: 40).background(.white.opacity(0.08), in: Circle())
                    }
                    .padding(16).accessibilityLabel("إغلاق")
                }
            }
        }
        .environment(\.colorScheme, .dark)
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .onReceive(tick) { t in
            now = t
            if let f = store.forecast, t.timeIntervalSince(f.fetchedAt) > 10 * 60 { Task { await store.refresh(force: true) } }
        }
        .statusBarHidden()
    }

    @ViewBuilder private func content(_ f: Forecast, wide: Bool, scale: CGFloat) -> some View {
        let s = max(0.8, min(2.2, scale))
        let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 28 * s)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 22 * s))
        layout {
            VStack(alignment: .leading, spacing: 10 * s) {
                Text(Fmt.dev.clock(now)).font(.system(size: 72 * s, weight: .thin)).foregroundStyle(.white).monospacedDigit()
                Text(store.selected.name + " · " + Fmt.dev.weekday(now)).font(.system(size: 16 * s)).foregroundStyle(Color(white: 0.65))
                HStack(alignment: .center, spacing: 14 * s) {
                    WxGlyph(code: f.current.code, day: f.current.isDay, dusty: store.extra.dust(at: now) >= 2, size: 64 * s, onDark: true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Fmt.t(f.current.temp)).font(.system(size: 56 * s, weight: .light)).foregroundStyle(.white)
                        Text(Fmt.condition(f.current.code) + " · المحسوسة " + Fmt.t(f.current.feels)).font(.system(size: 14 * s)).foregroundStyle(Color(white: 0.7))
                    }
                }
                Text(Read.now(f, dustLevel: store.extra.dust(at: now))).font(.system(size: 17 * s, weight: .medium)).foregroundStyle(Theme.cyan)
                ForEach(store.extra.liveWarnings) { w in
                    Label("إنذار \(w.levelName): \(w.event)", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 15 * s, weight: .semibold)).foregroundStyle(w.color)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 18 * s) {
                HStack(spacing: 12 * s) {
                    ForEach(f.futureHours.prefix(6)) { h in
                        VStack(spacing: 6 * s) {
                            Text(Fmt.hour(h.time)).font(.system(size: 12 * s)).foregroundStyle(Color(white: 0.6))
                            WxGlyph(code: h.code, day: h.isDay, size: 26 * s, onDark: true)
                            Text(Fmt.t(h.temp)).font(.system(size: 16 * s, weight: .medium)).foregroundStyle(.white)
                            Text(h.prob >= 20 ? "\(Int(h.prob))%" : " ").font(.system(size: 11 * s)).foregroundStyle(Theme.cyan)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                VStack(spacing: 8 * s) {
                    ForEach(f.futureDays.prefix(5)) { d in
                        HStack(spacing: 12 * s) {
                            Text(Fmt.weekday(d.date)).font(.system(size: 15 * s)).foregroundStyle(.white).frame(width: 80 * s, alignment: .leading)
                            WxGlyph(code: d.code, size: 24 * s, onDark: true)
                            Text(d.prob >= 20 ? "\(Int(d.prob))%" : "").font(.system(size: 12 * s)).foregroundStyle(Theme.cyan).frame(width: 40 * s)
                            Spacer()
                            Text(Fmt.t(d.tMin)).font(.system(size: 15 * s)).foregroundStyle(Color(white: 0.6))
                            Text(Fmt.t(d.tMax)).font(.system(size: 15 * s, weight: .semibold)).foregroundStyle(.white).frame(width: 44 * s, alignment: .trailing)
                        }
                    }
                }
                Text("آخر تحديث " + Fmt.ago(f.fetchedAt)).font(.system(size: 11 * s)).foregroundStyle(Color(white: 0.45))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
