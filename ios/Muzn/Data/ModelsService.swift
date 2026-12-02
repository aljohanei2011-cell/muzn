import Foundation

/// One global model's next 48 hours at a place. Every series lines up with `times` (nil where the model has no value).
struct ModelRun: Identifiable, Hashable {
    let id: String
    let name: String
    let org: String
    var times: [Date] = []
    var series: [String: [Double?]] = [:]
    var ok: Bool { !times.isEmpty }
    func v(_ k: String) -> [Double?] { series[k] ?? [] }
    /// Total rain in the next 24 hours.
    var rain24: Double {
        let end = Date().addingTimeInterval(86_400)
        return zip(times, v("precip")).filter { $0.0 <= end }.reduce(0) { $0 + ($1.1 ?? 0) }
    }
    var start: Date? { zip(times, v("precip")).first { ($0.1 ?? 0) >= 0.2 }?.0 }
}

/// What the chart can show for each model.
enum ModelMetric: Int, CaseIterable {
    case rain, temp, wind, gust, humidity, cloud
    var key: String { ["precip", "temp", "wind", "gust", "rh", "cloud"][rawValue] }
    var title: String { ["المطر", "الحرارة", "الرياح", "الهبّات", "الرطوبة", "السحب"][rawValue] }
    var unit: String { ["مم/س", "°", "كم/س", "كم/س", "%", "%"][rawValue] }
}

/// Each model's mean absolute error at the place over the last month (day-before forecast against what was measured).
struct ModelScores: Codable, Equatable {
    var temp: [String: Double] = [:]
    var rain: [String: Double] = [:]
    var wind: [String: Double] = [:]
    var tempSource = "ERA5"
    var isEmpty: Bool { temp.isEmpty && rain.isEmpty && wind.isEmpty }
}

/// Daily rain total and highest temperature of each model for up to ten days.
struct ModelDaily {
    var dates: [Date] = []
    var rain: [String: [Double?]] = [:]
    var tmax: [String: [Double?]] = [:]
}

/// The grand ensemble (8 systems, each counting equally) for one day: chance of passing 2, 5 and 10 mm, and the spread of rain and highest temperature.
struct EnsDay: Codable, Hashable, Identifiable {
    var date: Date
    var p2: Double
    var p5: Double
    var p10: Double
    var rainLo: Double
    var rainMid: Double
    var rainHi: Double
    var tLo: Double
    var tHi: Double
    var members: Int
    var id: Date { date }
}

/// What Open-Meteo says about a model's latest run.
struct ModelMeta: Hashable {
    var lastRun: Date?
    var perDay: Int?
}

/// Independent global models in one request, plus how accurate each has been at the place.
enum ModelsService {
    static let catalog: [(id: String, name: String, org: String)] = [
        ("ecmwf_ifs", "ECMWF IFS", "المركز الأوروبي"),
        ("ecmwf_aifs025_single", "ECMWF AIFS", "الأوروبي · ذكاء اصطناعي"),
        ("gfs_seamless", "GFS", "NOAA الأمريكية"),
        ("icon_seamless", "ICON", "الأرصاد الألمانية"),
        ("ukmo_seamless", "UKMO", "الأرصاد البريطانية"),
        ("meteofrance_seamless", "ARPEGE", "الأرصاد الفرنسية"),
        ("gem_seamless", "GEM", "الأرصاد الكندية"),
        ("jma_seamless", "JMA", "الأرصاد اليابانية"),
        ("cma_grapes_global", "GRAPES", "الأرصاد الصينية"),
        ("ncep_aigfs025", "AIGFS", "NOAA · ذكاء اصطناعي"),
        ("dwd_aicon_global_native", "AICON", "الألمانية · ذكاء اصطناعي"),
        ("ncep_hgefs025_ensemble_mean", "HGEFS", "NOAA · مزيج ٦٢ سيناريو"),
    ]

