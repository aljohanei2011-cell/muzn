import Foundation
import CoreLocation

/// The extra requests behind Muzn's weather features. Each one fails quietly (the screen hides that part).
enum Services {

    // MARK: Dust (CAMS)

    static func dust(lat: Double, lon: Double) async -> [DustHour] {
        var q = API.ll(lat, lon); q["hourly"] = "dust"; q["forecast_days"] = "4"
        guard let o = try? await API.json(API.url("https://air-quality-api.open-meteo.com/v1/air-quality", q)),
              let h = o["hourly"] as? [String: Any] else { return [] }
        let v = API.nums(h["dust"])
        return API.ints(h["time"]).enumerated().compactMap { i, t in (v[safe: i] ?? nil).map { DustHour(time: API.date(t), dust: $0) } }
    }

    // MARK: 3.1 air quality, Yanbu sea wind, Yanbu–Madinah road (weather only)

    static func airQuality(lat: Double, lon: Double) async -> AirNow? {
        var q = API.ll(lat, lon); q["current"] = "european_aqi,pm2_5,pm10,dust"
        guard let o = try? await API.json(API.url("https://air-quality-api.open-meteo.com/v1/air-quality", q)),
              let c = o["current"] as? [String: Any],
              let aqi = (c["european_aqi"] as? NSNumber)?.doubleValue else { return nil }
        func n(_ k: String) -> Double? { (c[k] as? NSNumber)?.doubleValue }
        return AirNow(aqi: aqi, pm25: n("pm2_5"), pm10: n("pm10"), dust: n("dust"))
    }

    static func yanbuWind() async -> Double? {
        var q = API.ll(24.09, 38.06); q["current"] = "wind_speed_10m,wind_gusts_10m"
        guard let o = try? await API.json(API.url("https://api.open-meteo.com/v1/forecast", q)),
              let c = o["current"] as? [String: Any] else { return nil }
        return (c["wind_gusts_10m"] as? NSNumber)?.doubleValue ?? (c["wind_speed_10m"] as? NSNumber)?.doubleValue
    }

    /// Current weather at Yanbu, mid-road and Madinah, as one driving verdict.
    static func roadYanbuMadinah() async -> RoadStatus? {
        let pts = [(24.09, 38.06, "ينبع"), (24.35, 38.90, "منتصف الطريق"), (24.47, 39.61, "المدينة")]
        var worst = 0; var notes: [String] = []
        for (lat, lon, name) in pts {
            var q = API.ll(lat, lon); q["current"] = "precipitation,wind_gusts_10m,visibility,weather_code"
            guard let o = try? await API.json(API.url("https://api.open-meteo.com/v1/forecast", q)),
                  let c = o["current"] as? [String: Any] else { continue }
            func n(_ k: String) -> Double { (c[k] as? NSNumber)?.doubleValue ?? 0 }
            let precip = n("precipitation"), gust = n("wind_gusts_10m"), vis = n("visibility")
            var level = 0
            if precip >= 2 || gust >= 60 || (vis > 0 && vis < 1000) { level = 2 }
            else if precip > 0.1 || gust >= 40 || (vis > 0 && vis < 4000) { level = 1 }
            worst = max(worst, level)
            if level > 0 { notes.append(name + (precip > 0.1 ? " مطر" : gust >= 40 ? " رياح قوية" : " رؤية منخفضة")) }
        }
        let verdict = ["الطريق صافٍ", "امشِ بحذر", "الأفضل تأجيل السفر"][worst]
        let detail = notes.isEmpty ? "لا مطر ولا رياح قوية على ينبع والمدينة ومنتصف الطريق الآن." : notes.joined(separator: " · ")
        return RoadStatus(verdict: verdict, detail: detail, level: worst)
    }

    // MARK: Normals (ERA5, 1991–last year), cached per place for 90 days

