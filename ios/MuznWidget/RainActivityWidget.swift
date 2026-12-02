import SwiftUI
import WidgetKit
import ActivityKit

/// Muzn 1.4: rain Live Activity in the style of the mockups: a live countdown, intensity bars with the peak lit, a black capsule.
struct RainActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RainAttributes.self) { ctx in
            LockView(place: ctx.attributes.place, s: ctx.state)
                .environment(\.layoutDirection, .rightToLeft)
                .activityBackgroundTint(.black)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { ctx in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Bubble().padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(caption(ctx.state)).font(.system(size: 11)).foregroundStyle(Theme.cyan)
                        Countdown(s: ctx.state, size: 26)
                    }
                    .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(title(ctx.state)).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        RainBars(values: ctx.state.bars).frame(height: 34)
                        Axis()
                    }
                    .padding(.horizontal, 6)
                }
            } compactLeading: {
                Image(systemName: "drop.fill").foregroundStyle(Theme.cyan)
            } compactTrailing: {
                Countdown(s: ctx.state, size: 13).frame(maxWidth: 44)
            } minimal: {
                Image(systemName: "drop.fill").foregroundStyle(Theme.cyan)
            }
            .keylineTint(Theme.cyan)
        }
    }
}

private func raining(_ s: RainAttributes.ContentState) -> Bool { s.start <= Date().addingTimeInterval(300) }

/// What the countdown runs to: the start of the rain, or its end while it rains.
private func target(_ s: RainAttributes.ContentState) -> Date? { raining(s) ? s.end : s.start }

private func caption(_ s: RainAttributes.ContentState) -> String {
    raining(s) ? (s.end == nil ? "يمطر الآن" : "يتوقف بعد") : "المطر بعد"
}

private func title(_ s: RainAttributes.ContentState) -> String {
    let kind = WxCore.rainKind(s.peak, ar: true)
    if raining(s) { return kind + " الآن" + (s.end.map { " · حتى " + Fmt.clock($0) } ?? "") }
    return kind + " يبدأ " + Fmt.clock(s.start)
}

/// Counts down by itself (no updates needed), in tabular digits.
private struct Countdown: View {
    let s: RainAttributes.ContentState
    let size: CGFloat
    var body: some View {
        Group {
            if let t = target(s), t > Date() {
                Text(timerInterval: Date()...t, countsDown: true, showsHours: false)
            } else {
                Text("الآن")
            }
        }
        .font(.system(size: size, weight: .semibold).monospacedDigit())
        .foregroundStyle(Theme.cyan)
        .multilineTextAlignment(.trailing)
        .environment(\.layoutDirection, .leftToRight)
    }
}

private struct Bubble: View {
    var body: some View {
        Image(systemName: "cloud.rain.fill").font(.system(size: 20)).foregroundStyle(Theme.cyan)
            .frame(width: 42, height: 42).background(Theme.cyan.opacity(0.18), in: Circle())
    }
}

private struct Axis: View {
    var body: some View {
        HStack { Text("الآن"); Spacer(); Text("+١ س"); Spacer(); Text("+٢ س") }
            .font(.system(size: 10)).foregroundStyle(Color(white: 0.6))
            .environment(\.layoutDirection, .leftToRight)
    }
}

private struct LockView: View {
    let place: String
    let s: RainAttributes.ContentState
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Bubble()
                VStack(alignment: .leading, spacing: 2) {
                    Text(title(s)).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                    Text("مُزن · " + place).font(.system(size: 12)).foregroundStyle(Color(white: 0.65)).lineLimit(1)
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 0) {
                    Text(caption(s)).font(.system(size: 11)).foregroundStyle(Theme.cyan)
                    Countdown(s: s, size: 30)
                }
            }
            RainBars(values: s.bars).frame(height: 40)
            Axis()
            Text(s.sentence).font(.system(size: 12)).foregroundStyle(Color(white: 0.75)).lineLimit(2)
        }
        .padding(16)
    }
}

/// Rain rate every 15 minutes for two hours; the peak is lit, the rest softer, dry slots are faint tracks.
private struct RainBars: View {
    let values: [Double]
    var body: some View {
        GeometryReader { g in
            let mx = max(2, values.max() ?? 0)
            let peak = values.indices.max(by: { values[$0] < values[$1] })
            HStack(alignment: .bottom, spacing: 5) {
                ForEach(values.indices, id: \.self) { i in
                    ZStack(alignment: .bottom) {
                        Capsule().fill(Color.white.opacity(0.1))
                        if values[i] > 0.05 {
                            Capsule().fill(i == peak ? Theme.cyan : Theme.cyan.opacity(0.55))
                                .frame(height: max(6, g.size.height * min(1, values[i] / mx)))
                        }
                    }
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}