    /// Approximate grid spacing and the Open-Meteo domain that carries the run times.
    static let facts: [String: (res: String, domain: String)] = [
        "ecmwf_ifs": ("نحو 9 كم", "ecmwf_ifs025"),
        "ecmwf_aifs025_single": ("نحو 28 كم", "ecmwf_aifs025_single"),
        "gfs_seamless": ("13 إلى 25 كم", "ncep_gfs025"),
        "icon_seamless": ("نحو 13 كم", "dwd_icon"),
        "ukmo_seamless": ("نحو 10 كم", "ukmo_global_deterministic_10km"),
        "meteofrance_seamless": ("نحو 25 كم", "meteofrance_arpege_world025"),
        "gem_seamless": ("نحو 15 كم", "cmc_gem_gdps"),
        "jma_seamless": ("نحو 55 كم", "jma_gsm"),
        "cma_grapes_global": ("نحو 15 كم", "cma_grapes_global"),
        "ncep_aigfs025": ("نحو 25 كم", "ncep_aigfs025"),
        "dwd_aicon_global_native": ("نحو 13 كم", "dwd_aicon_global_native"),
        "ncep_hgefs025_ensemble_mean": ("نحو 25 كم", "ncep_hgefs025_ensemble_mean"),
    ]

    private static var ids: String { catalog.map(\.id).joined(separator: ",") }

    private static func hourly(_ o: [String: Any]) -> (times: [Int], vals: [String: [Double?]])? {
        guard let h = o["hourly"] as? [String: Any] else { return nil }
        var vals: [String: [Double?]] = [:]
        for (k, v) in h where k != "time" { vals[k] = API.nums(v) }
        return (API.ints(h["time"]), vals)
    }

    // MARK: Next 48 hours

    static func runs(lat: Double, lon: Double) async -> [ModelRun] {
        var q = API.ll(lat, lon)
        q["hourly"] = "precipitation,temperature_2m,wind_speed_10m,wind_gusts_10m,relative_humidity_2m,cloud_cover"
        q["models"] = ids
        q["forecast_days"] = "3"
        guard let o = try? await API.json(API.url("https://api.open-meteo.com/v1/forecast", q), timeout: 30), let h = hourly(o) else { return [] }
        let now = Date().timeIntervalSince1970
        let idx = h.times.indices.filter { Double(h.times[$0]) >= now - 1800 && Double(h.times[$0]) <= now + 48 * 3600 }
        let times = idx.map { API.date(h.times[$0]) }
        let fields: [(String, String)] = [("precip", "precipitation"), ("temp", "temperature_2m"), ("wind", "wind_speed_10m"),
                                          ("gust", "wind_gusts_10m"), ("rh", "relative_humidity_2m"), ("cloud", "cloud_cover")]
        return catalog.map { m in
            var r = ModelRun(id: m.id, name: m.name, org: m.org)
            var series: [String: [Double?]] = [:]
            for (key, field) in fields {
                let v = h.vals["\(field)_\(m.id)"] ?? []
                series[key] = idx.map { v[safe: $0] ?? nil }
            }
            if (series["temp"] ?? []).contains(where: { $0 != nil }) { r.times = times; r.series = series }
            return r
        }
    }

    // MARK: Ten days

    static func daily(lat: Double, lon: Double, days: Int = 10) async -> ModelDaily? {
        var q = API.ll(lat, lon)
        q["daily"] = "precipitation_sum,temperature_2m_max"
        q["models"] = ids
        q["forecast_days"] = String(days)
        guard let o = try? await API.json(API.url("https://api.open-meteo.com/v1/forecast", q), timeout: 30),
              let d = o["daily"] as? [String: Any] else { return nil }
        var out = ModelDaily(dates: API.ints(d["time"]).map { API.date($0) })
        for m in catalog {
            out.rain[m.id] = API.nums(d["precipitation_sum_\(m.id)"])
            out.tmax[m.id] = API.nums(d["temperature_2m_max_\(m.id)"])
        }
        return out
    }

