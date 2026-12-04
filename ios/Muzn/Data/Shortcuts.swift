import AppIntents
import Foundation

/// Muzn 2.0: ask Siri or Shortcuts "الطقس في مُزن" and hear the temperature, the next rain and today's range.
struct WeatherNowIntent: AppIntent {
    static var title: LocalizedStringResource = "الطقس الآن"
    static var description = IntentDescription("الحرارة والمطر القادم والعظمى والصغرى لمكانك في مُزن.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let ud = UserDefaults.standard
        var places = ud.data(forKey: "places").flatMap { try? JSONDecoder().decode([Place].self, from: $0) } ?? []
        if let g = ud.data(forKey: "gps").flatMap({ try? JSONDecoder().decode(Place.self, from: $0) }) { places.insert(g, at: 0) }
        let sel = ud.string(forKey: "selected")
        let p = places.first { $0.id == sel } ?? places.first ?? Store.riyadh
        var f = try? await API.forecast(lat: p.lat, lon: p.lon, days: 2)
        if f == nil { f = Disk.load("fc_\(p.id).json") }
        guard let f else { return .result(dialog: "تعذّر جلب الطقس الآن.") }
        var s = "في \(p.name) \(Fmt.t(f.current.temp))، \(Fmt.condition(f.current.code))."
        if let sp = Read.spell(f), sp.startMin <= 180 {
            s += sp.startMin <= 5 ? " يمطر الآن." : " يُتوقع مطر بعد \(WxCore.span(sp.startMin, ar: true))."
        }
        if let t = f.today { s += " العظمى \(Fmt.t(t.tMax)) والصغرى \(Fmt.t(t.tMin))." }
        return .result(dialog: IntentDialog(stringLiteral: s))
    }
}


struct CampWeatherIntent: AppIntent {
    static var title: LocalizedStringResource = "هل الجو مناسب للكشتة؟"
    static var description = IntentDescription("تقييم حالة الطقس للكشتة والأنشطة الخارجية في مُزن.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let p = Store.riyadh
        guard let f = try? await API.forecast(lat: p.lat, lon: p.lon, days: 2) else {
            return .result(dialog: "تعذّر فحص حالة الطقس للكشتة الآن.")
        }
        let hs = f.futureHours.prefix(24).map {
            Muzn20.ActHour(hour: Calendar.current.component(.hour, from: $0.time), temp: $0.temp, rh: $0.humidity, precip: $0.precip, prob: $0.prob, wind: $0.wind, gust: $0.gust, code: $0.code, dust: 0, isDay: $0.isDay)
        }
        let acts = Muzn20.activities(Array(hs), moonLit: 0.2)
        if let kashta = acts.first(where: { $0.key == "kashta" }) {
            return .result(dialog: IntentDialog(stringLiteral: "تقييم الكشتة والبر في \(p.name): \(Muzn20.levelNames[kashta.level])، \(kashta.reason)."))
        }
        return .result(dialog: "الأجواء مستقرة ومناسبة للخروج.")
    }
}

struct MuznShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: WeatherNowIntent(),
                    phrases: ["الطقس في \(.applicationName)", "\(.applicationName) الطقس الآن", "Weather in \(.applicationName)"],
                    shortTitle: "الطقس الآن", systemImageName: "cloud.sun")
        AppShortcut(intent: CampWeatherIntent(), phrases: ["هل الجو مناسب للكشتة في \(.applicationName)", "الكشتة في \(.applicationName)"], shortTitle: "تقييم الكشتة", systemImageName: "tent")
    }
}