    static func normals(lat: Double, lon: Double) async -> [MuznCore.NormalDay]? {
        let key = String(format: "normals_%.2f_%.2f.json", lat, lon)
        if let c: Cached<[MuznCore.NormalDay]> = Disk.load(key), Date().timeIntervalSince(c.at) < 90 * 86_400 { return c.value }
        let y = Calendar.current.component(.year, from: Date()) - 1
        var q = API.ll(lat, lon)
        q["timeformat"] = "iso8601"
        q["start_date"] = "1991-01-01"; q["end_date"] = "\(y)-12-31"
        q["daily"] = "temperature_2m_max,temperature_2m_min,precipitation_sum"
        guard let o = try? await API.json(API.url("https://archive-api.open-meteo.com/v1/archive", q), timeout: 40),
              let d = o["daily"] as? [String: Any], let dates = d["time"] as? [String] else { return nil }
        let table = MuznCore.normalsTable(dates: dates, tMax: API.nums(d["temperature_2m_max"]), tMin: API.nums(d["temperature_2m_min"]),
                                          precip: API.nums(d["precipitation_sum"]))
        let out = table.map { n in MuznCore.NormalDay(tMax: n?.tMax ?? .nan, tMin: n?.tMin ?? .nan, rainChance: n?.rainChance ?? 0) }
        guard out.contains(where: { !$0.tMax.isNaN }) else { return nil }
        Disk.save(Cached(at: Date(), value: out), key)
        return out
    }

    // MARK: Nearest airport station (METAR, aviationweather.gov)

    static let stationNames: [String: String] = [
        "OERK": "مطار الملك خالد، الرياض", "OEJN": "مطار الملك عبدالعزيز، جدة", "OEDF": "مطار الملك فهد، الدمام", "OEDR": "الظهران",
        "OEMA": "مطار المدينة المنورة", "OEAB": "مطار أبها", "OETF": "مطار الطائف", "OETB": "مطار تبوك", "OEHL": "مطار حائل",
        "OEGS": "مطار القصيم", "OEAH": "مطار الأحساء", "OEPA": "القيصومة، حفر الباطن", "OEGN": "مطار جازان", "OENG": "مطار نجران",
        "OEBH": "مطار بيشة", "OEBA": "مطار الباحة", "OEKM": "خميس مشيط", "OEWD": "وادي الدواسر", "OESH": "مطار شرورة",
        "OEDM": "مطار الدوادمي", "OERF": "مطار رفحاء", "OERR": "مطار عرعر", "OETR": "مطار طريف", "OEGT": "مطار القريات",
        "OESK": "مطار الجوف", "OEAO": "مطار العلا", "OEYN": "مطار ينبع", "OEWJ": "مطار الوجه", "OEPS": "الخرج",
        "OEMK": "مطار مكة", "OERY": "الرياض (القاعدة)", "OEKK": "الملك خالد العسكرية",
    ]

    static func observation(lat: Double, lon: Double) async -> Observation? {
        let b = String(format: "%.2f,%.2f,%.2f,%.2f", lat - 1, lon - 1.1, lat + 1, lon + 1.1)
        guard let u = URL(string: "https://aviationweather.gov/api/data/metar?bbox=\(b)&format=json"),
              let d = try? await API.get(u), let arr = (try? JSONSerialization.jsonObject(with: d)) as? [[String: Any]] else { return nil }
        let rows: [(MuznCore.Station, [String: Any])] = arr.compactMap { m in
            guard let id = m["icaoId"] as? String, let la = (m["lat"] as? NSNumber)?.doubleValue, let lo = (m["lon"] as? NSNumber)?.doubleValue else { return nil }
            return (MuznCore.Station(id: id, name: stationNames[id] ?? (m["name"] as? String ?? id), lat: la, lon: lo), m)
        }
        guard let near = MuznCore.nearest(rows.map(\.0), lat: lat, lon: lon, maxKm: 90),
              let m = rows.first(where: { $0.0 == near.station })?.1 else { return nil }
        func n(_ k: String) -> Double? { (m[k] as? NSNumber)?.doubleValue }
        let vis: String? = {
            if let s = m["visib"] as? String { return s == "6+" ? "أكثر من 10 كم" : s + " ميل" }
            if let v = n("visib") { return v >= 6 ? "أكثر من 10 كم" : String(format: "%.1f كم", v * 1.609) }
            return nil
        }()
        return Observation(id: near.station.id, name: near.station.name, km: near.km,
                           time: Date(timeIntervalSince1970: n("obsTime") ?? Date().timeIntervalSince1970),
                           temp: n("temp"), dew: n("dewp"), windDir: n("wdir"), windKmh: n("wspd").map(MuznCore.knotsToKmh),
                           gustKmh: n("wgst").map(MuznCore.knotsToKmh), visibility: vis, weather: metarWeather(m["wxString"] as? String))
    }

