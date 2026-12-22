import SwiftUI
import Charts

/// 3.3: rain bars and wind/gust lines for the next 24 hours.
struct RainWindCard: View {
    let f: Forecast

    var body: some View {
        let now = Date()
        let hs = Array(f.hours.filter { $0.time >= now.addingTimeInterval(-1800) }.prefix(24))
        let wet = hs.contains { $0.precip >= 0.1 }
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("المطر والرياح").mFont(15, .semibold).foregroundStyle(.white)
                Spacer()
                Text("٢٤ ساعة").mFont(12).foregroundStyle(.white.opacity(0.7))
            }
            if wet {
                Text("المطر (مم)").mFont(11).foregroundStyle(.white.opacity(0.7))
                Chart(hs) { h in
                    BarMark(x: .value("الساعة", h.time, unit: .hour), y: .value("مم", h.precip))
                        .foregroundStyle(Theme.cyan.gradient)
                }
                .chartXAxis { AxisMarks(values: .stride(by: .hour, count: 6)) { _ in AxisValueLabel(format: .dateTime.hour()) } }
                .chartYAxis { AxisMarks(position: .leading) }
                .frame(height: 90)
                .environment(\.layoutDirection, .leftToRight).environment(\.timeZone, Zone.place)
                .accessibilityLabel("المطر خلال ٢٤ ساعة، المجموع \(String(format: "%.1f", hs.reduce(0) { $0 + $1.precip })) مم")
            } else {
                Text("لا مطر متوقع خلال ٢٤ ساعة.").mFont(13).foregroundStyle(.white.opacity(0.8))
            }
            HStack(spacing: 14) {
                legend(Theme.gold, "الرياح")
                legend(Theme.red.opacity(0.85), "الهبات")
                Spacer()
                Text("كم/س").mFont(11).foregroundStyle(.white.opacity(0.7))
            }
            Chart {
                ForEach(hs) { h in
                    LineMark(x: .value("الساعة", h.time, unit: .hour), y: .value("كم/س", h.wind), series: .value("نوع", "الرياح"))
                        .foregroundStyle(Theme.gold).interpolationMethod(.catmullRom)
                    LineMark(x: .value("الساعة", h.time, unit: .hour), y: .value("كم/س", h.gust), series: .value("نوع", "الهبات"))
                        .foregroundStyle(Theme.red.opacity(0.85)).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3])).interpolationMethod(.catmullRom)
                }
            }
            .chartXAxis { AxisMarks(values: .stride(by: .hour, count: 6)) { _ in AxisValueLabel(format: .dateTime.hour()) } }
            .chartYAxis { AxisMarks(position: .leading) }
            .frame(height: 90)
            .environment(\.layoutDirection, .leftToRight).environment(\.timeZone, Zone.place)
            .accessibilityLabel("الرياح حتى \(Int((hs.map(\.wind).max() ?? 0).rounded())) والهبات حتى \(Int((hs.map(\.gust).max() ?? 0).rounded())) كم/س")
        }
        .darkCard()
    }

    private func legend(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 5) {
            Capsule().fill(c).frame(width: 14, height: 3)
            Text(t).mFont(11).foregroundStyle(.white.opacity(0.8))
        }
    }
}

/// 3.3: first-run interests; the cards of the ones left off are hidden (all can be shown again in Settings).
struct InterestsSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var picked = Set(MuznCore.interestCards.map(\.key))

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(MuznCore.interestCards, id: \.key) { i in
                        Toggle(i.name, isOn: Binding(get: { picked.contains(i.key) }, set: { if $0 { picked.insert(i.key) } else { picked.remove(i.key) } }))
                    }
                } header: { Text("ماذا يهمك؟") } footer: {
                    Text("نعرض في «الآن» بطاقات ما تختاره فقط. الأساسيات تظهر دائماً، وتقدر تغيّر هذا لاحقاً من الإعدادات.")
                }
            }
            .navigationTitle("أهلاً بك في مُزن")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("تخطي") { store.settings.onboarded = true; dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("ابدأ") {
                        var s = store.settings
                        for k in MuznCore.hiddenForInterests(picked) where !s.hiddenCards.contains(k) { s.hiddenCards.append(k) }
                        s.onboarded = true
                        store.settings = s
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.large])
        .interactiveDismissDisabled()
    }
}
