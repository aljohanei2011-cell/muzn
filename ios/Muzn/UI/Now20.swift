import SwiftUI

/// Muzn 2.0 cards: prayer times, activities, garden, solar, moon.
enum Day20 {
    /// Today's prayer times (Umm al-Qura; Isha +120 min in Ramadan).
    static func prayers(lat: Double, lon: Double, now: Date = Date()) -> [Date] {
        let cal = Calendar.current
        let c = cal.dateComponents([.year, .month, .day], from: now)
        let ramadan = Calendar(identifier: .islamicUmmAlQura).component(.month, from: now) == 9
        let tz = Double(TimeZone.current.secondsFromGMT(for: now)) / 3600
        let start = cal.startOfDay(for: now)
        return Muzn20.prayerTimes(year: c.year ?? 2026, month: c.month ?? 1, day: c.day ?? 1, lat: lat, lon: lon, tz: tz, ramadan: ramadan)
            .map { start.addingTimeInterval(Double($0) * 60) }
    }

    static func moonNow(_ now: Date = Date()) -> (phase: Double, lit: Double) {
        Muzn20.moon(jd: now.timeIntervalSince1970 / 86400 + 2440587.5)
    }

    static func levelColor(_ goodness: Int) -> Color {
        switch goodness { case 3: return Theme.green; case 2: return Theme.fixed(0x9BC53D); case 1: return Theme.orange; default: return Theme.red }
    }
}

struct PrayerCard: View {
    @EnvironmentObject var store: Store
    let f: Forecast
    var body: some View {
        let p = store.selected, now = Date()
        let times = Day20.prayers(lat: p.lat, lon: p.lon, now: now)
        let next = times.firstIndex { $0 > now }
        VStack(alignment: .leading, spacing: 4) {
            CardTitle(title: "مواقيت الصلاة",
                      trailing: next.map { "\(Muzn20.prayerNames[$0]) بعد \(WxCore.span(Int(times[$0].timeIntervalSince(now) / 60), ar: true))" })
            ForEach(times.indices, id: \.self) { i in
                let t = times[i], isNext = i == next
                let h = f.hours.min { abs($0.time.timeIntervalSince(t)) < abs($1.time.timeIntervalSince(t)) }
                HStack(spacing: 6) {
                    Text(Muzn20.prayerNames[i]).font(.system(size: 14, weight: isNext ? .semibold : .regular))
                        .foregroundStyle(isNext ? Theme.accentText : Theme.text)
                    Spacer()
                    if let h {
                        WxGlyph(code: h.code, day: h.isDay, size: 18)
                        Text(Fmt.t(h.temp)).font(.system(size: 13)).foregroundStyle(Theme.text2).padding(.trailing, 10)
                    }
                    Text(Fmt.clock(t)).font(.system(size: 14, weight: .medium)).foregroundStyle(isNext ? Theme.accentText : Theme.text)
                }
                .padding(.horizontal, 8).frame(minHeight: 36)
                .background(isNext ? Theme.accentSoft : .clear, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(Muzn20.prayerNames[i]) \(Fmt.clock(t))" + (h.map { "، \(Fmt.t($0.temp))" } ?? ""))
            }
            Text("تقويم أم القرى، محسوبة على جهازك لموقع \(p.name).").font(.system(size: 11)).foregroundStyle(Theme.text2)
        }
        .card()
    }
}

struct ActivitiesCard: View {
    @EnvironmentObject var store: Store
    let f: Forecast
    var body: some View {
        let e = store.extra, now = Date().addingTimeInterval(-3600)
        let hs = f.hours.filter { $0.time >= now }.prefix(48).map {
            Muzn20.ActHour(hour: Calendar.current.component(.hour, from: $0.time), temp: $0.temp, rh: $0.humidity, precip: $0.precip, prob: $0.prob,
                           wind: $0.wind, gust: $0.gust, code: $0.code, dust: e.dust(at: $0.time), isDay: $0.isDay)
        }
        let acts = Muzn20.activities(Array(hs), moonLit: Day20.moonNow().lit)
        let w = Muzn20.wbgt(temp: f.current.temp, rh: f.current.humidity)
        if !acts.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                CardTitle(title: "الأنشطة", trailing: "الإجهاد الحراري \(Int(w.rounded()))° · \(Muzn20.wbgtNames[Muzn20.wbgtLevel(w)])")
                ForEach(acts, id: \.key) { a in
                    HStack(spacing: 10) {
                        Circle().fill(Day20.levelColor(a.level)).frame(width: 10, height: 10)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(a.name).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.text)
                            Text(a.reason).font(.system(size: 12)).foregroundStyle(Theme.text2)
                        }
                        Spacer()
                        Text(Muzn20.levelNames[a.level]).font(.system(size: 13, weight: .semibold)).foregroundStyle(Day20.levelColor(a.level))
                    }
                    .frame(minHeight: 44)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(a.name): \(Muzn20.levelNames[a.level])، \(a.reason)")
                }
                Text("الإجهاد الحراري (WBGT) تقدير في الظل من الحرارة والرطوبة، وهو أدق من «المحسوسة» للرياضة والعمل في الخارج.")
                    .font(.system(size: 11)).foregroundStyle(Theme.text2)
            }
            .card()
        }
    }
}