    /// How many models expect rain tomorrow (for the agreement alert).
    static func tomorrowWet(lat: Double, lon: Double) async -> (wet: Int, total: Int)? {
        guard let d = await daily(lat: lat, lon: lon, days: 2) else { return nil }
        let vals = catalog.compactMap { m -> Double? in (d.rain[m.id]?[safe: 1] ?? nil) }
        guard vals.count >= 4 else { return nil }
        return (vals.filter { $0 >= 0.5 }.count, vals.count)
    }

    // MARK: Grand ensemble (Muzn 1.4): eight systems, each counting equally for the rain chances

    static func ensemble(lat: Double, lon: Double) async -> [EnsDay] {
        guard let d = await Services.ensembleDaily(lat: lat, lon: lon) else { return [] }
        let precip = Services.membersBySystem(d, "precipitation_sum"), tmax = Services.membersBySystem(d, "temperature_2m_max")
        return API.ints(d["time"]).enumerated().compactMap { i, t in
            let groups = precip.map { g in g.compactMap { $0[safe: i] ?? nil } }.filter { $0.count >= 5 }
            let rain = groups.flatMap { $0 }, hot = tmax.flatMap { g in g.compactMap { $0[safe: i] ?? nil } }
            guard rain.count >= 20, hot.count >= 20 else { return nil }
            return EnsDay(date: API.date(t), p2: MuznCore.groupedShare(groups, atLeast: 2), p5: MuznCore.groupedShare(groups, atLeast: 5),
                          p10: MuznCore.groupedShare(groups, atLeast: 10),
                          rainLo: MuznCore.quantile(rain, 0.1), rainMid: MuznCore.quantile(rain, 0.5), rainHi: MuznCore.quantile(rain, 0.9),
                          tLo: MuznCore.quantile(hot, 0.1), tHi: MuznCore.quantile(hot, 0.9), members: rain.count)
        }
    }

    // MARK: Accuracy

    /// Hourly METAR readings of one airport for the last month, keyed by the hour (seconds): temperature and wind in km/h.
    private static func metarSeries(_ station: String?) async -> (temp: [Int: Double], wind: [Int: Double]) {
        guard let station, let u = URL(string: "https://aviationweather.gov/api/data/metar?ids=\(station)&format=json&hours=720"),
              let d = try? await API.get(u, timeout: 30), let arr = (try? JSONSerialization.jsonObject(with: d)) as? [[String: Any]] else { return ([:], [:]) }
        var best: [Int: (dist: Double, t: Double, w: Double?)] = [:]
        for m in arr {
            guard let ot = (m["obsTime"] as? NSNumber)?.doubleValue, let t = (m["temp"] as? NSNumber)?.doubleValue else { continue }
            let h = (ot / 3600).rounded() * 3600
            let dist = abs(ot - h)
            guard dist <= 1200 else { continue }
            let k = Int(h)
            if best[k] == nil || dist < best[k]!.dist { best[k] = (dist, t, (m["wspd"] as? NSNumber).map { $0.doubleValue * 1.852 }) }
        }
        var temp: [Int: Double] = [:], wind: [Int: Double] = [:]
        for (k, v) in best { temp[k] = v.t; if let w = v.w { wind[k] = w } }
        return (temp, wind)
    }