    /// METAR present-weather codes → Arabic.
    static func metarWeather(_ s: String?) -> String? {
        guard let s, !s.isEmpty else { return nil }
        if s.contains("TS") { return "عاصفة رعدية" }
        if s.contains("RA") { return s.contains("+") ? "مطر غزير" : s.contains("-") ? "مطر خفيف" : "مطر" }
        if s.contains("DZ") { return "رذاذ" }
        if s.contains("SS") || s.contains("DS") { return "عاصفة ترابية" }
        if s.contains("BLDU") || s.contains("BLSA") { return "غبار مثار" }
        if s.contains("DU") || s.contains("SA") { return "غبار عالق" }
        if s.contains("HZ") { return "غبار خفيف (عتمة)" }
        if s.contains("FG") { return "ضباب" }
        if s.contains("BR") { return "شبورة" }
        return nil
    }

    // MARK: Odds from a grand ensemble: eight systems from six centres, each counting equally for the rain chance (Muzn 1.4)

    static let ensembleModels = ["ecmwf_ifs025_ensemble", "ecmwf_aifs025_ensemble", "google_weathernext2_ensemble", "ncep_gefs025",
                                 "ncep_aigefs025", "icon_seamless_eps", "gem_global_ensemble", "ukmo_global_ensemble_20km"]

    /// Daily member series of one variable, grouped by ensemble system (keys end with the model id).
    static func membersBySystem(_ d: [String: Any], _ variable: String) -> [[[Double?]]] {
        var out: [String: [[Double?]]] = [:]
        for (k, v) in d where k.hasPrefix(variable) {
            guard let id = ensembleModels.filter({ k.hasSuffix("_" + $0) }).max(by: { $0.count < $1.count }) else { continue }
            out[id, default: []].append(API.nums(v))
        }
        return ensembleModels.compactMap { out[$0] }
    }

    static func ensembleDaily(lat: Double, lon: Double) async -> [String: Any]? {
        var q = API.ll(lat, lon)
        q["daily"] = "precipitation_sum,temperature_2m_max"
        q["models"] = ensembleModels.joined(separator: ",")
        q["forecast_days"] = "10"
        guard let o = try? await API.json(API.url("https://ensemble-api.open-meteo.com/v1/ensemble", q), timeout: 40) else { return nil }
        return o["daily"] as? [String: Any]
    }

    static func odds(lat: Double, lon: Double) async -> [OddsDay] {
        guard let d = await ensembleDaily(lat: lat, lon: lon) else { return [] }
        let precip = membersBySystem(d, "precipitation_sum"), tmax = membersBySystem(d, "temperature_2m_max")
        return API.ints(d["time"]).enumerated().compactMap { i, t in
            guard let od = MuznCore.groupedOdds(precip: precip.map { g in g.map { $0[safe: i] ?? nil } },
                                                tMax: tmax.map { g in g.map { $0[safe: i] ?? nil } }) else { return nil }
            return OddsDay(date: API.date(t), rain: od.rain, heavy: od.heavy, tLo: od.tLo, tMid: od.tMid, tHi: od.tHi, members: od.members)
        }
    }

    // MARK: Places

    static func search(_ text: String) async -> [Place] {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard t.count >= 2 else { return [] }
        let u = API.url("https://geocoding-api.open-meteo.com/v1/search", ["name": t, "language": "ar", "count": "10"])
        guard let o = try? await API.json(u), let r = o["results"] as? [[String: Any]] else { return [] }
        return r.compactMap { p in
            guard let n = p["name"] as? String, let la = (p["latitude"] as? NSNumber)?.doubleValue, let lo = (p["longitude"] as? NSNumber)?.doubleValue else { return nil }
            let region = [p["admin1"] as? String, p["country"] as? String].compactMap { $0 }.joined(separator: "، ")
            return Place(id: "geo-\((p["id"] as? NSNumber)?.intValue ?? 0)", name: region.isEmpty ? n : "\(n) · \(region)", lat: la, lon: lo)
        }
    }

