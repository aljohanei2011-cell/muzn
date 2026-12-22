import SwiftUI

/// "مدني": saved places with their temperature now and the next day's curve; search to add more.
struct CitiesView: View {
    @EnvironmentObject var store: Store
    @Binding var tab: Int
    @State private var query = ""
    @State private var results: [Place] = []
    @State private var filter = 0

    @State private var showSettings = false
    @FocusState private var searching: Bool

    var body: some View {
        VStack(spacing: 14) {
            header
            searchField
            list
        }
        .background(SkyBackground())
        .task(id: query) {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            results = await Services.search(query)
        }
        .task {
            // Again if the service was busy.
            for _ in 0..<4 {
                await store.refreshBriefs()
                if !store.briefs.isEmpty { return }
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                if Task.isCancelled { return }
            }
        }
        .sheet(isPresented: $showSettings) { SettingsView().environmentObject(store) }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text("مدني").mFont(30, .bold).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            Spacer()
            Button { store.locate(asked: true) } label: { IconCircle(system: "location", label: store.gps == nil ? "استخدم موقعي الحالي" : "تحديث موقعي") }.buttonStyle(.plain)
            Button { showSettings = true } label: { IconCircle(system: "gearshape", label: "الإعدادات") }.buttonStyle(.plain)
        }
        .padding(.horizontal, 20).padding(.top, 8)
    }

    /// 3.5: always at the top (iOS 26 puts the system one under the tab bar).
    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").mFont(16).foregroundStyle(Theme.text2)
            TextField("", text: $query, prompt: Text("ابحث عن مدينة أو حي").foregroundStyle(Theme.text2))
                .mFont(16).foregroundStyle(Theme.text).focused($searching).submitLabel(.search).autocorrectionDisabled()
                .accessibilityLabel("ابحث عن مدينة أو حي")
            if !query.isEmpty {
                Button { query = ""; searching = false } label: {
                    Image(systemName: "xmark.circle.fill").mFont(16).foregroundStyle(Theme.text2).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("مسح")
            }
        }
        .padding(.leading, 16).padding(.trailing, query.isEmpty ? 16 : 4).frame(minHeight: 48)
        .exactGlass(radius: 24)
        .contentShape(Rectangle()).onTapGesture { searching = true }
        .padding(.horizontal, 20)
    }

    private var list: some View {
        List {
            if !query.isEmpty {
                Section("نتائج البحث") {
                    ForEach(results) { p in
                        Button { store.add(p); query = ""; searching = false; tab = 0 } label: {
                            HStack {
                                Image(systemName: "plus.circle.fill").foregroundStyle(Theme.tint)
                                Text(p.name).foregroundStyle(Theme.text)
                            }
                        }
                    }
                    if results.isEmpty { Text("لا نتائج بعد. اكتب اسم مدينة أو حي.").foregroundStyle(Theme.text2) }
                }
                .listRowBackground(Theme.card)
            } else {
                if store.allPlaces.count >= 4 {
                    Section {
                        Segmented(items: ["الكل", "فيها مطر", "الأحرّ", "الأبرد"], selection: $filter)
                            .frame(maxWidth: .infinity)
                            .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                    }
                }
                Section {
                    ForEach(shown) { p in row(p) }
                        .onDelete { idx in idx.map { shown[$0] }.filter { !$0.isGPS }.forEach(store.remove) }
                        .onMove { from, to in if filter == 0 && store.gps == nil { store.move(from: from, to: to) } }
                    if shown.isEmpty { Text("لا مطر متوقع في مدنك خلال ٦ ساعات.").foregroundStyle(Theme.text2).listRowBackground(Theme.card) }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .contentMargins(.top, 4, for: .scrollContent)
        .scrollDismissesKeyboard(.immediately)
        .refreshable { await store.refreshBriefs() }
        .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 70) }
    }

    /// An official warning in force there.
    private func warned(_ p: Place) -> Bool { store.allWarnings.contains { $0.expires > Date() && $0.covers(lat: p.lat, lon: p.lon) } }

    private var shown: [Place] {
        let all = store.allPlaces
        switch all.count >= 4 ? filter : 0 {
        case 1: return all.filter { store.briefs[$0.id]?.rainSoon == true }
        case 2: return all.sorted { (store.briefs[$0.id]?.temp ?? -99) > (store.briefs[$1.id]?.temp ?? -99) }
        case 3: return all.sorted { (store.briefs[$0.id]?.temp ?? 99) < (store.briefs[$1.id]?.temp ?? 99) }
        default: return all
        }
    }

    private func row(_ p: Place) -> some View {
        let b = store.briefs[p.id], chosen = p.id == store.selected.id
        return Button { store.select(p); tab = 0 } label: {
            HStack(spacing: 12) {
                WxGlyph(code: b?.code ?? 3, day: b?.isDay ?? true, size: 30)
                    .frame(width: 42, height: 42).background(Theme.card2, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        if p.isGPS { Image(systemName: "location.fill").mFont(10) }
                        Text(p.name).mFont(15, .semibold).lineLimit(1)
                        if chosen { Image(systemName: "checkmark").mFont(11, .bold).foregroundStyle(Theme.cyan).accessibilityLabel("المختارة") }
                        if warned(p) { Image(systemName: "exclamationmark.triangle.fill").mFont(12).foregroundStyle(Theme.amber).accessibilityLabel("عليها إنذار رسمي") }
                    }
                    .foregroundStyle(Theme.text)
                    Text(sub(b)).mFont(12).foregroundStyle(b?.rainSoon == true ? Theme.rainDeep : Theme.text2).lineLimit(1)
                }
                Spacer(minLength: 6)
                if let b, b.next.count > 2 { Sparkline(values: b.next, color: Theme.cyan).frame(width: 52, height: 22) }
                VStack(alignment: .trailing, spacing: 2) {
                    Text(b.map { Fmt.t($0.temp) } ?? "—").mFont(18, .semibold).foregroundStyle(Theme.text)
                    if let b, let y = b.yMax { Text(diff(b.tMax - y)).mFont(11).foregroundStyle(b.tMax >= y ? Theme.orange : Theme.rainDeep) }
                }
                .frame(minWidth: 52, alignment: .trailing)
            }
            .padding(.vertical, 4)
        }
        .listRowBackground(ZStack {
            Theme.card
            if chosen { RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.cyan.opacity(0.7), lineWidth: 1.5).padding(4) }
        })
    }

    private func sub(_ b: Services.Brief?) -> String {
        guard let b else { return "…" }
        return (b.rainSoon ? "مطر خلال ٦ ساعات · " : "") + "العظمى \(Fmt.t(b.tMax)) · الصغرى \(Fmt.t(b.tMin))"
    }

    private func diff(_ d: Double) -> String {
        let n = Int(abs(d).rounded())
        return n == 0 ? "كأمس" : (d > 0 ? "↑ \(n)° عن أمس" : "↓ \(n)° عن أمس")
    }
}
