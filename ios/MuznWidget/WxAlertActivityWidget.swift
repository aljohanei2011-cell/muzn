import SwiftUI
import WidgetKit
import ActivityKit

/// Muzn 1.5: storm (purple), lightning (yellow) and road trip (blue) Live Activities, in the black-capsule style.
struct WxAlertActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WxAlertAttributes.self) { ctx in
            AlertLockView(place: ctx.attributes.place, s: ctx.state)
                .environment(\.layoutDirection, .rightToLeft)
                .activityBackgroundTint(.black)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { ctx in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { AlertBubble(kind: ctx.state.kind).padding(.leading, 4) }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(ctx.state.caption).font(.system(size: 11)).foregroundStyle(alertTint(ctx.state.kind))
                        AlertValue(s: ctx.state, size: 24)
                    }
                    .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(ctx.state.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        if !ctx.state.levels.isEmpty { RoadStrip(levels: ctx.state.levels).frame(height: 8) }
                        Text(ctx.state.detail).font(.system(size: 12)).foregroundStyle(Color(white: 0.75)).lineLimit(2)
                    }
                    .padding(.horizontal, 6)
                }
            } compactLeading: {
                Image(systemName: alertIcon(ctx.state.kind)).foregroundStyle(alertTint(ctx.state.kind))
            } compactTrailing: {
                AlertValue(s: ctx.state, size: 13).frame(maxWidth: 52)
            } minimal: {
                Image(systemName: alertIcon(ctx.state.kind)).foregroundStyle(alertTint(ctx.state.kind))
            }
            .keylineTint(alertTint(ctx.state.kind))
        }
    }
}

private func alertTint(_ kind: String) -> Color {
    switch kind {
    case "storm": return Theme.fixed(0xC9A7FF)
    case "lightning": return Theme.fixed(0xFFD23F)
    default: return Theme.cyan
    }
}

private func alertIcon(_ kind: String) -> String {
    switch kind {
    case "storm": return "cloud.bolt.rain.fill"
    case "lightning": return "bolt.fill"
    default: return "car.fill"
    }
}

/// The big number: a live countdown when there is a target, the value otherwise.
private struct AlertValue: View {
    let s: WxAlertAttributes.ContentState
    let size: CGFloat
    var body: some View {
        Group {
            if let t = s.target, t > Date() {
                Text(timerInterval: Date()...t, countsDown: true, showsHours: true)
            } else {
                Text(s.value)
            }
        }
        .font(.system(size: size, weight: .semibold).monospacedDigit())
        .foregroundStyle(alertTint(s.kind))
        .multilineTextAlignment(.trailing)
        .environment(\.layoutDirection, .leftToRight)
    }
}

private struct AlertBubble: View {
    let kind: String
    var body: some View {
        Image(systemName: alertIcon(kind)).font(.system(size: 19)).foregroundStyle(alertTint(kind))
            .frame(width: 42, height: 42).background(alertTint(kind).opacity(0.18), in: Circle())
    }
}

/// Road stops from start to arrival, coloured by risk.
private struct RoadStrip: View {
    let levels: [Int]
    var body: some View {
        HStack(spacing: 2) {
            ForEach(levels.indices, id: \.self) { i in
                Capsule().fill(color(levels[i]))
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }
    private func color(_ l: Int) -> Color {
        switch l {
        case 3: return Theme.fixed(0xFF453A)
        case 2: return Theme.fixed(0xFF9F43)
        case 1: return Theme.fixed(0xFFD23F)
        default: return Theme.fixed(0x34C759)
        }
    }
}

private struct AlertLockView: View {
    let place: String
    let s: WxAlertAttributes.ContentState
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                AlertBubble(kind: s.kind)
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                    Text("مُزن · " + place).font(.system(size: 12)).foregroundStyle(Color(white: 0.65)).lineLimit(1)
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 0) {
                    Text(s.caption).font(.system(size: 11)).foregroundStyle(alertTint(s.kind))
                    AlertValue(s: s, size: 28)
                }
            }
            if !s.levels.isEmpty { RoadStrip(levels: s.levels).frame(height: 8) }
            Text(s.detail).font(.system(size: 12)).foregroundStyle(Color(white: 0.75)).lineLimit(2)
        }
        .padding(16)
    }
}
