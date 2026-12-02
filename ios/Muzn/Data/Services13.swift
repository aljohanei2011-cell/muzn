import Foundation
import UIKit

/// Muzn 1.3 requests: tide, nearby lightning, records for the day, yesterday's check and road weather.
/// Each fails quietly (the card that needs it stays hidden).
enum Services13 {

    // MARK: Tide (Open-Meteo Marine)

    static func tide(lat: Double, lon: Double) async -> TideInfo? {
        var q = API.ll(lat, lon)
        q["hourly"] = "sea_level_height_msl"
        q["forecast_days"] = "3"
        guard let o = try? await API.json(API.url("https://marine-api.open-meteo.com/v1/marine", q), timeout: 25),
              let h = o["hourly"] as? [String: Any] else { return nil }
        let times = API.ints(h["time"]).map { Double($0) }
        let levels = API.nums(h["sea_level_height_msl"])
        guard levels.contains(where: { $0 != nil }) else { return nil }
        let now = Date().timeIntervalSince1970
        let ex = MuznCore.tideExtremes(times: times, levels: levels).filter { $0.time >= now - 3600 && $0.time <= now + 36 * 3600 }
        guard !ex.isEmpty else { return nil }
        let nearest = times.indices.min { abs(times[$0] - now) < abs(times[$1] - now) }
        let level = nearest.flatMap { levels[safe: $0] ?? nil }
        let next = ex.first { $0.time > now }
        return TideInfo(extremes: ex.prefix(4).map { TideEx(time: Date(timeIntervalSince1970: $0.time), level: $0.level, high: $0.high) },
                        level: level, rising: next.map { $0.high })
    }

    // MARK: Lightning near the place (MTG Lightning Imager, last frames)