    static func scores(lat: Double, lon: Double, station: String?) async -> ModelScores {
        let key = String(format: "scores_%.2f_%.2f.json", lat, lon)
        if let c: Cached<ModelScores> = Disk.load(key), Date().timeIntervalSince(c.at) < 3 * 86_400 { return c.value }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        let now = Date()
        var q = API.ll(lat, lon)
        q["hourly"] = "temperature_2m,precipitation,wind_speed_10m"
        q["start_date"] = f.string(from: now.addingTimeInterval(-31 * 86_400)); q["end_date"] = f.string(from: now.addingTimeInterval(-6 * 86_400))
        var p = API.ll(lat, lon)
        p["hourly"] = "temperature_2m_previous_day1,precipitation_previous_day1,wind_speed_10m_previous_day1"
        p["past_days"] = "31"; p["forecast_days"] = "1"; p["models"] = ids
        async let truthO = try? API.json(API.url("https://archive-api.open-meteo.com/v1/archive", q), timeout: 30)
        async let runsO = try? API.json(API.url("https://previous-runs-api.open-meteo.com/v1/forecast", p), timeout: 40)
        async let metarO = metarSeries(station)
        guard let to = await truthO, let truth = hourly(to), let ro = await runsO, let runs = hourly(ro) else { return ModelScores() }
        let metar = await metarO

        func era(_ k: String) -> [Int: Double] {
            var o: [Int: Double] = [:]
            for (i, t) in truth.times.enumerated() { if let v = truth.vals[k]?[safe: i] ?? nil { o[t] = v } }
            return o
        }
        func errors(_ field: String, _ obs: [Int: Double]) -> [String: Double] {
            let ob = runs.times.map { obs[$0] }
            var out: [String: Double] = [:]
            for m in catalog {
                let v = runs.vals["\(field)_previous_day1_\(m.id)"] ?? []
                let fc = runs.times.indices.map { v[safe: $0] ?? nil }
                if let e = WxCore.meanAbsError(fc, ob, minPairs: 120) { out[m.id] = e.mae }
            }
            return out
        }

        var s = ModelScores()
        var tErr = metar.temp.count >= 120 ? errors("temperature_2m", metar.temp) : [:]
        if tErr.isEmpty { tErr = errors("temperature_2m", era("temperature_2m")); s.tempSource = "ERA5" } else { s.tempSource = "METAR" }
        var wErr = metar.wind.count >= 120 ? errors("wind_speed_10m", metar.wind) : [:]
        if wErr.isEmpty { wErr = errors("wind_speed_10m", era("wind_speed_10m")) }
        s.temp = tErr; s.wind = wErr; s.rain = errors("precipitation", era("precipitation"))
        if !s.isEmpty { Disk.save(Cached(at: Date(), value: s), key) }
        return s
    }

    // MARK: Model details

    static func meta(modelID: String) async -> ModelMeta? {
        guard let domain = facts[modelID]?.domain,
              let u = URL(string: "https://api.open-meteo.com/data/\(domain)/static/meta.json"),
              let o = try? await API.json(u, timeout: 15) else { return nil }
        func n(_ k: String) -> Double? { (o[k] as? NSNumber)?.doubleValue }
        let run = n("last_run_initialisation_time") ?? n("last_run_availability_time")
        return ModelMeta(lastRun: run.map { Date(timeIntervalSince1970: $0) }, perDay: n("update_interval_seconds").flatMap { $0 > 0 ? Int((86_400 / $0).rounded()) : nil })
    }

    // MARK: Why the forecast changed

    /// The next 24 hours as forecast 3, 2, 1 and 0 days ago (oldest first): rain total and highest temperature.
    static func revisions(lat: Double, lon: Double) async -> (rain: [Double], tmax: [Double])? {
        let leads = ["_previous_day3", "_previous_day2", "_previous_day1", ""]
        var q = API.ll(lat, lon)
        q["hourly"] = leads.flatMap { ["precipitation\($0)", "temperature_2m\($0)"] }.joined(separator: ",")
        q["forecast_days"] = "2"
        guard let o = try? await API.json(API.url("https://previous-runs-api.open-meteo.com/v1/forecast", q), timeout: 25), let h = hourly(o) else { return nil }
        let now = Date().timeIntervalSince1970
        let idx = h.times.indices.filter { Double(h.times[$0]) >= now - 1800 && Double(h.times[$0]) < now + 86_400 }
        guard idx.count >= 12 else { return nil }
        var rain: [Double] = [], tmax: [Double] = []
        for lead in leads {
            let p = h.vals["precipitation\(lead)"] ?? [], t = h.vals["temperature_2m\(lead)"] ?? []
            rain.append(idx.reduce(0) { $0 + ((p[safe: $1] ?? nil) ?? 0) })
            guard let m = idx.compactMap({ t[safe: $0] ?? nil }).max() else { return nil }
            tmax.append(m)
        }
        return (rain, tmax)
    }
}
