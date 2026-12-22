import SwiftUI

/// Pill-shaped segmented switch (light on cards, dark on the hero card).
struct Segmented: View {
    let items: [String]
    @Binding var selection: Int
    var dark = false

    var body: some View {
        HStack(spacing: 4) {
            ForEach(items.indices, id: \.self) { i in
                Button { withAnimation(.easeOut(duration: 0.2)) { selection = i } } label: {
                    Text(items[i]).mFont(12, .medium)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .foregroundStyle(fg(i))
                        .background(bg(i), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == i ? .isSelected : [])
            }
        }
        .padding(3)
        .background(dark ? Color.clear : Theme.card2, in: Capsule())
    }

    private func fg(_ i: Int) -> Color { selection == i ? (dark ? Color(white: 0.07) : Theme.text) : (dark ? Theme.heroText2 : Theme.text2) }
    private func bg(_ i: Int) -> Color { selection == i ? (dark ? .white : Theme.card) : .clear }
}

/// Small line chart without axes.
struct Sparkline: View {
    let values: [Double]
    var color: Color = Theme.accent
    var fill = false
    var dot: Int? = nil

    var body: some View {
        GeometryReader { g in
            let pts = points(in: g.size)
            ZStack {
                if fill, pts.count > 1 {
                    Path { p in
                        p.move(to: CGPoint(x: pts[0].x, y: g.size.height))
                        pts.forEach { p.addLine(to: $0) }
                        p.addLine(to: CGPoint(x: pts[pts.count - 1].x, y: g.size.height))
                    }
                    .fill(LinearGradient(colors: [color.opacity(0.35), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                }
                Path { p in
                    guard let f = pts.first else { return }
                    p.move(to: f); pts.dropFirst().forEach { p.addLine(to: $0) }
                }
                .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                if let d = dot, pts.indices.contains(d) {
                    Circle().fill(.white).frame(width: 8, height: 8).position(pts[d])
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }

    private func points(in s: CGSize) -> [CGPoint] {
        guard values.count > 1, let lo = values.min(), let hi = values.max() else { return [] }
        let span = max(hi - lo, 0.001)
        return values.enumerated().map { i, v in
            CGPoint(x: s.width * CGFloat(i) / CGFloat(values.count - 1), y: 4 + (s.height - 8) * CGFloat(1 - (v - lo) / span))
        }
    }
}

/// Vertical bars (rain per step). The highlighted bar is dark.
struct Bars: View {
    let values: [Double]
    var maxValue: Double? = nil
    var highlight: Int? = nil
    var spacing: CGFloat = 3

    var body: some View {
        GeometryReader { g in
            let top = max(maxValue ?? (values.max() ?? 1), 0.001)
            HStack(alignment: .bottom, spacing: spacing) {
                ForEach(values.indices, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(i == highlight ? Theme.hero : (values[i] > 0.02 ? Theme.rain : Theme.empty))
                        .frame(height: max(3, g.size.height * CGFloat(min(1, values[i] / top))))
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
}

/// Low–high range on a shared scale (10-day list).
struct RangeBar: View {
    let lo: Double, hi: Double, minAll: Double, maxAll: Double
    var body: some View {
        GeometryReader { g in
            let span = max(maxAll - minAll, 1)
            let a = CGFloat((lo - minAll) / span), b = CGFloat((hi - minAll) / span)
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.card2)
                Capsule().fill(LinearGradient(colors: [Theme.rain, Theme.amber], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(6, g.size.width * (b - a))).offset(x: g.size.width * a)
            }
        }
        .frame(height: 6)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
}

struct Chip: View {
    let text: String
    var fg: Color = Theme.rainDeep
    var bg: Color = Theme.rainSoft
    var body: some View {
        Text(text).mFont(12, .medium).foregroundStyle(fg)
            .padding(.horizontal, 10).padding(.vertical, 4).background(bg, in: Capsule())
    }
}

struct CardTitle: View {
    let title: String
    var trailing: String? = nil
    var onDark = false
    var body: some View {
        HStack(spacing: 10) {
            if let sym = FeatureIcon.symbol(for: title) { FeatureIcon(system: sym, gold: title.contains("صلاة") || title.contains("شمس"), size: 36) }
            Text(title).mFont(15, .semibold).foregroundStyle(onDark ? Color.white : Theme.text)
            Spacer()
            if let trailing { Text(trailing).mFont(12).foregroundStyle(onDark ? Color.white.opacity(0.7) : Theme.text2) }
        }
    }
}

struct IconCircle: View {
    let system: String
    var label: String
    var body: some View {
        Image(systemName: system).font(.system(size: 19, weight: .light))
            .frame(width: 48, height: 48)
            .exactGlassCircle()
            .foregroundStyle(Theme.cyan)
            .accessibilityLabel(label)
    }
}

/// Rain progress: three steps joined by a line (like a delivery tracker).
struct Steps: View {
    /// How many steps are done (0…3).
    let done: Int
    let labels: [(String, String)]
    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 0) {
                ForEach(0..<3, id: \.self) { i in
                    Circle().fill(i < done ? Theme.hero : Theme.empty).frame(width: 16, height: 16)
                        .overlay(Circle().stroke(i == done - 1 ? Theme.rainSoft : .clear, lineWidth: 4).padding(-4))
                    if i < 2 { Rectangle().fill(i < done - 1 ? Theme.hero : Theme.empty).frame(height: 3) }
                }
            }
            HStack(alignment: .top) {
                ForEach(0..<3, id: \.self) { i in
                    VStack(alignment: i == 0 ? .leading : i == 1 ? .center : .trailing, spacing: 2) {
                        Text(labels[i].0).mFont(11).foregroundStyle(Theme.text2)
                        Text(labels[i].1).mFont(12, .medium).foregroundStyle(Theme.text)
                    }
                    .frame(maxWidth: .infinity, alignment: i == 0 ? .leading : i == 1 ? .center : .trailing)
                }
            }
        }
    }
}

/// Floating bottom bar: the active tab is an accent pill with its name.
struct TabBar: View {
    @Binding var tab: Int
    static let items: [(String, String)] = [("الآن", "sun.max"), ("الخريطة", "map"), ("المطر", "cloud.rain"), ("مدني", "mappin.and.ellipse")]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Self.items.indices, id: \.self) { i in
                Button { withAnimation(.snappy(duration: 0.25)) { tab = i } } label: {
                    HStack(spacing: 6) {
                        Image(systemName: Self.items[i].1).mFont(17, .medium)
                        if tab == i { Text(Self.items[i].0).mFont(13, .semibold) }
                    }
                    .padding(.horizontal, tab == i ? 16 : 0)
                    .frame(minWidth: 46, minHeight: 46)
                    .foregroundStyle(tab == i ? .white : Theme.text2)
                    .background(tab == i ? Theme.accent : .clear, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Self.items[i].0)
                .accessibilityAddTraits(tab == i ? .isSelected : [])
            }
        }
        .padding(6)
        // 3.5: solid enough that the cards passing under it do not mix with the icons.
        .background(Theme.dyn(0xFFFFFF, 0x0D1B33).opacity(0.90), in: Capsule())
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().stroke(Theme.dyn(0xC9B79C, 0xFFFFFF).opacity(0.22), lineWidth: 1))
        .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
        .padding(.bottom, 6)
    }
}