    private static func litPixels(_ data: Data) -> (lit: [(x: Int, y: Int)], w: Int, h: Int)? {
        guard let src = UIImage(data: data)?.cgImage else { return nil }
        let w = src.width, h = src.height
        guard w > 0, h > 0 else { return nil }
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        let ok = buf.withUnsafeMutableBytes { b -> Bool in
            guard let ctx = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(src, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }
        var lit: [(x: Int, y: Int)] = []
        for y in 0..<h { for x in 0..<w where buf[(y * w + x) * 4 + 3] > 40 { lit.append((x, y)) } }
        // An image that is lit everywhere has no transparent background: not usable.
        return lit.count > w * h / 2 ? nil : (lit, w, h)
    }

    /// Distance (km) to the nearest flash within about 100 km in the last half hour, and how old that frame is.
    static func lightning(lat: Double, lon: Double) async -> (km: Double, ageMin: Int)? {
        let dLat = 0.9, dLon = 0.9 / max(0.2, cos(lat * .pi / 180))
        let south = lat - dLat, north = lat + dLat, west = lon - dLon, east = lon + dLon
        let bbox = String(format: "%.4f,%.4f,%.4f,%.4f", south, west, north, east)
        let step: TimeInterval = 10 * 60
        let latest = floor(Date().addingTimeInterval(-20 * 60).timeIntervalSince1970 / step) * step
        let iso = DateFormatter()
        iso.locale = Locale(identifier: "en_US_POSIX"); iso.timeZone = TimeZone(identifier: "UTC"); iso.dateFormat = "yyyy-MM-dd'T'HH:mm:00.000'Z'"
        let frames = (0..<3).map { Date(timeIntervalSince1970: latest - Double($0) * step) }
        var best: (km: Double, ageMin: Int)? = nil
        await withTaskGroup(of: (Double, Int)?.self) { g in
            for t in frames {
                let url = API.url(SatelliteService.base, [
                    "service": "WMS", "version": "1.3.0", "request": "GetMap", "layers": SatProduct.lightning.layer, "styles": "",
                    "crs": "EPSG:4326", "bbox": bbox, "width": "90", "height": "90", "format": "image/png", "transparent": "true",
                    "time": iso.string(from: t),
                ])
                g.addTask {
                    guard let data = try? await API.get(url, timeout: 25), let px = litPixels(data),
                          let km = MuznCore.nearestFlashKm(lit: px.lit, width: px.w, height: px.h, north: north, south: south, east: east, west: west, lat: lat, lon: lon)
                    else { return nil }
                    return (km, max(0, Int(Date().timeIntervalSince(t) / 60)))
                }
            }
            for await r in g { if let r, best == nil || r.0 < best!.km { best = (r.0, r.1) } }
        }
        return best
    }

    // MARK: Records for today's date (ERA5 since 1996, cached for 90 days)

    private struct Archive: Codable {
        var dates: [String]
        var tMax: [Double?]
        var tMin: [Double?]
        var precip: [Double?]
    }

    static func records(lat: Double, lon: Double) async -> String? {
        let key = String(format: "archive_%.2f_%.2f.json", lat, lon)
        var arc: Archive? = nil
        if let c: Cached<Archive> = Disk.load(key), Date().timeIntervalSince(c.at) < 90 * 86_400 { arc = c.value }
        if arc == nil {
            let y = Calendar.current.component(.year, from: Date()) - 1
            var q = API.ll(lat, lon)
            q["timeformat"] = "iso8601"
            q["start_date"] = "1996-01-01"; q["end_date"] = "\(y)-12-31"
            q["daily"] = "temperature_2m_max,temperature_2m_min,precipitation_sum"
            guard let o = try? await API.json(API.url("https://archive-api.open-meteo.com/v1/archive", q), timeout: 40),
                  let d = o["daily"] as? [String: Any], let dates = d["time"] as? [String] else { return nil }
            let a = Archive(dates: dates, tMax: API.nums(d["temperature_2m_max"]), tMin: API.nums(d["temperature_2m_min"]), precip: API.nums(d["precipitation_sum"]))
            Disk.save(Cached(at: Date(), value: a), key)
            arc = a
        }
        guard let a = arc else { return nil }
        let c = Calendar.current.dateComponents([.month, .day], from: Date())
        guard let r = MuznCore.dayRecords(dates: a.dates, tMax: a.tMax, tMin: a.tMin, precip: a.precip, month: c.month ?? 1, day: c.day ?? 1) else { return nil }
        return MuznCore.recordsSentence(r)
    }

    // MARK: Yesterday: what we forecast and what the station measured

    /// Highest temperature the airport station reported yesterday (needs at least eight reports).
    static func yesterdayMax(station: String) async -> Double? {
        guard let u = URL(string: "https://aviationweather.gov/api/data/metar?ids=\(station)&format=json&hours=48"),
              let d = try? await API.get(u, timeout: 25), let arr = (try? JSONSerialization.jsonObject(with: d)) as? [[String: Any]] else { return nil }
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date().addingTimeInterval(-86_400)), end = cal.startOfDay(for: Date())
        let temps = arr.compactMap { m -> Double? in
            guard let t = (m["obsTime"] as? NSNumber)?.doubleValue, let v = (m["temp"] as? NSNumber)?.doubleValue else { return nil }
            let date = Date(timeIntervalSince1970: t)
            return date >= start && date < end ? v : nil
        }
        return temps.count >= 8 ? temps.max() : nil
    }

    static func verify(place: Place, station: String?) async -> String? {
        let ud = UserDefaults.standard
        let ck = "verify|\(place.id)|\(Verify.dayKey(Date()))"
        if let s = ud.string(forKey: ck) { return s }
        guard let st = station, let fc = Verify.forecastMax(place: place, day: Date().addingTimeInterval(-86_400)),
              let obs = await yesterdayMax(station: st) else { return nil }
        let s = MuznCore.verifySentence(fcMax: fc, obsMax: obs)
        ud.set(s, forKey: ck)
        return s
    }

    // MARK: Road weather (OSRM route, then one Open-Meteo request for every stop)

    struct RouteLine {
        var line: [(lat: Double, lon: Double)]
        var km: Double
        var seconds: Double
    }

    static func route(from a: Place, to b: Place) async -> RouteLine? {
        let s = String(format: "https://router.project-osrm.org/route/v1/driving/%.5f,%.5f;%.5f,%.5f?overview=simplified&geometries=geojson", a.lon, a.lat, b.lon, b.lat)
        guard let u = URL(string: s), let o = try? await API.json(u, timeout: 25),
              let r = (o["routes"] as? [[String: Any]])?.first, let g = r["geometry"] as? [String: Any], let cs = g["coordinates"] as? [[Double]],
              cs.count >= 2, let dist = (r["distance"] as? NSNumber)?.doubleValue, let dur = (r["duration"] as? NSNumber)?.doubleValue else { return nil }
        let line: [(lat: Double, lon: Double)] = cs.compactMap { c in c.count >= 2 ? (lat: c[1], lon: c[0]) : nil }
        return RouteLine(line: line, km: dist / 1000, seconds: dur)
    }

