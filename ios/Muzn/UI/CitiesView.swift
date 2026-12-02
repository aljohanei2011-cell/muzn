import SwiftUI

/// "مدني": saved places with their temperature now and the next day's curve; search to add more.
struct CitiesView: View {
    @EnvironmentObject var store: Store
    @Binding var tab: Int
    @State private var query = ""
    @State private var results: [Place] = []
    @State private var filter = 0

    var body: some View {
        NavigationStack {
            List {
                if !query.isEmpty {
                    Section("نتائج البحث") {
                        ForEach(results) { p in
                            Button { store.add(p); query = ""; tab = 0 } label: {
                                HStack {
                                    Image(systemName: "plus.circle.fill").foregroundStyle(Theme.accent)
                                    Text(p.name).foregroundStyle(Theme.text)
                                }
                            }
                        }
                        if results.isEmpty { Text("اكتب اسم مدينة أو حي").foregroundStyle(Theme.text2) }
                    }
                } else {
                    Section {
                        Segmented(items: ["الكل", "فيها مطر", "الأحرّ", "الأبرد"], selection: $filter)
                            .frame(maxWidth: .infinity)
                            .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                    }
                    Section {
                        ForEach(shown) { p in row(p) }
                            .onDelete { idx in idx.map { shown[$0] }.filter { !$0.isGPS }.forEach(store.remove) }
                            .onMove { from, to in if filter == 0 && store.gps == nil { store.move(from: from, to: to) } }
                    }
                    Section {
                        Button { store.locate() } label: { Label("استخدم موقعي الحالي", systemImage: "location") }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .navigationTitle("مدني")
            .searchable(text: $query, prompt: "ابحث عن مدينة أو حي")
            .task(id: query) {
                try? await Task.sleep(nanoseconds: 350_000_000)
                results = await Services.search(query)
            }
            .task { await store.refreshBriefs() }
            .refreshable { await store.refreshBriefs() }
            .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 70) }
        }
    }

    private var shown: [Place] {
        let all = store.allPlaces
        switch filter {
        case 1: return all.filter { store.briefs[$0.id]?.rainSoon == true }
        case 2: return all.sorted { (store.briefs[$0.id]?.temp ?? -99) > (store.briefs[$1.id]?.temp ?? -99) }
        case 3: return all.sorted { (store.briefs[$0.id]?.temp ?? 99) < (store.briefs[$1.id]?.temp ?? 99) }
        default: return all
        }
    }

    private func row(_ p: Place) -> some View {
        let b = store.briefs[p.id]
        return Button { store.select(p); tab = 0 } label: {
            HStack(spacing: 12) {
                WxGlyph(code: b?.code ?? 3, day: b?.isDay ?? true, size: 30)
                    .frame(width: 42, height: 42).background(Theme.card2, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        if p.isGPS { Image(systemName: "location.fill").font(.system(size: 10)) }
                        Text(p.name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    }
                    .foregroundStyle(Theme.text)
                    Text(sub(b)).font(.system(size: 12)).foregroundStyle(b?.rainSoon == true ? Theme.rainDeep : Theme.text2).lineLimit(1)
                }
                Spacer(minLength: 6)
                if let b, b.next.count > 2 { Sparkline(values: b.next, color: b.rainSoon ? Theme.cyan : Theme.accent).frame(width: 52, height: 22) }
                VStack(alignment: .trailing, spacing: 2) {
                    Text(b.map { Fmt.t($0.temp) } ?? "—").font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.text)
                    if let b, let y = b.yMax { Text(diff(b.tMax - y)).font(.system(size: 11)).foregroundStyle(b.tMax >= y ? Theme.orange : Theme.rainDeep) }
                }
                .frame(minWidth: 52, alignment: .trailing)
            }
            .padding(.vertical, 4)
        }
        .listRowBackground(p.id == store.selected.id ? Theme.accentSoft : Theme.card)
    }

    private func sub(_ b: Services.Brief?) -> String {
        guard let b else { return "…" }
        return (b.rainSoon ? "مطر خلال ٦ ساعات · " : "") + "العظمى اليوم \(Fmt.t(b.tMax))"
    }

    private func diff(_ d: Double) -> String {
        let n = Int(abs(d).rounded())
        return n == 0 ? "كأمس" : (d > 0 ? "↑ \(n)° عن أمس" : "↓ \(n)° عن أمس")
    }
}
