import Foundation
import CoreLocation
import SwiftUI

/// App state: saved places, the selected one, its forecast and extras, and settings.
@MainActor
final class Store: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let riyadh = Place(id: "riyadh", name: "الرياض", lat: 24.7136, lon: 46.6753)

    @Published var places: [Place] = []
    @Published var selectedID: String = Store.riyadh.id { didSet { applyZone() } }
    @Published var forecasts: [String: Forecast] = [:] { didSet { applyZone() } }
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
        if places.isEmpty { places = [Store.riyadh, Place(id: "yanbu", name: "ينبع", lat: 24.09, lon: 38.06), Place(id: "london", name: "لندن", lat: 51.5, lon: -0.12), Place(id: "abha", name: "أبها", lat: 18.22, lon: 42.5)] }
        if let d = ud.data(forKey: "gps"), let g = try? JSONDecoder().decode(Place.self, from: d) { gps = g }
        selectedID = ud.string(forKey: "selected") ?? gps?.id ?? places[0].id
        for p in allPlaces {
            if let f: Forecast = Disk.load("fc_\(p.id).json") { forecasts[p.id] = f }
            if let e: Extras = Disk.load("ex_\(p.id).json") { extras[p.id] = e }
        }
        applyZone()
        lm.delegate = self
        lm.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    /// 3.4: hours and days on screen follow the selected place's clock.
    private func applyZone() { Zone.place = forecast?.tz.flatMap { TimeZone(identifier: $0) } ?? .current }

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

    // MARK: Backup (3.5)

    /// Places, settings and appointments in one file.
    struct Backup: Codable {
        var app = "muzn-ios"
        var settings: Settings
        var places: [Place]
        var appointments: [Appointment]
    }

    func backupFile() -> URL? {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("Muzn-backup.json")
        guard let d = try? JSONEncoder().encode(Backup(settings: settings, places: places, appointments: Appointments.load())),
              (try? d.write(to: u, options: .atomic)) != nil else { return nil }
        return u
    }

    /// Settings are replaced; places and appointments are added to the ones already here.
    func restore(from url: URL) -> Bool {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let d = try? Data(contentsOf: url), let b = try? JSONDecoder().decode(Backup.self, from: d), b.app == "muzn-ios" else { return false }
        places += b.places.filter { p in !places.contains { $0.id == p.id } }
        savePlaces()
        let have = Set(Appointments.load().map(\.id))
        b.appointments.filter { !have.contains($0.id) }.forEach(Appointments.add)
        settings = b.settings
        Task { await refreshBriefs() }
        return true
    }

    // MARK: Location

    /// `asked`: the user tapped the button, so a denied permission opens the phone's settings.
    func locate(asked: Bool = false) {
        switch lm.authorizationStatus {
        case .notDetermined: lm.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse: lm.requestLocation()
        default: if asked, let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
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
        let lat = p.lat, lon = p.lon, hidden = Set(settings.hiddenCards)
        async let warned: Void = refreshWarnings(p)
        async let modelled: Void = refreshModels(p)
        async let rest: Void = refreshExtras(p, hidden: hidden)
        if let f = try? await API.forecast(lat: lat, lon: lon) {
            forecasts[p.id] = f; failed = false; offline = false
            Disk.save(f, "fc_\(p.id).json")
        } else if forecasts[p.id] == nil { failed = true } else { offline = true }
        _ = await (warned, modelled, rest)
        if let f = forecasts[p.id] { Verify.record(place: p, forecast: f) }
        let checked = await Services13.verify(place: p, station: extras[p.id]?.observation?.id)
        update(p) { $0.verify = checked; $0.fetchedAt = Date() }
        var e = extras[p.id] ?? Extras()
        // Slower or rarer parts after the screen is filled.
        if (e.weeks ?? []).isEmpty || Date().timeIntervalSince(e.weeksAt ?? .distantPast) > 12 * 3600 {
            let w = await Services12.weeks(lat: lat, lon: lon)
            if !w.isEmpty { update(p) { $0.weeks = w; $0.weeksAt = Date() } }
        }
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

    private func update(_ p: Place, _ change: (inout Extras) -> Void) {
        var e = extras[p.id] ?? Extras()
        change(&e)
        extras[p.id] = e
    }

    private func refreshWarnings(_ p: Place) async {
        guard let w = await Services12.warnings() else { update(p) { $0.warningsFailed = true }; return }
        allWarnings = w.list
        update(p) { $0.warnings = w.list.filter { $0.covers(lat: p.lat, lon: p.lon) }; $0.warningsFailed = !w.complete }
    }

    private func refreshModels(_ p: Place) async {
        let r = await ModelsService.runs(lat: p.lat, lon: p.lon)
        if !r.isEmpty { runs[p.id] = r }
    }

    private typealias Patch = @Sendable (inout Extras) -> Void

    /// 3.4: each part appears as soon as it arrives instead of waiting for the slowest source.
    private func refreshExtras(_ p: Place, hidden: Set<String>) async {
        let lat = p.lat, lon = p.lon
        await withTaskGroup(of: Patch.self) { g in
            g.addTask { () -> Patch in let v = await Services.dust(lat: lat, lon: lon); return { if !v.isEmpty { $0.dust = v } } }
            g.addTask { () -> Patch in let v = await Services.observation(lat: lat, lon: lon); return { $0.observation = v } }
            g.addTask { () -> Patch in let v = await Services.odds(lat: lat, lon: lon); return { if !v.isEmpty { $0.odds = v } } }
            g.addTask { () -> Patch in let v = await Services12.satelliteRain(lat: lat, lon: lon); return { $0.satRain = v } }
            g.addTask { () -> Patch in let v = await Services12.storms(lat: lat, lon: lon); return { $0.storms = v } }
            g.addTask { () -> Patch in let v = await Services12.cyclones(lat: lat, lon: lon); return { $0.cyclones = v } }
            g.addTask { () -> Patch in let v = await Services12.sea(lat: lat, lon: lon); return { $0.sea = v } }
            g.addTask { () -> Patch in let v = await Services12.pastRain(lat: lat, lon: lon); return { if let v { $0.pastDay = v.day; $0.pastWeek = v.week } } }
            g.addTask { () -> Patch in let v = await Services13.tide(lat: lat, lon: lon); return { $0.tide = v } }
            g.addTask { () -> Patch in
                let v = await Services13.lightning(lat: lat, lon: lon)
                return { if let v, v.km <= 100 { $0.lightningKm = v.km; $0.lightningAge = v.ageMin } else { $0.lightningKm = nil; $0.lightningAge = nil } }
            }
            g.addTask { () -> Patch in let v = await Services.airQuality(lat: lat, lon: lon); return { $0.air = v } }
            if !hidden.contains("yanbuSea") {
                g.addTask { () -> Patch in
                    async let sea = Services12.sea(lat: 24.09, lon: 38.06)
                    async let wind = Services.yanbuWind()
                    let s = await sea, w = await wind
                    return { $0.yanbuSea = s; $0.yanbuWind = w }
                }
            }
            if !hidden.contains("roadYM") {
                g.addTask { () -> Patch in let v = await Services.roadYanbuMadinah(); return { $0.roadYM = v } }
            }
            for await patch in g { update(p) { patch(&$0) } }
        }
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
    var onboarded = true
    /// 3.5: background follows the hour and weather; prayer reminders; no alerts (except red warnings) in the quiet hours.
    var skyAuto = true
    var prayer = true
    var quiet = false
    var quietFrom = 23
    var quietTo = 6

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
        skyAuto = try c.decodeIfPresent(Bool.self, forKey: .skyAuto) ?? s.skyAuto
        prayer = try c.decodeIfPresent(Bool.self, forKey: .prayer) ?? s.prayer
        quiet = try c.decodeIfPresent(Bool.self, forKey: .quiet) ?? s.quiet
        quietFrom = try c.decodeIfPresent(Int.self, forKey: .quietFrom) ?? s.quietFrom
        quietTo = try c.decodeIfPresent(Int.self, forKey: .quietTo) ?? s.quietTo
    }

    var thresholds: MuznCore.Thresholds {
        MuznCore.Thresholds(heat: heat, gust: gust, rain: rain, dust: dust, lightning: lightning, frost: frost, fog: fog)
    }

    /// By the phone's clock.
    func isQuiet(at d: Date = Date()) -> Bool {
        quiet && MuznCore.inQuiet(hour: Calendar.current.component(.hour, from: d), from: quietFrom, to: quietTo)
    }

    static func load() -> Settings {
        guard let d = UserDefaults.standard.data(forKey: "settings"), let s = try? JSONDecoder().decode(Settings.self, from: d) else { return Settings() }
        return s
    }
    func save() { if let d = try? JSONEncoder().encode(self) { UserDefaults.standard.set(d, forKey: "settings") } }
}