/// Today's evaporation and topsoil moisture, fetched once an hour per place; a failure hides the card.
@MainActor
final class GardenData: ObservableObject {
    static let shared = GardenData()
    @Published var byPlace: [String: (at: Date, et0: Double, soil: Double?)] = [:]

    func load(_ p: Place) async {
        if let c = byPlace[p.id], Date().timeIntervalSince(c.at) < 3600 { return }
        var q = API.ll(p.lat, p.lon)
        q["hourly"] = "et0_fao_evapotranspiration,soil_moisture_0_to_1cm"; q["forecast_days"] = "1"
        guard let o = try? await API.json(API.url("https://api.open-meteo.com/v1/forecast", q)), let h = o["hourly"] as? [String: Any] else { return }
        let et0 = API.nums(h["et0_fao_evapotranspiration"]).compactMap { $0 }.reduce(0, +)
        let soilAll = API.nums(h["soil_moisture_0_to_1cm"])
        let i = min(Calendar.current.component(.hour, from: Date()), max(0, soilAll.count - 1))
        byPlace[p.id] = (Date(), et0, soilAll.isEmpty ? nil : soilAll[i])
    }
}

struct GardenCard: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var data = GardenData.shared
    let f: Forecast
    var body: some View {
        let p = store.selected
        Group {
            if let g = data.byPlace[p.id] {
                let rain48 = f.hours.filter { $0.time >= Date() }.prefix(48).reduce(0) { $0 + $1.precip }
                InfoLineCard(icon: "leaf", title: "الحديقة",
                             text: Muzn20.garden(rain48: rain48, et0: g.et0, soil: g.soil) + (g.soil.map { " · رطوبة التربة \(Int(($0 * 100).rounded()))٪" } ?? ""))
            }
        }
        .task(id: p.id) { await data.load(p) }
    }
}

struct SolarCard: View {
    @EnvironmentObject var store: Store
    let f: Forecast
    var body: some View {
        let kwp = store.settings.solarKWp
        if kwp > 0 {
            let cal = Calendar.current, today = cal.startOfDay(for: Date())
            let days = (0..<3).map { d in f.hours.filter { cal.isDate($0.time, inSameDayAs: today.addingTimeInterval(Double(d) * 86400)) }.compactMap(\.sw) }
            VStack(alignment: .leading, spacing: 8) {
                CardTitle(title: "الطاقة الشمسية", trailing: "نظام \(String(format: "%g", kwp)) ك.و")
                HStack(spacing: 8) {
                    ForEach(0..<3, id: \.self) { i in
                        if !days[i].isEmpty {
                            StatCell(k: ["اليوم", "غداً", "بعد غد"][i], v: String(format: "%.1f", Muzn20.solarKWh(days[i], kWp: kwp)), sub: "ك.و.س")
                        }
                    }
                }
                Text("تقدير من الإشعاع المتوقع بكفاءة ٨٠٪. الغبار على الألواح يقلل الإنتاج.").font(.system(size: 11)).foregroundStyle(Theme.text2)
            }
            .card()
        }
    }
}

