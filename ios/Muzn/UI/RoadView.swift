import SwiftUI
import MapKit

/// "طقس الطريق": pick a destination and a start time; the app shows the weather at each stop when you get there.
struct RoadView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var origin: Place?
    @State private var dest: Place?
    @State private var query = ""
    @State private var found: [Place] = []
    @State private var startChoice = 0
    @State private var loading = false
    @State private var failed = false
    @State private var route: Services13.RouteLine?
    @State private var points: [RoadPoint] = []
    @State private var tripStart = Date()
    @State private var searchTask: Task<Void, Never>?
    @State private var tracking = false
    @State private var crossings: [WadiRisk] = []
    @State private var reminded = false

    private var from: Place { origin ?? store.selected }

    private var startDate: Date {
        let now = Date(), cal = Calendar.current
        switch startChoice {
        case 1: return now.addingTimeInterval(3600)
        case 2: return now.addingTimeInterval(3 * 3600)
        case 3:
            let d = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) ?? now
            return cal.date(bySettingHour: 6, minute: 0, second: 0, of: d) ?? d
        default: return now
        }
    }

    private func color(_ level: Int) -> Color {
        [Theme.green, Theme.fixed(0xE8B500), Theme.fixed(0xF08A1F), Theme.red][max(0, min(3, level))]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    pickers
                    if loading { ProgressView().padding(30) }
                    else if failed { Text("تعذّر جلب الطريق أو الطقس. جرّب لاحقاً.").mFont(14).foregroundStyle(Theme.text2).padding(20) }
                    else if !points.isEmpty { result }
                    Text("المسار من OSRM (OpenStreetMap) والطقس من Open-Meteo. التوقيت تقديري بسرعة الطريق المعتادة.")
                        .mFont(11).foregroundStyle(Theme.text2)
                }
                .padding(16)
            }
            .background(NightBackground())
            .navigationTitle("طقس الطريق")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("تم") { dismiss() } } }
        }
    }

    // MARK: Inputs

    private var pickers: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("من").mFont(12).foregroundStyle(Theme.text2)
                Spacer()
                Menu {
                    ForEach(store.allPlaces) { p in Button(p.name) { origin = p } }
                } label: {
                    Label(from.name, systemImage: "mappin").mFont(14, .medium).lineLimit(1)
                }
            }
            Divider().overlay(Theme.card2)
            Text("إلى").mFont(12).foregroundStyle(Theme.text2)
            if let d = dest {
                HStack {
                    Label(d.name, systemImage: "flag.checkered").mFont(14, .semibold).foregroundStyle(Theme.text).lineLimit(1)
                    Spacer()
                    Button { dest = nil; points = []; route = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.text2) }.buttonStyle(.plain)
                }
            } else {
                TextField("ابحث عن مدينة أو مكان", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: query) { _, q in
                        searchTask?.cancel()
                        searchTask = Task {
                            try? await Task.sleep(nanoseconds: 350_000_000)
                            guard !Task.isCancelled else { return }
                            let r = await Services.search(q)
                            if !Task.isCancelled { found = r }
                        }
                    }
                ForEach(found.prefix(5)) { p in
                    Button { dest = p; found = []; query = "" } label: {
                        Text(p.name).mFont(13).foregroundStyle(Theme.text).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                }
                if found.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(store.allPlaces.filter { $0.id != from.id }) { p in
                                Button { dest = p } label: { Chip(text: p.name, fg: Theme.accentText, bg: Theme.accentSoft) }.buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            Divider().overlay(Theme.card2)
            Text("وقت الانطلاق").mFont(12).foregroundStyle(Theme.text2)
            Segmented(items: ["الآن", "بعد ساعة", "بعد ٣ ساعات", "غداً ٦ ص"], selection: $startChoice)
            Button { go() } label: {
                Text("اعرض طقس الطريق").mFont(15, .semibold).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 12).background(dest == nil ? Theme.text2 : Theme.accent, in: Capsule())
            }
            .buttonStyle(.plain).disabled(dest == nil || loading)
        }
        .card(padding: 16)
    }

    private func go() {
        guard let d = dest else { return }
        let o = from, start = startDate
        loading = true; failed = false; points = []; route = nil; tripStart = start; tracking = false; crossings = []; reminded = false
        Task { @MainActor in
            let r = await Services13.route(from: o, to: d)
            var pts: [RoadPoint]? = nil
            if let r { pts = await Services13.roadWeather(r, start: start) }
            route = r
            points = pts ?? []
            failed = pts == nil
            loading = false
            if let r { crossings = await Services12.routeWadis(r.line) }
        }
    }

    // MARK: Wadis on the route (2.1)

    private var wadiCard: some View {
        let risky = crossings.filter { $0.level > 0 }
        let colors = [Theme.empty, Theme.fixed(0xE8B500), Theme.fixed(0xF08A1F), Theme.red]
        let names = ["لا جريان متوقع", "جريان محتمل", "جريان متوقع", "سيول خطرة"]
        return VStack(alignment: .leading, spacing: 8) {
            CardTitle(title: "الأودية على المسار", trailing: "\(crossings.count) وادٍ")
            if risky.isEmpty {
                Text("يعبر المسار \(crossings.count) من الأودية، ولا جريان متوقع فيها خلال ٢٤ ساعة.").mFont(13).foregroundStyle(Theme.text2)
            } else {
                ForEach(risky, id: \.self) { w in
                    HStack(spacing: 10) {
                        Circle().fill(colors[min(3, w.level)]).frame(width: 10, height: 10)
                        Text(w.name).mFont(13, .medium).foregroundStyle(Theme.text).lineLimit(1)
                        Spacer()
                        Text("الكيلو \(Int(w.km.rounded())) · \(names[min(3, w.level)])").mFont(12).foregroundStyle(Theme.text2)
                    }
                    .accessibilityElement(children: .combine)
                }
                Text("لا تعبر الأودية أثناء الجريان، وابحث عن طريق بديل.").mFont(11).foregroundStyle(Theme.text2)
            }
        }
        .card(border: risky.contains { $0.level >= 2 } ? Theme.red.opacity(0.6) : nil)
    }

    // MARK: Result

    private var result: some View {
        let summary = MuznCore.routeSummary(levels: points.map(\.level), reasons: points.map(\.reasons), kms: points.map(\.km),
                                            etaSec: points.map { $0.eta.timeIntervalSince(tripStart) })
        return VStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                if let r = route {
                    Text("\(Int(r.km.rounded())) كم · نحو \(durationText(r.seconds))").mFont(12).foregroundStyle(Theme.heroText2)
                }
                Text(summary).mFont(16, .semibold).foregroundStyle(.white)
            }
            .padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.hero, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            if !crossings.isEmpty { wadiCard }
            map
            if tripStart.timeIntervalSinceNow < 30 * 60, let d = dest {
                Button { WxLive.startTrip(to: d.name, points: points); tracking = true } label: {
                    Label(tracking ? "الرحلة على شاشة القفل" : "تتبّع الرحلة على شاشة القفل", systemImage: tracking ? "checkmark.circle.fill" : "car.fill")
                        .mFont(15, .semibold).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 12).background(Theme.accent, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            if tripStart.timeIntervalSinceNow > 30 * 60, let d = dest {
                Button {
                    let arrive = tripStart.addingTimeInterval(route?.seconds ?? 0)
                    Appointments.add(Appointment(id: UUID().uuidString, title: "رحلة إلى " + d.name, placeName: d.name, lat: d.lat, lon: d.lon, date: arrive, lastLevel: nil))
                    reminded = true
                } label: {
                    Label(reminded ? "أُضيفت إلى «موعدي»، وسينبهك مُزن إن ساء طقس الوجهة" : "نبّهني بطقس الوجهة عند الوصول",
                          systemImage: reminded ? "checkmark.circle.fill" : "bell.badge")
                        .mFont(14, .semibold).foregroundStyle(.white).multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity).padding(.vertical, 12).padding(.horizontal, 10).background(Theme.accent, in: Capsule())
                }
                .buttonStyle(.plain).disabled(reminded)
            }
            VStack(spacing: 0) {
                ForEach(points) { p in
                    HStack(spacing: 10) {
                        Circle().fill(color(p.level)).frame(width: 12, height: 12)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(p.km < 1 ? "الانطلاق" : "الكيلو \(Int(p.km.rounded()))").mFont(13, .semibold).foregroundStyle(Theme.text)
                            Text(p.reasons.isEmpty ? "لا تقلبات متوقعة" : p.reasons.joined(separator: " · ")).mFont(11)
                                .foregroundStyle(p.level >= 2 ? color(p.level) : Theme.text2)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(Fmt.dev.clock(p.eta)).mFont(13).foregroundStyle(Theme.text)
                            Text(Fmt.t(p.temp)).mFont(11).foregroundStyle(Theme.text2)
                        }
                    }
                    .frame(height: 46)
                    Divider().overlay(Theme.card2)
                }
            }
            .card(padding: 16)
        }
    }

    private func durationText(_ s: Double) -> String {
        let h = Int(s / 3600), m = Int(s.truncatingRemainder(dividingBy: 3600) / 60)
        return h == 0 ? "\(m) دقيقة" : "\(h) ساعة و\(m) دقيقة"
    }

    private var map: some View {
        let coords = points.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
        return Map(initialPosition: .automatic) {
            if let r = route {
                MapPolyline(coordinates: r.line.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }).stroke(Color.gray.opacity(0.5), lineWidth: 8)
            }
            ForEach(0..<max(0, points.count - 1), id: \.self) { i in
                MapPolyline(coordinates: [coords[i], coords[i + 1]]).stroke(color(max(points[i].level, points[i + 1].level)), lineWidth: 4)
            }
            ForEach(points) { p in
                Annotation("", coordinate: CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon)) {
                    Circle().fill(color(p.level)).frame(width: 14, height: 14).overlay(Circle().stroke(Color.white, lineWidth: 2))
                }
            }
        }
        .frame(height: 230)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .environment(\.layoutDirection, .leftToRight)
    }
}
