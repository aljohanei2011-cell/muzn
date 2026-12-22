import Foundation

// Muzn 1.2 sources: official NCM warnings (CAP), satellite rain and thunderstorm cells (EUMETSAT),
// tropical cyclones (GDACS), weeks ahead (ECMWF EC46), sea state, past rain, wadis.

enum Services12 {
    // MARK: Official warnings

    private static func tag(_ s: String, _ t: String) -> String? {
        guard let a = s.range(of: "<\(t)>"), let b = s.range(of: "</\(t)>", range: a.upperBound..<s.endIndex) else { return nil }
        return String(s[a.upperBound..<b.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func tags(_ s: String, _ t: String) -> [String] {
        var out: [String] = [], r = s.startIndex..<s.endIndex
        while let a = s.range(of: "<\(t)>", range: r), let b = s.range(of: "</\(t)>", range: a.upperBound..<s.endIndex) {
            out.append(String(s[a.upperBound..<b.lowerBound])); r = b.upperBound..<s.endIndex
        }
        return out
    }

    private static let iso: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f }()

    static func parseCAP(_ x: String, id: String) -> Warning? {
        guard let info = tag(x, "info") else { return nil }
        let onset = (tag(info, "onset") ?? tag(info, "effective")).flatMap { iso.date(from: $0) } ?? Date()
        guard let expires = tag(info, "expires").flatMap({ iso.date(from: $0) }) else { return nil }
        let headline = tag(info, "headline") ?? ""
        let areas = tags(info, "area")
        let polys: [[Double]] = areas.flatMap { a in tags(a, "polygon").map { MuznCore.capPolygon($0).flatMap { [$0.lat, $0.lon] } } }
        return Warning(id: id, event: tag(info, "event") ?? "", headline: headline,
                       level: MuznCore.warningLevel(headline: headline, severity: tag(info, "severity") ?? ""),
                       area: areas.compactMap { tag($0, "areaDesc") }.joined(separator: "، "),
                       detail: tag(info, "description") ?? "", onset: onset, expires: expires, polygons: polys, web: tag(info, "web"))
    }

    /// Current warnings for the whole kingdom (cached per alert id; alerts never change once issued).
    /// `complete` is false when the list was read but some alerts in it could not be.
    static func warnings() async -> (list: [Warning], complete: Bool)? {
        guard let u = URL(string: "https://www.ncm.gov.sa/ar/cap-alerts"), let d = try? await API.get(u),
              let rss = String(data: d, encoding: .utf8) else { return nil }
        var cache: [String: Warning] = Disk.load("cap_cache.json") ?? [:]
        let items = tags(rss, "item").compactMap { it -> (String, String)? in
            guard let link = tag(it, "link") else { return nil }
            let id = (tag(it, "guid") ?? link).trimmingCharacters(in: CharacterSet(charactersIn: "{}"))
            return (id, link)
        }
        var complete = true
        await withTaskGroup(of: (Warning?, Bool).self) { g in
            for (id, link) in items where cache[id] == nil {
                g.addTask {
                    guard let u = URL(string: link), let d = try? await API.get(u, timeout: 15), let x = String(data: d, encoding: .utf8) else { return (nil, false) }
                    return (parseCAP(x, id: id), true)
                }
            }
            for await (w, ok) in g { if let w { cache[w.id] = w }; if !ok { complete = false } }
        }
        let now = Date()
        cache = cache.filter { $0.value.expires > now.addingTimeInterval(-3600) }
        Disk.save(cache, "cap_cache.json")
        let live = Set(items.map(\.0))
        let list = cache.values.filter { live.contains($0.id) && $0.expires > now }.sorted { $0.level != $1.level ? $0.level > $1.level : $0.onset < $1.onset }
        return (list, complete)
    }

    // MARK: EUMETSAT: satellite rain at a point, thunderstorm cells nearby

    /// True when the H SAF satellite rain estimate (H63, every 15 min) shows rain at the place.
    static func satelliteRain(lat: Double, lon: Double) async -> Bool? {
        let b = String(format: "%.3f,%.3f,%.3f,%.3f", lat - 0.06, lon - 0.06, lat + 0.06, lon + 0.06)
        let u = API.url("https://view.eumetsat.int/geoserver/ows", [
            "service": "WMS", "version": "1.3.0", "request": "GetFeatureInfo", "layers": "msg_iodc:h63", "query_layers": "msg_iodc:h63",
            "crs": "EPSG:4326", "bbox": b, "width": "5", "height": "5", "i": "2", "j": "2", "info_format": "application/json"])
        guard let o = try? await API.json(u, timeout: 15), let f = (o["features"] as? [[String: Any]])?.first,
              let p = f["properties"] as? [String: Any] else { return nil }
        let sum = ["RED_BAND", "GREEN_BAND", "BLUE_BAND"].compactMap { (p[$0] as? NSNumber)?.doubleValue }.reduce(0, +)
        return sum > 0
    }

    /// Rapidly Developing Thunderstorm cells (NWC SAF RDT) within ~250 km, nearest first.
    static func storms(lat: Double, lon: Double) async -> [StormNow] {
        let b = String(format: "%.2f,%.2f,%.2f,%.2f,urn:ogc:def:crs:EPSG::4326", lat - 2.3, lon - 2.5, lat + 2.3, lon + 2.5)
        let u = API.url("https://view.eumetsat.int/geoserver/ows", [
            "service": "WFS", "version": "2.0.0", "request": "GetFeature", "typeNames": "msg_fes:rdt", "bbox": b,
            "outputFormat": "application/json", "count": "60"])
        guard let o = try? await API.json(u, timeout: 20), let fs = o["features"] as? [[String: Any]] else { return [] }
        let newest = fs.compactMap { ($0["properties"] as? [String: Any])?["time"] as? String }.max()
        return fs.compactMap { f -> StormNow? in
            guard let p = f["properties"] as? [String: Any], newest == nil || (p["time"] as? String) == newest,
                  let c = centroid(f["geometry"] as? [String: Any]) else { return nil }
            let dir = (p["MvtDirecti"] as? NSNumber)?.doubleValue ?? 0
            let speed = ((p["MvtSpeed"] as? NSNumber)?.doubleValue ?? 0) * 3.6
            let km = MuznCore.distanceKm(c.lat, c.lon, lat, lon)
            return StormNow(lat: c.lat, lon: c.lon, dir: dir, speedKmh: speed,
                            minutes: MuznCore.stormArrival(cellLat: c.lat, cellLon: c.lon, dirDeg: dir, speedKmh: speed, lat: lat, lon: lon), km: km)
        }
        .sorted { $0.km < $1.km }
    }

    /// Centre of a GeoJSON (Multi)Polygon; coordinates are [lon, lat].
    private static func centroid(_ g: [String: Any]?) -> (lat: Double, lon: Double)? {
        guard let g, let coords = g["coordinates"] else { return nil }
        var pts: [[Double]] = []
        func walk(_ o: Any) {
            if let a = o as? [NSNumber], a.count >= 2 { pts.append([a[0].doubleValue, a[1].doubleValue]); return }
            if let a = o as? [Any] { a.forEach(walk) }
        }
        walk(coords)
        guard !pts.isEmpty else { return nil }
        let lon = pts.map { $0[0] }.reduce(0, +) / Double(pts.count), lat = pts.map { $0[1] }.reduce(0, +) / Double(pts.count)
        return (lat, lon)
    }

    // MARK: Tropical cyclones (GDACS)

    static func cyclones(lat: Double, lon: Double, withinKm: Double = 2200) async -> [Cyclone] {
        guard let u = URL(string: "https://www.gdacs.org/gdacsapi/api/events/geteventlist/SEARCH?eventlist=TC&alertlevel=Green;Orange;Red"),
              let o = try? await API.json(u, timeout: 20), let fs = o["features"] as? [[String: Any]] else { return [] }
        return fs.compactMap { f in
            guard let p = f["properties"] as? [String: Any], (p["iscurrent"] as? String) == "true",
                  let c = (f["geometry"] as? [String: Any])?["coordinates"] as? [NSNumber], c.count >= 2 else { return nil }
            let km = MuznCore.distanceKm(lat, lon, c[1].doubleValue, c[0].doubleValue)
            guard km <= withinKm else { return nil }
            let lvl = p["alertlevel"] as? String ?? "Green"
            return Cyclone(name: p["eventname"] as? String ?? "إعصار", level: lvl == "Red" ? "أحمر" : lvl == "Orange" ? "برتقالي" : "أخضر", km: km,
                           severity: (p["severitydata"] as? [String: Any])?["severity"].flatMap { ($0 as? NSNumber)?.doubleValue }.map { "رياح حتى \(Int($0)) كم/س" } ?? "",
                           country: p["country"] as? String ?? "")
        }
        .sorted { $0.km < $1.km }
    }

    // MARK: Weeks ahead, sea, past rain

    static func weeks(lat: Double, lon: Double) async -> [WeekOutlook] {
        var q = API.ll(lat, lon)
        q["weekly"] = "temperature_2m_anomaly,precipitation_anomaly"; q["models"] = "ecmwf_ec46"; q["forecast_days"] = "46"
        q["timeformat"] = "iso8601"
        guard let o = try? await API.json(API.url("https://seasonal-api.open-meteo.com/v1/seasonal", q), timeout: 25),
              let w = o["weekly"] as? [String: Any], let times = w["time"] as? [String] else { return [] }
        let t = API.nums(w["temperature_2m_anomaly"]), r = API.nums(w["precipitation_anomaly"])
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        let today = Calendar.current.startOfDay(for: Date())
        return times.enumerated().compactMap { i, s in
            guard let d = f.date(from: s), d.addingTimeInterval(6 * 86_400) >= today, let a = t[safe: i] ?? nil else { return nil }
            return WeekOutlook(start: d, tempAnomaly: a, rainAnomaly: (r[safe: i] ?? nil) ?? 0)
        }
    }

    static func sea(lat: Double, lon: Double) async -> SeaNow? {
        var q = API.ll(lat, lon)
        q["current"] = "wave_height,wave_period,sea_surface_temperature"
        guard let o = try? await API.json(API.url("https://marine-api.open-meteo.com/v1/marine", q), timeout: 15),
              let c = o["current"] as? [String: Any], let w = (c["wave_height"] as? NSNumber)?.doubleValue else { return nil }
        return SeaNow(wave: w, period: (c["wave_period"] as? NSNumber)?.doubleValue, water: (c["sea_surface_temperature"] as? NSNumber)?.doubleValue)
    }

    /// Rain that fell in the last 24 hours and 7 days (model analysis).
    static func pastRain(lat: Double, lon: Double) async -> (day: Double, week: Double)? {
        var q = API.ll(lat, lon)
        q["hourly"] = "precipitation"; q["past_days"] = "7"; q["forecast_days"] = "1"
        guard let o = try? await API.json(API.url("https://api.open-meteo.com/v1/forecast", q)), let h = o["hourly"] as? [String: Any] else { return nil }
        let t = API.ints(h["time"]), p = API.nums(h["precipitation"])
        let now = Date().timeIntervalSince1970
        var day = 0.0, week = 0.0
        for (i, ts) in t.enumerated() where Double(ts) <= now {
            let v = (p[safe: i] ?? nil) ?? 0
            week += v
            if Double(ts) > now - 86_400 { day += v }
        }
        return (day, week)
    }

    // MARK: Wadis

    private struct WadiWay { let name: Int; let pts: [(Double, Double)] }
    private static var wadiNames: [String] = []
    private static var wadiWays: [WadiWay] = []

    private static func loadWadis() {
        guard wadiWays.isEmpty, let url = Bundle.main.url(forResource: "wadis", withExtension: "bin"), let d = try? Data(contentsOf: url), d.count > 7 else { return }
        var o = 3
        func u16() -> Int { defer { o += 2 }; return Int(d[o]) | Int(d[o + 1]) << 8 }
        func u32() -> Int { defer { o += 4 }; return Int(d[o]) | Int(d[o + 1]) << 8 | Int(d[o + 2]) << 16 | Int(d[o + 3]) << 24 }
        let nNames = u32()
        var names: [String] = []
        for _ in 0..<nNames { let l = u16(); names.append(String(decoding: d[o..<(o + l)], as: UTF8.self)); o += l }
        let nWays = u32()
        var ways: [WadiWay] = []
        ways.reserveCapacity(nWays)
        for _ in 0..<nWays {
            let ni = u16(), n = u16()
            var pts: [(Double, Double)] = []
            for _ in 0..<n { let la = Double(u16()) / 2000 + 15, lo = Double(u16()) / 2000 + 33; pts.append((la, lo)) }
            ways.append(WadiWay(name: ni, pts: pts))
        }
        wadiNames = names; wadiWays = ways
    }

    /// Valleys within `radiusKm`, each scored by forecast rain over its points (only worth calling when rain is expected).
    static func wadis(lat: Double, lon: Double, radiusKm: Double = 20) async -> [WadiRisk] {
        loadWadis()
        var near: [Int: (km: Double, pts: [(Double, Double)])] = [:]
        for w in wadiWays {
            guard let d = w.pts.map({ MuznCore.distanceKm(lat, lon, $0.0, $0.1) }).min(), d <= radiusKm else { continue }
            if var e = near[w.name] { e.km = min(e.km, d); e.pts += w.pts; near[w.name] = e } else { near[w.name] = (d, w.pts) }
        }
        let top = near.sorted { $0.value.km < $1.value.km }.prefix(6)
        guard !top.isEmpty else { return [] }
        var lats: [String] = [], lons: [String] = [], owner: [Int] = []
        for (k, (_, v)) in top.enumerated() {
            for j in Set([0, v.pts.count / 2, v.pts.count - 1]).sorted() {
                lats.append(String(format: "%.3f", v.pts[j].0)); lons.append(String(format: "%.3f", v.pts[j].1)); owner.append(k)
            }
        }
        let q = ["latitude": lats.joined(separator: ","), "longitude": lons.joined(separator: ","), "hourly": "precipitation",
                 "forecast_hours": "24", "timezone": "GMT", "timeformat": "unixtime"]
        guard let d = try? await API.get(API.url("https://api.open-meteo.com/v1/forecast", q)) else { return [] }
        let root = try? JSONSerialization.jsonObject(with: d)
        let list: [[String: Any]] = (root as? [[String: Any]]) ?? ((root as? [String: Any]).map { [$0] } ?? [])
        var rain = [Double](repeating: 0, count: top.count)
        for (i, o) in list.enumerated() where i < owner.count {
            let s = API.nums((o["hourly"] as? [String: Any])?["precipitation"]).compactMap { $0 }.reduce(0, +)
            rain[owner[i]] = max(rain[owner[i]], s)
        }
        return top.enumerated().map { k, e in
            WadiRisk(name: wadiNames[safe: e.key] ?? "وادٍ", km: e.value.km, rain24: rain[k], level: MuznCore.wadiLevel(rain24: rain[k]))
        }
        .sorted { $0.level != $1.level ? $0.level > $1.level : $0.km < $1.km }
    }

    /// Muzn 2.1: wadis a route crosses (km = distance along the route), each scored by forecast rain at the crossing.
    static func routeWadis(_ line: [(lat: Double, lon: Double)]) async -> [WadiRisk] {
        let xs: [MuznCore.WadiCrossing] = await Task.detached(priority: .utility) {
            loadWadis()
            guard line.count >= 2, let first = line.first, let last = line.last else { return [] }
            // About one point per km keeps the search light on long trips.
            var route = [first]
            for p in line.dropFirst() where MuznCore.distanceKm(route[route.count - 1].lat, route[route.count - 1].lon, p.lat, p.lon) >= 1 { route.append(p) }
            if route[route.count - 1] != last { route.append(last) }
            let pad = 0.03
            let la = (route.map(\.lat).min()! - pad)...(route.map(\.lat).max()! + pad)
            let lo = (route.map(\.lon).min()! - pad)...(route.map(\.lon).max()! + pad)
            var cand: [String: [(Double, Double)]] = [:]
            for w in wadiWays {
                guard let name = wadiNames[safe: w.name], !name.isEmpty else { continue }
                for p in w.pts where la.contains(p.0) && lo.contains(p.1) { cand[name, default: []].append(p) }
            }
            return Array(MuznCore.routeWadiCrossings(route: route, wadis: cand.map { (name: $0.key, pts: $0.value) }, bufferKm: 1).prefix(12))
        }.value
        guard !xs.isEmpty else { return [] }
        let q = ["latitude": xs.map { String(format: "%.3f", $0.lat) }.joined(separator: ","),
                 "longitude": xs.map { String(format: "%.3f", $0.lon) }.joined(separator: ","),
                 "hourly": "precipitation", "forecast_hours": "24", "timezone": "GMT", "timeformat": "unixtime"]
        guard let d = try? await API.get(API.url("https://api.open-meteo.com/v1/forecast", q)) else { return [] }
        let root = try? JSONSerialization.jsonObject(with: d)
        let list: [[String: Any]] = (root as? [[String: Any]]) ?? ((root as? [String: Any]).map { [$0] } ?? [])
        return xs.enumerated().map { i, x in
            let r = i < list.count ? API.nums((list[i]["hourly"] as? [String: Any])?["precipitation"]).compactMap { $0 }.reduce(0, +) : 0
            return WadiRisk(name: x.name, km: x.km, rain24: r, level: MuznCore.wadiLevel(rain24: r))
        }
    }
}
