import SwiftUI

/// "المطر": the next six hours in 15-minute steps (or the next day's chances), the spell's path, and details.
struct RainView: View {
    @EnvironmentObject var store: Store
    @State private var mode = 0

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                HStack {
                    Text("تتبّع المطر").font(.system(size: 26, weight: .semibold)).foregroundStyle(Theme.text)
                    Spacer()
                    Text(store.selected.name).font(.system(size: 13)).foregroundStyle(Theme.text2).lineLimit(1)
                }
                if let f = store.forecast {
                    chartCard(f)
                    pathCard(f)
                    details(f)
                    pastCard
                    alertButton
                } else {
                    ProgressView().padding(.top, 120)
                }
            }
            .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 100)
        }
        .scrollIndicators(.hidden)
        .refreshable { await store.refresh(force: true) }
        .background(Theme.bg)
    }

    private func quarters(_ f: Forecast) -> [(Date, Double)] {
        let now = Date()
        let q = f.quarters.filter { $0.time >= now.addingTimeInterval(-450) }.prefix(24).map { ($0.time, $0.precip * 4) }
        if q.count >= 8 { return Array(q) }
        return f.futureHours.prefix(6).map { ($0.time, $0.precip) }
    }

    private func chartCard(_ f: Forecast) -> some View {
        let q = quarters(f)
        let probs = Array(f.futureHours.prefix(24))
        let values = mode == 0 ? q.map(\.1) : probs.map(\.prob)
        let peak = values.indices.max { values[$0] < values[$1] }
        let total = q.reduce(0.0) { $0 + $1.1 / 4 }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(mode == 0 ? "المطر في الساعات الست القادمة" : "احتمال المطر خلال ٢٤ ساعة").font(.system(size: 12)).foregroundStyle(Theme.text2)
                    Text(mode == 0 ? String(format: "%.1f مم", total) : "\(Int(values.max() ?? 0))%")
                        .font(.system(size: 28, weight: .semibold)).foregroundStyle(Theme.text)
                    if let p = peak, (values[p]) > 0.05 {
                        let t = mode == 0 ? q[p].0 : probs[p].time
                        Text((mode == 0 ? "أغزر لحظة " : "أعلى احتمال ") + Fmt.clock(t)).font(.system(size: 12)).foregroundStyle(Theme.rainDeep)
                    }
                }
                Spacer()
                Segmented(items: ["الكمية", "الاحتمال"], selection: $mode)
            }
            Bars(values: values, maxValue: mode == 0 ? max(4, values.max() ?? 0) : 100, highlight: (peak.map { values[$0] > 0.05 } ?? false) ? peak : nil)
                .frame(height: 140)
            HStack {
                Text("الآن")
                Spacer()
                Text(mode == 0 ? "+٣ س" : "+١٢ س")
                Spacer()
                Text(mode == 0 ? "+٦ س" : "+٢٤ س")
            }
            .font(.system(size: 11)).foregroundStyle(Theme.text2)
            .environment(\.layoutDirection, .leftToRight)
        }
        .card(padding: 16)
    }

    private struct Step { let title: String; let time: String; let detail: String; let done: Bool }

    private func steps(_ f: Forecast) -> [Step] {
        guard let s = Read.spell(f) else {
            let nextWet = f.futureHours.first { $0.precip >= 0.2 && $0.prob >= 30 }
            return [Step(title: "لا مطر في الساعات الست القادمة", time: "الآن", detail: "السماء " + Fmt.condition(f.current.code), done: true),
                    Step(title: nextWet == nil ? "لا مطر متوقع في الأيام القادمة" : "أقرب فرصة مطر", time: nextWet.map { Fmt.weekday($0.time) + " " + Fmt.hour($0.time) } ?? "—",
                         detail: nextWet.map { "احتمال \(Int($0.prob))%" } ?? "", done: false)]
        }
        let start = Date().addingTimeInterval(Double(s.startMin) * 60)
        let raining = s.startMin <= 5
        var out = [Step(title: raining ? "يمطر الآن" : "جاف الآن", time: "الآن", detail: Fmt.condition(f.current.code), done: true),
                   Step(title: raining ? "بدأ المطر" : "يبدأ المطر", time: raining ? "بدأ" : "~ " + Fmt.clock(start), detail: WxCore.rainKind(s.peakMMh, ar: true) + String(format: "، حتى %.1f مم/س", s.peakMMh), done: raining)]
        if let d = s.durationMin {
            out.append(Step(title: "يتوقف", time: "~ " + Fmt.clock(start.addingTimeInterval(Double(d) * 60)), detail: "بعد " + WxCore.span(d, ar: true), done: false))
        } else {
            out.append(Step(title: "مستمر", time: "+٦ س", detail: "يستمر بعد نهاية الساعات الست", done: false))
        }
        return out
    }

    private func pathCard(_ f: Forecast) -> some View {
        let st = steps(f)
        return VStack(alignment: .leading, spacing: 0) {
            CardTitle(title: "مسار المطر").padding(.bottom, 10)
            ForEach(st.indices, id: \.self) { i in
                HStack(alignment: .top, spacing: 12) {
                    VStack(spacing: 0) {
                        Circle().fill(st[i].done ? Theme.hero : Theme.empty).frame(width: 22, height: 22)
                            .overlay { if st[i].done { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white) } }
                        if i < st.count - 1 { Rectangle().fill(st[i].done && st[i + 1].done ? Theme.hero : Theme.empty).frame(width: 2).frame(minHeight: 22) }
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(st[i].title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text)
                            Spacer()
                            Text(st[i].time).font(.system(size: 12)).foregroundStyle(Theme.text2)
                        }
                        Text(st[i].detail).font(.system(size: 12)).foregroundStyle(Theme.text2)
                    }
                    .padding(.bottom, 12)
                }
            }
        }
        .card(padding: 16)
    }

    private func details(_ f: Forecast) -> some View {
        let next6 = Array(f.futureHours.prefix(6))
        let lightning = next6.map(\.lightning).max() ?? 0
        let gust = next6.map(\.gust).max() ?? f.current.gust
        let hail = next6.contains { $0.code == 96 || $0.code == 99 }
        let past = f.hours.filter { $0.time <= Date() && $0.time > Date().addingTimeInterval(-86_400) }.reduce(0) { $0 + $1.precip }
        let rows: [(String, String, Color)] = [
            ("احتمال البرق", ["لا يوجد", "منخفض", "متوسط", "مرتفع"][lightning], lightning >= 2 ? Theme.orange : Theme.text),
            ("أقوى هبّة", "\(Int(gust.rounded())) كم/س", gust >= 50 ? Theme.orange : Theme.text),
            ("البَرَد", hail ? "محتمل" : "غير متوقع", hail ? Theme.orange : Theme.green),
            ("كم نزل آخر ٢٤ ساعة", String(format: "%.1f مم (تقدير النموذج)", past), Theme.text),
        ]
        return VStack(spacing: 0) {
            ForEach(rows.indices, id: \.self) { i in
                HStack {
                    Text(rows[i].0).foregroundStyle(Theme.text2)
                    Spacer()
                    Text(rows[i].1).fontWeight(.semibold).foregroundStyle(rows[i].2)
                }
                .font(.system(size: 13)).frame(height: 42)
                if i < rows.count - 1 { Divider().overlay(Theme.card2) }
            }
        }
        .card(padding: 16)
    }

    private var alertButton: some View {
        Button {
            Task {
                if await Notify.requestPermission() { store.settings.alerts = true; store.settings.rain = true }
            }
        } label: {
            Label(store.settings.alerts && store.settings.rain ? "تنبيه المطر مفعّل" : "نبّهني عند اقتراب المطر",
                  systemImage: store.settings.alerts && store.settings.rain ? "bell.fill" : "bell")
                .font(.system(size: 15, weight: .medium)).frame(maxWidth: .infinity).frame(height: 52)
                .foregroundStyle(.white).background(Theme.hero, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var pastCard: some View {
        if let d = store.extra.pastDay, let w = store.extra.pastWeek {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(title: "كم نزل من المطر", trailing: "تقدير النموذج")
                HStack(spacing: 8) {
                    pastCell("آخر ٢٤ ساعة", d)
                    pastCell("آخر ٧ أيام", w)
                }
                Text("تقدير من تحليل النموذج لموقعك، وليس قياس محطة.").font(.system(size: 11)).foregroundStyle(Theme.text2)
            }
            .card()
        }
    }

    private func pastCell(_ k: String, _ v: Double) -> some View {
        VStack(spacing: 3) {
            Text(k).font(.system(size: 11)).foregroundStyle(Theme.text2)
            Text(v < 0.1 ? "لا شيء" : String(format: "%.1f مم", v)).font(.system(size: 17, weight: .semibold)).foregroundStyle(v >= 0.1 ? Theme.rainDeep : Theme.text)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 10).background(Theme.card2, in: RoundedRectangle(cornerRadius: 12))
    }
}
