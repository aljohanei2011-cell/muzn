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

struct MuznShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: WeatherNowIntent(),
                    phrases: ["الطقس في \(.applicationName)", "\(.applicationName) الطقس الآن", "Weather in \(.applicationName)"],
                    shortTitle: "الطقس الآن", systemImageName: "cloud.sun")
    }
}
