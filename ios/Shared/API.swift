import Foundation

/// Network basics and the main forecast request (Open-Meteo, free, no key). Shared by the app and its widget.
enum API {
    static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 20
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.httpAdditionalHeaders = ["User-Agent": "Muzn/1.0 (personal weather app)"]
        return URLSession(configuration: c)
    }()

    static func url(_ base: String, _ q: [String: String]) -> URL {
        var c = URLComponents(string: base)!
        c.queryItems = q.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        return c.url!
    }

    /// A brief failure (dropped connection, busy server) is tried again; being offline, or a long request that timed out, is not.
    static func get(_ url: URL, timeout: TimeInterval = 20, retry: Bool = true) async throws -> Data {
        var r = URLRequest(url: url); r.timeoutInterval = timeout
        var attempt = 0
        while true {
            var status = 0
            var failure: Error = URLError(.badServerResponse)
            do {
                let (d, resp) = try await session.data(for: r)
                status = (resp as? HTTPURLResponse)?.statusCode ?? 0
                if (200..<300).contains(status) { return d }
            } catch {
                failure = error
                let code = (error as? URLError)?.code
                if error is CancellationError || code == .cancelled || code == .notConnectedToInternet || (code == .timedOut && timeout > 20) { throw error }
            }
            guard retry, let wait = MuznCore.retryDelayMs(status: status, attempt: attempt) else { throw failure }
            try await Task.sleep(nanoseconds: UInt64(wait) * 1_000_000)
            attempt += 1
        }
    }

    static func json(_ url: URL, timeout: TimeInterval = 20) async throws -> [String: Any] {
        guard let o = try JSONSerialization.jsonObject(with: try await get(url, timeout: timeout)) as? [String: Any] else { throw URLError(.cannotParseResponse) }
        return o
    }

    static func ll(_ lat: Double, _ lon: Double) -> [String: String] {
        ["latitude": String(format: "%.4f", lat), "longitude": String(format: "%.4f", lon), "timezone": "auto", "timeformat": "unixtime"]
    }

    // MARK: Parsing helpers

    static func nums(_ o: Any?) -> [Double?] { (o as? [Any])?.map { ($0 as? NSNumber)?.doubleValue } ?? [] }
    static func ints(_ o: Any?) -> [Int] { (o as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue } ?? [] }
    static func date(_ t: Int) -> Date { Date(timeIntervalSince1970: TimeInterval(t)) }

    // MARK: Forecast

    static func forecast(lat: Double, lon: Double, days: Int = 10) async throws -> Forecast {
        var q = ll(lat, lon)
        q["current"] = "temperature_2m,apparent_temperature,relative_humidity_2m,dew_point_2m,weather_code,is_day,wind_speed_10m,wind_gusts_10m,wind_direction_10m,precipitation,uv_index,visibility"
        q["minutely_15"] = "precipitation"
        q["forecast_minutely_15"] = "24"
        q["hourly"] = "temperature_2m,apparent_temperature,precipitation_probability,precipitation,weather_code,is_day,wind_speed_10m,wind_gusts_10m,uv_index,relative_humidity_2m,cape,visibility,shortwave_radiation,direct_normal_irradiance,diffuse_radiation,pressure_msl"
        q["daily"] = "weather_code,temperature_2m_max,temperature_2m_min,precipitation_sum,precipitation_probability_max,wind_gusts_10m_max,uv_index_max,sunrise,sunset"
        q["past_days"] = "1"
        q["forecast_days"] = String(days)
        let o = try await json(url("https://api.open-meteo.com/v1/forecast", q))
        guard let c = o["current"] as? [String: Any], let h = o["hourly"] as? [String: Any], let d = o["daily"] as? [String: Any] else {
            throw URLError(.cannotParseResponse)
        }
        func n(_ k: String) -> Double? { (c[k] as? NSNumber)?.doubleValue }
        let current = Current(time: date((c["time"] as? NSNumber)?.intValue ?? 0), temp: n("temperature_2m") ?? 0,
                              feels: n("apparent_temperature") ?? n("temperature_2m") ?? 0, humidity: n("relative_humidity_2m") ?? 0,
                              dew: n("dew_point_2m") ?? 0, code: Int(n("weather_code") ?? 0), isDay: (n("is_day") ?? 1) > 0,
                              wind: n("wind_speed_10m") ?? 0, gust: n("wind_gusts_10m") ?? 0, windDir: n("wind_direction_10m") ?? 0,
                              precip: n("precipitation") ?? 0, uv: n("uv_index") ?? 0, visibility: n("visibility"))

        let ht = ints(h["time"])
        let temp = nums(h["temperature_2m"]), feels = nums(h["apparent_temperature"]), prob = nums(h["precipitation_probability"])
        let pr = nums(h["precipitation"]), code = nums(h["weather_code"]), day = nums(h["is_day"]), wind = nums(h["wind_speed_10m"])
        let gust = nums(h["wind_gusts_10m"]), uv = nums(h["uv_index"]), rh = nums(h["relative_humidity_2m"]), cape = nums(h["cape"])
        let vis = nums(h["visibility"]), sw = nums(h["shortwave_radiation"]), dni = nums(h["direct_normal_irradiance"]), dhi = nums(h["diffuse_radiation"])
        let pmsl = nums(h["pressure_msl"])
        var hours: [Hour] = []
        for (i, t) in ht.enumerated() {
            guard let tv = temp[safe: i] ?? nil else { continue }
            hours.append(Hour(time: date(t), temp: tv, feels: (feels[safe: i] ?? nil) ?? tv, precip: (pr[safe: i] ?? nil) ?? 0,
                              prob: (prob[safe: i] ?? nil) ?? 0, code: Int((code[safe: i] ?? nil) ?? 0), isDay: ((day[safe: i] ?? nil) ?? 1) > 0,
                              wind: (wind[safe: i] ?? nil) ?? 0, gust: (gust[safe: i] ?? nil) ?? 0, uv: (uv[safe: i] ?? nil) ?? 0,
                              humidity: (rh[safe: i] ?? nil) ?? 0, cape: (cape[safe: i] ?? nil) ?? 0, visibility: vis[safe: i] ?? nil,
                              sw: sw[safe: i] ?? nil, dni: dni[safe: i] ?? nil, dhi: dhi[safe: i] ?? nil, pressure: pmsl[safe: i] ?? nil))
        }

        var quarters: [Quarter] = []
        if let m = o["minutely_15"] as? [String: Any] {
            let mp = nums(m["precipitation"])
            for (i, t) in ints(m["time"]).enumerated() { quarters.append(Quarter(time: date(t), precip: (mp[safe: i] ?? nil) ?? 0)) }
        }

        let dt = ints(d["time"])
        let dc = nums(d["weather_code"]), mx = nums(d["temperature_2m_max"]), mn = nums(d["temperature_2m_min"])
        let ps = nums(d["precipitation_sum"]), pp = nums(d["precipitation_probability_max"]), dg = nums(d["wind_gusts_10m_max"])
        let du = nums(d["uv_index_max"]), sr = nums(d["sunrise"]), ss = nums(d["sunset"])
        var days: [Day] = []
        for (i, t) in dt.enumerated() {
            guard let a = mx[safe: i] ?? nil, let b = mn[safe: i] ?? nil else { continue }
            days.append(Day(date: date(t), code: Int((dc[safe: i] ?? nil) ?? 0), tMax: a, tMin: b, precip: (ps[safe: i] ?? nil) ?? 0,
                            prob: (pp[safe: i] ?? nil) ?? 0, gust: (dg[safe: i] ?? nil) ?? 0, uv: (du[safe: i] ?? nil) ?? 0,
                            sunrise: (sr[safe: i] ?? nil).map { Date(timeIntervalSince1970: $0) },
                            sunset: (ss[safe: i] ?? nil).map { Date(timeIntervalSince1970: $0) }))
        }
        guard !hours.isEmpty, !days.isEmpty else { throw URLError(.cannotParseResponse) }
        return Forecast(current: current, hours: hours, quarters: quarters, days: days, fetchedAt: Date(), tz: o["timezone"] as? String)
    }
}

