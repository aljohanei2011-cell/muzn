import Foundation
import CoreLocation
import SwiftUI

/// App state: saved places, the selected one, its forecast and extras, and settings.
@MainActor
final class Store: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let riyadh = Place(id: "riyadh", name: "الرياض", lat: 24.7136, lon: 46.6753)

    @Published var places: [Place] = []
    @Published var selectedID: String = Store.riyadh.id
    @Published var forecasts: [String: Forecast] = [:]
    @Published var extras: [String: Extras] = [:]
    @Published var briefs: [String: Services.Brief] = [:]
    @Published var runs: [String: [ModelRun]] = [:]
    /// Every current official warning in the kingdom (for the map).
    @Published var allWarnings: [Warning] = []
    @Published var loading = false
    @Published var failed = false
    /// 1.5: the last refresh failed but a saved forecast is shown.
    @Published var offline = false
    @Published var gps: Place?
    @Published var settings = Settings.load() {
        didSet { settings.save(); UserDefaults.standard.set(settings.westernDigits, forKey: "westernDigits"); Notify.reschedule(self) }
    }

    private let lm = CLLocationManager()
    private let ud = UserDefaults.standard

    var allPlaces: [Place] { (gps.map { [$0] } ?? []) + places }
    var selected: Place { allPlaces.first { $0.id == selectedID } ?? gps ?? places.first ?? Store.riyadh }
    var forecast: Forecast? { forecasts[selected.id] }
    var extra: Extras { extras[selected.id] ?? Extras() }

    override init() {
        super.init()
        if let d = ud.data(forKey: "places"), let p = try? JSONDecoder().decode([Place].self, from: d) { places = p }
        if places.isEmpty { places = [Store.riyadh] }
        if let d = ud.data(forKey: "gps"), let g = try? JSONDecoder().decode(Place.self, from: d) { gps = g }
        selectedID = ud.string(forKey: "selected") ?? gps?.id ?? places[0].id
        for p in allPlaces {
            if let f: Forecast = Disk.load("fc_\(p.id).json") { forecasts[p.id] = f }
            if let e: Extras = Disk.load("ex_\(p.id).json") { extras[p.id] = e }
        }
        lm.delegate = self
        lm.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    // MARK: Places

    func select(_ p: Place) {
        selectedID = p.id
        ud.set(p.id, forKey: "selected")
        Task { await refresh(force: false) }
    }

    func add(_ p: Place) {
        if !places.contains(where: { $0.id == p.id }) { places.append(p); savePlaces() }
        select(p)
    }

    func remove(_ p: Place) {
        places.removeAll { $0.id == p.id }
        if places.isEmpty && gps == nil { places = [Store.riyadh] }
        savePlaces()
        if selectedID == p.id { selectedID = allPlaces[0].id }
    }

    func move(from: IndexSet, to: Int) { places.move(fromOffsets: from, toOffset: to); savePlaces() }

    private func savePlaces() { if let d = try? JSONEncoder().encode(places) { ud.set(d, forKey: "places") } }

    // MARK: Location

    func locate() {
        switch lm.authorizationStatus {
        case .notDetermined: lm.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse: lm.requestLocation()
        default: break
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        Task { @MainActor in
            if m.authorizationStatus == .authorizedWhenInUse || m.authorizationStatus == .authorizedAlways { m.requestLocation() }
        }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {}

    nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations locs: [CLLocation]) {
        guard let l = locs.last else { return }
        Task { @MainActor in
            let moved = gps.map { MuznCore.distanceKm($0.lat, $0.lon, l.coordinate.latitude, l.coordinate.longitude) > 2 } ?? true
            guard moved else { return }
            let name = await Services.placeName(l)
            let first = gps == nil
            gps = Place(id: "gps", name: name, lat: l.coordinate.latitude, lon: l.coordinate.longitude, isGPS: true)
            if let d = try? JSONEncoder().encode(gps) { ud.set(d, forKey: "gps") }
            if first || selectedID == "gps" { selectedID = "gps"; ud.set("gps", forKey: "selected") }
            await refresh(force: true)
        }
    }

    // MARK: Data

    func refresh(force: Bool) async {
        let p = selected
        if !force, let f = forecasts[p.id], Date().timeIntervalSince(f.fetchedAt) < 10 * 60 { return }
        loading = true
        defer { loading = false }
        async let fc = try? API.forecast(lat: p.lat, lon: p.lon)
        async let dust = Services.dust(lat: p.lat, lon: p.lon)
        async let obs = Services.observation(lat: p.lat, lon: p.lon)
        async let odds = Services.odds(lat: p.lat, lon: p.lon)
        async let models = ModelsService.runs(lat: p.lat, lon: p.lon)
        async let warns = Services12.warnings()
        async let satRain = Services12.satelliteRain(lat: p.lat, lon: p.lon)
        async let storms = Services12.storms(lat: p.lat, lon: p.lon)
        async let cyclones = Services12.cyclones(lat: p.lat, lon: p.lon)
        async let sea = Services12.sea(lat: p.lat, lon: p.lon)
        async let past = Services12.pastRain(lat: p.lat, lon: p.lon)
        async let tide = Services13.tide(lat: p.lat, lon: p.lon)
        async let flash = Services13.lightning(lat: p.lat, lon: p.lon)
        async let air = Services.airQuality(lat: p.lat, lon: p.lon)
        async let ySea = Services12.sea(lat: 24.09, lon: 38.06)
        async let yWind = Services.yanbuWind()
        async let roadYM = Services.roadYanbuMadinah()
        if let f = await fc {
            forecasts[p.id] = f; failed = false; offline = false
            Disk.save(f, "fc_\(p.id).json")
        } else if forecasts[p.id] == nil { failed = true } else { offline = true }
        var e = extras[p.id] ?? Extras()
        let d = await dust; if !d.isEmpty { e.dust = d }
        e.observation = await obs
        let o = await odds; if !o.isEmpty { e.odds = o }
        e.fetchedAt = Date()
        let r = await models; if !r.isEmpty { runs[p.id] = r }
        if let w = await warns { allWarnings = w; e.warnings = w.filter { $0.covers(lat: p.lat, lon: p.lon) } }
        e.satRain = await satRain
        e.storms = await storms
        e.cyclones = await cyclones
        e.sea = await sea
        if let pr = await past { e.pastDay = pr.day; e.pastWeek = pr.week }
        e.tide = await tide
        e.air = await air; e.yanbuSea = await ySea; e.yanbuWind = await yWind; e.roadYM = await roadYM
        if let l = await flash, l.km <= 100 { e.lightningKm = l.km; e.lightningAge = l.ageMin } else { e.lightningKm = nil; e.lightningAge = nil }
        if let f = forecasts[p.id] { Verify.record(place: p, forecast: f) }
        e.verify = await Services13.verify(place: p, station: e.observation?.id)
        extras[p.id] = e
        // Slower or rarer parts after the screen is filled.
        if e.weeks == nil || Date().timeIntervalSince(e.fetchedAt) > 0 { let w = await Services12.weeks(lat: p.lat, lon: p.lon); if !w.isEmpty { extras[p.id]?.weeks = w } }
        let rainSoon = (forecasts[p.id]?.futureHours.prefix(24).reduce(0) { $0 + $1.precip } ?? 0) >= 2
        if rainSoon { extras[p.id]?.wadis = await Services12.wadis(lat: p.lat, lon: p.lon) } else { extras[p.id]?.wadis = [] }
        if let ex = extras[p.id] { e = ex }
        Disk.save(e, "ex_\(p.id).json")
        if e.normals == nil {
            if let n = await Services.normals(lat: p.lat, lon: p.lon) { extras[p.id]?.normals = n; Disk.save(extras[p.id]!, "ex_\(p.id).json") }
        }
        if let r = await Services13.records(lat: p.lat, lon: p.lon) { extras[p.id]?.records = r; if let ex = extras[p.id] { Disk.save(ex, "ex_\(p.id).json") } }
        Notify.reschedule(self)
        if settings.liveRain { RainLive.update(self); WxLive.update(self) }
    }

    func refreshBriefs() async {
        let b = await Services.briefs(allPlaces)
        if !b.isEmpty { briefs = b }
    }
}

/// User settings, kept in UserDefaults.
struct Settings: Codable, Equatable {
    var alerts = false
    var heat: Double = 45
    var gust: Double = 50
    var rain = true
    var dust = true
    var lightning = true
    var frost = true
    var fog = true
    var brief = false
    var briefHour = 7
    /// Official warnings for the selected place, and thunderstorms heading there (on by default once alerts are on).
    var warnings = true
    var stormAlerts = true
    /// iPhone: follow approaching rain on the lock screen.
    var liveRain = false
    /// 1.3: alerts for every saved place, model-agreement and pressure alerts, an evening brief for tomorrow.
    var allSaved = true
    var modelAlerts = true
    var pressureAlert = true
    var evening = false
    var eveningHour = 21
    /// 1.4: the order of the «الآن» cards and the hidden ones.
    var cardOrder: [String] = []
    var hiddenCards: [String] = []
    /// 1.5: animated sky behind «الآن».
    var animatedSky = true
    /// 1.5: Western digits (123) instead of Arabic-Indic (١٢٣) in dates.
    var westernDigits = false
    /// 2.9: appearance: system | light (dawn) | dark (night).
    var appearance = "system"
    /// 2.0: solar system size (kWp, 0 = none) and lightning alert distance (km).
    var solarKWp = 0.0
    var lightningAlertKm = 25
    /// 3.3: a focused «الآن» (the rest under «المزيد»), cards that move up when their event happens, first-run interests.
    var focusHome = true
    var smartOrder = true
    var onboarded = false

    init() {}

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        let s = Settings()
        alerts = try c.decodeIfPresent(Bool.self, forKey: .alerts) ?? s.alerts
        heat = try c.decodeIfPresent(Double.self, forKey: .heat) ?? s.heat
        gust = try c.decodeIfPresent(Double.self, forKey: .gust) ?? s.gust
        rain = try c.decodeIfPresent(Bool.self, forKey: .rain) ?? s.rain
        dust = try c.decodeIfPresent(Bool.self, forKey: .dust) ?? s.dust
        lightning = try c.decodeIfPresent(Bool.self, forKey: .lightning) ?? s.lightning
        frost = try c.decodeIfPresent(Bool.self, forKey: .frost) ?? s.frost
        fog = try c.decodeIfPresent(Bool.self, forKey: .fog) ?? s.fog
        brief = try c.decodeIfPresent(Bool.self, forKey: .brief) ?? s.brief
        briefHour = try c.decodeIfPresent(Int.self, forKey: .briefHour) ?? s.briefHour
        warnings = try c.decodeIfPresent(Bool.self, forKey: .warnings) ?? s.warnings
        stormAlerts = try c.decodeIfPresent(Bool.self, forKey: .stormAlerts) ?? s.stormAlerts
        liveRain = try c.decodeIfPresent(Bool.self, forKey: .liveRain) ?? s.liveRain
        allSaved = try c.decodeIfPresent(Bool.self, forKey: .allSaved) ?? s.allSaved
        modelAlerts = try c.decodeIfPresent(Bool.self, forKey: .modelAlerts) ?? s.modelAlerts
        pressureAlert = try c.decodeIfPresent(Bool.self, forKey: .pressureAlert) ?? s.pressureAlert
        evening = try c.decodeIfPresent(Bool.self, forKey: .evening) ?? s.evening
        eveningHour = try c.decodeIfPresent(Int.self, forKey: .eveningHour) ?? s.eveningHour
        cardOrder = try c.decodeIfPresent([String].self, forKey: .cardOrder) ?? s.cardOrder
        hiddenCards = try c.decodeIfPresent([String].self, forKey: .hiddenCards) ?? s.hiddenCards
        animatedSky = try c.decodeIfPresent(Bool.self, forKey: .animatedSky) ?? s.animatedSky
        westernDigits = try c.decodeIfPresent(Bool.self, forKey: .westernDigits) ?? s.westernDigits
        appearance = try c.decodeIfPresent(String.self, forKey: .appearance) ?? s.appearance
        solarKWp = try c.decodeIfPresent(Double.self, forKey: .solarKWp) ?? s.solarKWp
        lightningAlertKm = try c.decodeIfPresent(Int.self, forKey: .lightningAlertKm) ?? s.lightningAlertKm
        focusHome = try c.decodeIfPresent(Bool.self, forKey: .focusHome) ?? s.focusHome
        smartOrder = try c.decodeIfPresent(Bool.self, forKey: .smartOrder) ?? s.smartOrder
        onboarded = try c.decodeIfPresent(Bool.self, forKey: .onboarded) ?? s.onboarded
    }

    var thresholds: MuznCore.Thresholds {
        MuznCore.Thresholds(heat: heat, gust: gust, rain: rain, dust: dust, lightning: lightning, frost: frost, fog: fog)
    }

    static func load() -> Settings {
        guard let d = UserDefaults.standard.data(forKey: "settings"), let s = try? JSONDecoder().decode(Settings.self, from: d) else { return Settings() }
        return s
    }
    func save() { if let d = try? JSONEncoder().encode(self) { UserDefaults.standard.set(d, forKey: "settings") } }
}