    static func placeName(_ loc: CLLocation) async -> String {
        let marks = try? await CLGeocoder().reverseGeocodeLocation(loc, preferredLocale: Locale(identifier: "ar"))
        guard let m = marks?.first else { return "موقعي" }
        return [m.subLocality, m.locality].compactMap { $0 }.joined(separator: "، ").nilIfEmpty ?? m.administrativeArea ?? "موقعي"
    }

    /// Current temperature, symbol and the next 24 hours for many places in one request.
    struct Brief: Codable, Hashable { var temp: Double; var code: Int; var isDay: Bool; var next: [Double]; var rainSoon: Bool; var tMax: Double; var tMin: Double; var yMax: Double? }

    static func briefs(_ places: [Place]) async -> [String: Brief] {
        guard !places.isEmpty else { return [:] }
        let q: [String: String] = [
            "latitude": places.map { String(format: "%.3f", $0.lat) }.joined(separator: ","),
            "longitude": places.map { String(format: "%.3f", $0.lon) }.joined(separator: ","),
            "current": "temperature_2m,weather_code,is_day", "hourly": "temperature_2m,precipitation",
            "daily": "temperature_2m_max,temperature_2m_min", "past_days": "1", "forecast_days": "2",
            "timezone": "auto", "timeformat": "unixtime",
        ]
        guard let d = try? await API.get(API.url("https://api.open-meteo.com/v1/forecast", q)) else { return [:] }
        let root = try? JSONSerialization.jsonObject(with: d)
        let list: [[String: Any]] = (root as? [[String: Any]]) ?? ((root as? [String: Any]).map { [$0] } ?? [])
        var out: [String: Brief] = [:]
        let now = Date().timeIntervalSince1970
        for (p, o) in zip(places, list) {
            guard let c = o["current"] as? [String: Any], let h = o["hourly"] as? [String: Any], let dd = o["daily"] as? [String: Any] else { continue }
            let ht = API.ints(h["time"]), tv = API.nums(h["temperature_2m"]), pv = API.nums(h["precipitation"])
            let idx = ht.indices.filter { Double(ht[$0]) >= now - 1800 }.prefix(24)
            let mx = API.nums(dd["temperature_2m_max"]), mn = API.nums(dd["temperature_2m_min"])
            out[p.id] = Brief(temp: (c["temperature_2m"] as? NSNumber)?.doubleValue ?? 0, code: (c["weather_code"] as? NSNumber)?.intValue ?? 0,
                              isDay: ((c["is_day"] as? NSNumber)?.intValue ?? 1) > 0, next: idx.compactMap { tv[safe: $0] ?? nil },
                              rainSoon: idx.prefix(6).contains { ((pv[safe: $0] ?? nil) ?? 0) >= 0.2 },
                              tMax: (mx[safe: 1] ?? nil) ?? 0, tMin: (mn[safe: 1] ?? nil) ?? 0, yMax: mx[safe: 0] ?? nil)
        }
        return out
    }
}

/// Small JSON cache in the app's Caches folder.
struct Cached<T: Codable>: Codable { var at: Date; var value: T }

enum Disk {
    static var dir: URL { FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0] }
    static func save<T: Encodable>(_ v: T, _ name: String) {
        let e = JSONEncoder()
        e.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        if let d = try? e.encode(v) { try? d.write(to: dir.appendingPathComponent(name), options: .atomic) }
    }
    static func load<T: Decodable>(_ name: String) -> T? {
        guard let d = try? Data(contentsOf: dir.appendingPathComponent(name)) else { return nil }
        let dec = JSONDecoder()
        dec.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        return try? dec.decode(T.self, from: d)
    }
}

extension String { var nilIfEmpty: String? { isEmpty ? nil : self } }