// MARK: - Sentences built from a forecast (shared by app and widget)

enum Read {
    /// Rain/lightning/gust/dust sentence for the next six hours.
    static func now(_ f: Forecast, dustLevel: Int, now: Date = Date()) -> String {
        let end = now.addingTimeInterval(6 * 3600)
        let qs = f.quarters.filter { $0.time >= now.addingTimeInterval(-900) && $0.time <= end }
        var slots: [(min: Double, mmh: Double)] = qs.map { ($0.time.timeIntervalSince(now) / 60, $0.precip * 4) }
        let lastQ = qs.last?.time ?? now
        slots += f.hours.filter { $0.time > lastQ && $0.time <= end }.map { ($0.time.timeIntervalSince(now) / 60, $0.precip) }
        if f.current.precip >= 0.1 { slots.append((0, max(f.current.precip, 0.2))) }
        let next3 = f.futureHours.prefix(3)
        return WxCore.nowSentence(spell: WxCore.rainSpell(slots), lightning: next3.map(\.lightning).max() ?? 0,
                                  gustKmh: next3.map(\.gust).max() ?? f.current.gust, dust: dustLevel, ar: true)
    }

    /// Next two hours, 15-minute steps, mm per hour.
    static func nextTwoHours(_ f: Forecast, now: Date = Date()) -> [Double] {
        let q = f.quarters.filter { $0.time >= now.addingTimeInterval(-450) }.prefix(8).map { $0.precip * 4 }
        if q.count == 8 { return Array(q) }
        let h = f.hours.filter { $0.time >= now.addingTimeInterval(-1800) }.prefix(2).map { $0.precip }
        return (0..<8).map { i in h[safe: i / 4] ?? 0 }
    }

    /// The first rain spell in the next six hours, if any (start, end, peak).
    static func spell(_ f: Forecast, now: Date = Date()) -> WxCore.RainSpell? {
        let end = now.addingTimeInterval(6 * 3600)
        let qs = f.quarters.filter { $0.time >= now.addingTimeInterval(-900) && $0.time <= end }
        var slots: [(min: Double, mmh: Double)] = qs.map { ($0.time.timeIntervalSince(now) / 60, $0.precip * 4) }
        let lastQ = qs.last?.time ?? now
        slots += f.hours.filter { $0.time > lastQ && $0.time <= end }.map { ($0.time.timeIntervalSince(now) / 60, $0.precip) }
        if f.current.precip >= 0.1 { slots.append((0, max(f.current.precip, 0.2))) }
        return WxCore.rainSpell(slots)
    }
}