struct MoonCard: View {
    @EnvironmentObject var store: Store
    var body: some View {
        let m = Day20.moonNow(), p = store.selected
        let t = Day20.prayers(lat: p.lat, lon: p.lon)
        VStack(alignment: .leading, spacing: 8) {
            CardTitle(title: "القمر والشمس", trailing: Muzn20.moonName(m.phase))
            HStack(spacing: 8) {
                StatCell(k: "الإضاءة", v: "\(Int((m.lit * 100).rounded()))٪", sub: Muzn20.moonName(m.phase))
                StatCell(k: "الشروق", v: Fmt.clock(t[1]), sub: "")
                StatCell(k: "الغروب", v: Fmt.clock(t[4]), sub: "")
                StatCell(k: "طول النهار", v: WxCore.span(Int(t[4].timeIntervalSince(t[1]) / 60), ar: true), sub: "")
            }
        }
        .card()
    }
}

struct StatCell: View {
    let k: String
    let v: String
    let sub: String
    var body: some View {
        VStack(spacing: 2) {
            Text(k).font(.system(size: 11)).foregroundStyle(Theme.text2)
            Text(v).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.7)
            if !sub.isEmpty { Text(sub).font(.system(size: 10)).foregroundStyle(Theme.text2).lineLimit(1) }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8).padding(.horizontal, 4)
        .background(Theme.card2, in: RoundedRectangle(cornerRadius: 12))
    }
}


/// Advanced Camp & Stargazing Night Planner + Allergy Advisory + Rain Memory Log (Muzn 2.3)
struct CampAndHealthCard: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var logStore = FieldAndLogStore.shared
    let f: Forecast

    var body: some View {
        let dustLvl = store.extra.dust(at: Date())
        let pm10Est = Double(dustLvl) * 85.0
        let pm25Est = Double(dustLvl) * 28.0
        let allergy = MuznCore.allergyAdvisory(pm25: pm25Est, pm10: pm10Est, dustLevel: dustLvl)
        let nightHours = f.futureHours.prefix(18).filter { !$0.isDay }
        let dawnMin = nightHours.map(\.temp).min() ?? f.current.temp
        let nightWindDir = nightHours.first.map { Fmt.dir($0.windDir) } ?? Fmt.dir(f.current.windDir)
        let dewNote = MuznCore.dewCondensationAlert(minTemp: dawnMin, dewPoint: f.current.dew)

        VStack(alignment: .leading, spacing: 12) {
            CardTitle(title: "مرصد البر والصحة", trailing: "تحديث حي")
            
            // Camp Night Section
            HStack(spacing: 8) {
                StatCell(k: "صغرى الفجر", v: Fmt.t(dawnMin), sub: "المخيم")
                StatCell(k: "رياح الليل", v: nightWindDir, sub: "اتجاه الرواق")
                StatCell(k: "أيام ممطرة", v: "\(max(1, logStore.rainyDaysCount))", sub: String(format: "%.0f مم مسجلة", logStore.totalLoggedMm))
            }
            Text(dewNote)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.cyan)

            Divider().overlay(Theme.card2)

            // Allergy & Ventilation Advisory
            HStack(spacing: 10) {
                Circle()
                    .fill([Theme.green, Theme.amber, Theme.orange, Theme.red][allergy.level])
                    .frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text(allergy.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Text(allergy.advice)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.text2)
                }
            }
        }
        .card()
        .onAppear {
            if let past24 = store.extra.pastDay, past24 >= 0.5 {
                logStore.recordRain(placeId: store.selected.id, placeName: store.selected.name, mm: past24)
            }
        }
    }
}