    private static func list(_ d: Data) -> [[String: Any]] {
        let root = try? JSONSerialization.jsonObject(with: d)
        return (root as? [[String: Any]]) ?? ((root as? [String: Any]).map { [$0] } ?? [])
    }

    /// The weather at each stop at the moment the driver is expected to be there.
    static func roadWeather(_ route: RouteLine, start: Date) async -> [RoadPoint]? {
        let pts = MuznCore.routePoints(route.line, durationSec: route.seconds)
        guard pts.count >= 2 else { return nil }
        let lats = pts.map { String(format: "%.3f", $0.lat) }.joined(separator: ",")
        let lons = pts.map { String(format: "%.3f", $0.lon) }.joined(separator: ",")
        let base: [String: String] = ["latitude": lats, "longitude": lons, "timezone": "GMT", "timeformat": "unixtime", "forecast_days": "4"]
        var wq = base
        wq["hourly"] = "precipitation,wind_gusts_10m,visibility,weather_code,cape,precipitation_probability,temperature_2m"
        var dq = base
        dq["hourly"] = "dust"
        guard let wd = try? await API.get(API.url("https://api.open-meteo.com/v1/forecast", wq), timeout: 40) else { return nil }
        let dd = try? await API.get(API.url("https://air-quality-api.open-meteo.com/v1/air-quality", dq), timeout: 30)
        let weather = list(wd), dust = dd.map(list) ?? []
        guard weather.count == pts.count else { return nil }
        var out: [RoadPoint] = []
        for (i, p) in pts.enumerated() {
            guard let h = weather[i]["hourly"] as? [String: Any] else { continue }
            let t = API.ints(h["time"])
            let target = start.timeIntervalSince1970 + p.etaSec
            guard let k = t.indices.min(by: { abs(Double(t[$0]) - target) < abs(Double(t[$1]) - target) }), abs(Double(t[k]) - target) <= 5400 else { continue }
            func v(_ key: String) -> Double? { API.nums(h[key])[safe: k] ?? nil }
            var dustLevel = 0
            if let dh = dust[safe: i]?["hourly"] as? [String: Any] {
                let dt = API.ints(dh["time"])
                if let j = dt.firstIndex(of: t[k]), let dv = API.nums(dh["dust"])[safe: j] ?? nil { dustLevel = MuznCore.dustLevel(dv) }
            }
            let precip = v("precipitation") ?? 0
            let lightning = MuznCore.lightningLevel(code: Int(v("weather_code") ?? 0), cape: v("cape") ?? 0, prob: v("precipitation_probability") ?? 0, precip: precip)
            let r = MuznCore.routeLevel(precip: precip, gust: v("wind_gusts_10m") ?? 0, visibility: v("visibility"), dust: dustLevel, lightning: lightning)
            out.append(RoadPoint(km: p.km, lat: p.lat, lon: p.lon, eta: start.addingTimeInterval(p.etaSec), level: r.level, reasons: r.reasons, temp: v("temperature_2m") ?? 0))
        }
        return out.count >= 2 ? out : nil
    }
}

/// Day-ahead forecasts we keep so tomorrow can say how right they were.
enum Verify {
    private static let key = "fcLog"

    static func dayKey(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }

    /// Remember the highest temperature forecast for tomorrow (the last forecast made before the day wins).
    static func record(place: Place, forecast f: Forecast) {
        guard let tomorrow = f.days.first(where: { Calendar.current.isDateInTomorrow($0.date) }) else { return }
        var log = (UserDefaults.standard.dictionary(forKey: key) as? [String: Double]) ?? [:]
        log["\(place.id)|\(dayKey(tomorrow.date))"] = tomorrow.tMax
        let cutoff = dayKey(Date().addingTimeInterval(-10 * 86_400))
        log = log.filter { (String($0.key.split(separator: "|").last ?? "")) >= cutoff }
        UserDefaults.standard.set(log, forKey: key)
    }

    static func forecastMax(place: Place, day: Date) -> Double? {
        ((UserDefaults.standard.dictionary(forKey: key) as? [String: Double]) ?? [:])["\(place.id)|\(dayKey(day))"]
    }
}
