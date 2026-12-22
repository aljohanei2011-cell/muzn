import Foundation

/// Pure rules behind Muzn's extra weather features (no UI, no networking). Mirrored in
/// muzn/android/.../core/MuznCore.kt and tested on both platforms (muzn/Tests).
enum MuznCore {

    // MARK: Levels

    /// 0 none … 3 high. Thunderstorm codes and instability (CAPE) decide it.
    static func lightningLevel(code: Int, cape: Double, prob: Double, precip: Double) -> Int {
        if code >= 95 { return cape >= 1500 ? 3 : 2 }
        if cape >= 1500 && (prob >= 30 || precip > 0.2) { return 2 }
        if cape >= 800 && (prob >= 20 || precip > 0) { return 1 }
        return 0
    }

    /// CAMS surface dust (µg/m³) → 0 none … 3 high. CAMS runs high over Arabia, so the scale is set for it.
    static func dustLevel(_ ugm3: Double) -> Int {
        if ugm3 < 300 { return 0 }
        if ugm3 < 800 { return 1 }
        if ugm3 < 2000 { return 2 }
        return 3
    }

    static func dustText(_ level: Int) -> String {
        ["لا يوجد", "خفيف", "غبار مثار", "عاصفة غبار"][max(0, min(3, level))]
    }

    // MARK: Compared with normal

    /// Day of a non-leap year (29 February counts as 28 February).
    static func dayOfYear(month: Int, day: Int) -> Int {
        let cum = [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334]
        return cum[max(1, min(12, month)) - 1] + min(day, month == 2 ? 28 : 31)
    }

    static func circularGap(_ a: Int, _ b: Int) -> Int { let d = abs(a - b); return min(d, 365 - d) }

    struct Normal: Equatable {
        var tMax: Double
        var tMin: Double
        /// Share of days with at least 1 mm.
        var rainChance: Double
        var years: Int
    }

    /// Climate normal for a calendar day from daily history ("yyyy-MM-dd"): every day within
    /// `window` days of it, in every year. Nil with fewer than 5 years.
    static func normal(dates: [String], tMax: [Double?], tMin: [Double?], precip: [Double?], month: Int, day: Int, window: Int = 7) -> Normal? {
        let target = dayOfYear(month: month, day: day)
        var hi = 0.0, lo = 0.0, nT = 0, wet = 0, nP = 0
        var years = Set<Substring>()
        for (i, d) in dates.enumerated() {
            let p = d.split(separator: "-")
            guard p.count == 3, let m = Int(p[1]), let dd = Int(p[2]) else { continue }
            guard circularGap(dayOfYear(month: m, day: dd), target) <= window else { continue }
            years.insert(p[0])
            if let a = tMax[safe: i] ?? nil, let b = tMin[safe: i] ?? nil { hi += a; lo += b; nT += 1 }
            if let r = precip[safe: i] ?? nil { nP += 1; if r >= 1 { wet += 1 } }
        }
        guard years.count >= 5, nT > 0 else { return nil }
        return Normal(tMax: hi / Double(nT), tMin: lo / Double(nT), rainChance: nP > 0 ? Double(wet) / Double(nP) : 0, years: years.count)
    }

    /// Normals for every day of the year (index 0 = 1 January) in one pass over the history.
    static func normalsTable(dates: [String], tMax: [Double?], tMin: [Double?], precip: [Double?], window: Int = 7) -> [Normal?] {
        var hi = [Double](repeating: 0, count: 365), lo = hi, nT = [Int](repeating: 0, count: 365), wet = nT, nP = nT
        var years = [Set<Int>](repeating: [], count: 365)
        for (i, d) in dates.enumerated() {
            let p = d.split(separator: "-")
            guard p.count == 3, let y = Int(p[0]), let m = Int(p[1]), let dd = Int(p[2]) else { continue }
            let doy = dayOfYear(month: m, day: dd)
            let a = tMax[safe: i] ?? nil, b = tMin[safe: i] ?? nil, r = precip[safe: i] ?? nil
            for k in -window...window {
                let j = ((doy - 1 + k) % 365 + 365) % 365
                years[j].insert(y)
                if let a, let b { hi[j] += a; lo[j] += b; nT[j] += 1 }
                if let r { nP[j] += 1; if r >= 1 { wet[j] += 1 } }
            }
        }
        return (0..<365).map { j in
            guard years[j].count >= 5, nT[j] > 0 else { return nil }
            return Normal(tMax: hi[j] / Double(nT[j]), tMin: lo[j] / Double(nT[j]),
                          rainChance: nP[j] > 0 ? Double(wet[j]) / Double(nP[j]) : 0, years: years[j].count)
        }
    }

    /// "أحرّ من المعتاد لهذا اليوم بـ 4°" / "أبرد من المعتاد…" / "قريبة من المعتاد لهذا اليوم".
    static func normalSentence(value: Double, normal: Double) -> String {
        let d = value - normal
        if abs(d) < 1.5 { return "قريبة من المعتاد لهذا اليوم" }
        let n = Int(abs(d).rounded())
        return d > 0 ? "أحرّ من المعتاد لهذا اليوم بـ \(n)°" : "أبرد من المعتاد لهذا اليوم بـ \(n)°"
    }

    /// "أبرد من أمس بـ 3°" / "أحرّ من أمس بـ 2°" / "مثل أمس".
    static func yesterdaySentence(today: Double, yesterday: Double) -> String {
        let d = today - yesterday
        if abs(d) < 1 { return "مثل أمس تقريباً" }
        let n = Int(abs(d).rounded())
        return d > 0 ? "أحرّ من أمس بـ \(n)°" : "أبرد من أمس بـ \(n)°"
    }

    // MARK: Odds from ensembles

    /// Linear-interpolated quantile (q 0…1) of unsorted values.
    static func quantile(_ v: [Double], _ q: Double) -> Double {
        let s = v.sorted()
        guard !s.isEmpty else { return .nan }
        let x = q * Double(s.count - 1)
        let i = Int(x.rounded(.down)), f = x - Double(i)
        return i + 1 < s.count ? s[i] + (s[i + 1] - s[i]) * f : s[i]
    }

    static func share(_ v: [Double], atLeast t: Double) -> Double {
        v.isEmpty ? 0 : Double(v.filter { $0 >= t }.count) / Double(v.count)
    }

    struct DayOdds: Equatable {
        var rain: Double        // ≥ 1 mm
        var heavy: Double       // ≥ 10 mm
        var tLo: Double, tMid: Double, tHi: Double   // max temperature, 10th / 50th / 90th percentile
        var members: Int
    }

    /// One day across ensemble members (one value per member; nil where a member has no data).
    static func odds(precip: [Double?], tMax: [Double?]) -> DayOdds? {
        let p = precip.compactMap { $0 }, t = tMax.compactMap { $0 }
        guard p.count >= 5, t.count >= 5 else { return nil }
        return DayOdds(rain: share(p, atLeast: 1), heavy: share(p, atLeast: 10),
                       tLo: quantile(t, 0.1), tMid: quantile(t, 0.5), tHi: quantile(t, 0.9), members: min(p.count, t.count))
    }

    /// "فرصة تجاوز 45°: 30%" style, as a whole percent rounded to 5.
    static func percent(_ f: Double) -> Int { Int((f * 20).rounded()) * 5 }

    // MARK: Popular seasons (Najdi calendar, approximate: sources differ by a day)

    struct Season: Equatable {
        let name: String
        let month: Int
        let day: Int
        let days: Int
        let note: String
    }

    static let seasons: [Season] = [
        Season(name: "الوسم", month: 10, day: 16, days: 52, note: "موسم أمطار الخريف ونبات الأرض"),
        Season(name: "المربعانية", month: 12, day: 7, days: 39, note: "بداية شدة البرد وطول الليل"),
        Season(name: "الشبط", month: 1, day: 15, days: 26, note: "برد قارس ورياح باردة"),
        Season(name: "العقارب", month: 2, day: 10, days: 39, note: "انتقال من البرد إلى الاعتدال، مع تقلبات"),
        Season(name: "الحميمين", month: 3, day: 21, days: 26, note: "اعتدال الربيع وبداية الدفء"),
        Season(name: "الذراعين", month: 4, day: 16, days: 26, note: "دفء متزايد وأمطار رعدية أحياناً"),
        Season(name: "الثريا", month: 5, day: 12, days: 39, note: "التحول نحو الصيف"),
        Season(name: "التويبع", month: 6, day: 20, days: 13, note: "ارتفاع الحرارة"),
        Season(name: "الجوزاء", month: 7, day: 3, days: 26, note: "اشتداد الحر"),
        Season(name: "المرزم", month: 7, day: 29, days: 13, note: "حر شديد"),
        Season(name: "الكليبين", month: 8, day: 11, days: 13, note: "آخر شدة الحر"),
        Season(name: "سهيل", month: 8, day: 24, days: 53, note: "انكسار الحر تدريجياً وبرودة الليل"),
    ]

    struct SeasonNow: Equatable {
        let season: Season
        /// 1-based day within the season.
        let dayIndex: Int
        let next: Season
        let daysToNext: Int
    }

    static func season(month: Int, day: Int) -> SeasonNow {
        let doy = dayOfYear(month: month, day: day)
        var best = 0, bestAgo = Int.max
        for (i, s) in seasons.enumerated() {
            let ago = (doy - dayOfYear(month: s.month, day: s.day) + 365) % 365
            if ago < bestAgo { bestAgo = ago; best = i }
        }
        let s = seasons[best], n = seasons[(best + 1) % seasons.count]
        return SeasonNow(season: s, dayIndex: bestAgo + 1, next: n, daysToNext: s.days - bestAgo)
    }

    // MARK: Nearest observing station

    static func distanceKm(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let r = 6371.0, p = Double.pi / 180
        let a = sin((lat2 - lat1) * p / 2), b = sin((lon2 - lon1) * p / 2)
        let h = a * a + cos(lat1 * p) * cos(lat2 * p) * b * b
        return 2 * r * asin(min(1, sqrt(h)))
    }

    struct Station: Equatable { let id: String; let name: String; let lat: Double; let lon: Double }

    /// Closest station within `maxKm`, with its distance.
    static func nearest(_ stations: [Station], lat: Double, lon: Double, maxKm: Double = 80) -> (station: Station, km: Double)? {
        stations.map { ($0, distanceKm(lat, lon, $0.lat, $0.lon)) }.filter { $0.1 <= maxKm }.min { $0.1 < $1.1 }
    }

    /// Relative humidity (%) from temperature and dew point (Magnus).
    static func humidity(temp: Double, dew: Double) -> Double {
        let a = 17.625, b = 243.04
        return min(100, 100 * exp(a * dew / (b + dew) - a * temp / (b + temp)))
    }

    /// "الرياح 120° · 4 كم/س"; knots in, km/h out.
    static func knotsToKmh(_ kt: Double) -> Double { kt * 1.852 }

    // MARK: Heat stress

    /// Heat index (°C) from air temperature and relative humidity (NOAA, Rothfusz with adjustments).
    /// Below 27 °C it is the temperature itself.
    static func heatIndex(temp: Double, rh: Double) -> Double {
        guard temp >= 27 else { return temp }
        let t = temp * 9 / 5 + 32
        var hi = 0.5 * (t + 61 + (t - 68) * 1.2 + rh * 0.094)
        if (hi + t) / 2 >= 80 {
            hi = -42.379 + 2.04901523 * t + 10.14333127 * rh - 0.22475541 * t * rh - 0.00683783 * t * t
                - 0.05481717 * rh * rh + 0.00122874 * t * t * rh + 0.00085282 * t * rh * rh - 0.00000199 * t * t * rh * rh
            if rh < 13 && t >= 80 && t <= 112 { hi -= (13 - rh) / 4 * sqrt((17 - abs(t - 95)) / 17) }
            if rh > 85 && t >= 80 && t <= 87 { hi += (rh - 85) / 10 * (87 - t) / 5 }
        }
        return (hi - 32) * 5 / 9
    }

    /// 0 none, 1 caution (27–32), 2 extreme caution (32–41), 3 danger (41–54), 4 extreme danger.
    static func heatLevel(_ hi: Double) -> Int {
        if hi < 27 { return 0 }
        if hi < 32 { return 1 }
        if hi < 41 { return 2 }
        if hi < 54 { return 3 }
        return 4
    }

    static func heatText(_ level: Int) -> String {
        ["لا إجهاد", "حذر", "حذر شديد", "خطر", "خطر شديد"][max(0, min(4, level))]
    }

    // MARK: Alerts

    struct AlertHour: Equatable {
        var time: Double      // seconds since 1970
        var temp: Double
        var feels: Double
        var gust: Double
        var precip: Double
        var prob: Double
        var lightning: Int
        var dust: Int
        var visibility: Double?
    }

    struct Thresholds: Equatable {
        var heat: Double = 45
        var gust: Double = 50
        var rain = true
        var dust = true
        var lightning = true
        var frost = true
        var fog = true
    }

    struct Alert: Equatable {
        /// Stable per event and day so the same alert is not sent twice.
        let key: String
        let title: String
        let body: String
    }

    private static func clock(_ t: Double, tz: TimeZone) -> String {
        var c = Calendar(identifier: .gregorian); c.timeZone = tz
        let d = Date(timeIntervalSince1970: t)
        let h = c.component(.hour, from: d)
        let h12 = h % 12 == 0 ? 12 : h % 12
        return "\(h12) \(h < 12 ? "ص" : "م")"
    }

    private static func dayKey(_ t: Double, tz: TimeZone) -> String {
        var c = Calendar(identifier: .gregorian); c.timeZone = tz
        let d = c.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: t))
        return "\(d.year ?? 0)-\(d.month ?? 0)-\(d.day ?? 0)"
    }

    /// Alerts worth sending for the next `hours` hours (hourly forecast from now), first event per kind.
    static func alerts(_ hs: [AlertHour], now: Double, th: Thresholds, hours: Double = 12, tz: TimeZone = .current) -> [Alert] {
        let w = hs.filter { $0.time >= now - 1800 && $0.time <= now + hours * 3600 }
        var out: [Alert] = []
        if th.rain, let h = w.first(where: { $0.precip >= 0.5 && $0.prob >= 50 }) {
            out.append(Alert(key: "rain-" + dayKey(h.time, tz: tz), title: "مطر قادم",
                             body: "يُتوقع مطر قرابة \(clock(h.time, tz: tz)) بنسبة \(Int(h.prob))%."))
        }
        if th.lightning, let h = w.first(where: { $0.lightning >= 2 }) {
            out.append(Alert(key: "lightning-" + dayKey(h.time, tz: tz), title: "احتمال برق",
                             body: "عواصف رعدية محتملة قرابة \(clock(h.time, tz: tz))."))
        }
        if let h = w.first(where: { $0.temp >= th.heat }) {
            out.append(Alert(key: "heat-" + dayKey(h.time, tz: tz), title: "حرارة عالية",
                             body: "تصل الحرارة \(Int(h.temp.rounded()))° قرابة \(clock(h.time, tz: tz))."))
        }
        if let h = w.first(where: { $0.gust >= th.gust }) {
            out.append(Alert(key: "wind-" + dayKey(h.time, tz: tz), title: "رياح شديدة",
                             body: "هبّات حتى \(Int(h.gust.rounded())) كم/س قرابة \(clock(h.time, tz: tz))."))
        }
        if th.dust, let h = w.first(where: { $0.dust >= 2 }) {
            out.append(Alert(key: "dust-" + dayKey(h.time, tz: tz), title: h.dust >= 3 ? "عاصفة غبار" : "غبار مثار",
                             body: "يُتوقع غبار قرابة \(clock(h.time, tz: tz)). أغلق النوافذ وانتبه على الطرق."))
        }
        if th.frost, let h = w.first(where: { $0.temp <= 2 }) {
            out.append(Alert(key: "frost-" + dayKey(h.time, tz: tz), title: "احتمال صقيع",
                             body: "تنخفض الحرارة إلى \(Int(h.temp.rounded()))° قرابة \(clock(h.time, tz: tz))."))
        }
        if th.fog, let h = w.first(where: { ($0.visibility ?? 99_999) < 1000 }) {
            out.append(Alert(key: "fog-" + dayKey(h.time, tz: tz), title: "ضباب",
                             body: "مدى الرؤية أقل من كيلومتر قرابة \(clock(h.time, tz: tz)). تمهّل على الطرق."))
        }
        return out
    }

    // MARK: Morning brief

    /// One-line summary for the day: high and low, rain, dust, wind.
    static func brief(tMax: Double, tMin: Double, rainProb: Double, rainSum: Double, gustMax: Double, dust: Int, normalMax: Double?) -> String {
        var s = "العظمى \(Int(tMax.rounded()))° والصغرى \(Int(tMin.rounded()))°"
        if let n = normalMax, abs(tMax - n) >= 1.5 { s += tMax > n ? "، أحرّ من المعتاد" : "، أبرد من المعتاد" }
        var extra: [String] = []
        if rainProb >= 50 && rainSum >= 0.5 { extra.append("مطر محتمل (\(Int(rainProb))%)") }
        else if rainProb >= 25 && rainSum >= 0.2 { extra.append("فرصة مطر خفيف") }
        if dust >= 2 { extra.append(dustText(dust)) }
        if gustMax >= 45 { extra.append("رياح نشطة حتى \(Int(gustMax.rounded())) كم/س") }
        return s + (extra.isEmpty ? "." : "، و" + extra.joined(separator: "، و") + ".")
    }

    // MARK: Models agree?

    /// Share of models on the majority side of "rain in the next 24 hours" (total ≥ 0.5 mm), and that side.
    static func agreement(_ totals: [Double]) -> (share: Double, wet: Bool)? {
        guard !totals.isEmpty else { return nil }
        let wet = totals.filter { $0 >= 0.5 }.count
        let majorityWet = wet * 2 >= totals.count
        return (Double(majorityWet ? wet : totals.count - wet) / Double(totals.count), majorityWet)
    }

    static func confidenceText(_ share: Double) -> String {
        share >= 0.8 ? "عالية" : share >= 0.6 ? "متوسطة" : "منخفضة"
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

// MARK: - Muzn 1.2: thermal comfort, official warnings, storms, wadis, weeks ahead, sea

extension MuznCore {
    /// UTCI (°C) from air temperature (°C), mean radiant temperature (°C), 10 m wind (m/s) and vapour pressure (kPa).
    /// Polynomial of Bröde et al. (2012), coefficients from ECMWF thermofeel (Apache-2.0). Generated; do not edit by hand.
    static func utciPolynomial(t2m: Double, mrt: Double, va: Double, wvp: Double) -> Double {
        let e_mrt: Double = mrt - t2m
        let t2m2: Double = t2m * t2m
        let t2m3: Double = t2m2 * t2m
        let t2m4: Double = t2m3 * t2m
        let t2m5: Double = t2m4 * t2m
        let t2m6: Double = t2m5 * t2m
        let va2: Double = va * va
        let va3: Double = va2 * va
        let va4: Double = va3 * va
        let va5: Double = va4 * va
        let va6: Double = va5 * va
        let e_mrt2: Double = e_mrt * e_mrt
        let e_mrt3: Double = e_mrt2 * e_mrt
        let e_mrt4: Double = e_mrt3 * e_mrt
        let e_mrt5: Double = e_mrt4 * e_mrt
        let e_mrt6: Double = e_mrt5 * e_mrt
        let wvp2: Double = wvp * wvp
        let wvp3: Double = wvp2 * wvp
        let wvp4: Double = wvp3 * wvp
        let wvp5: Double = wvp4 * wvp
        let wvp6: Double = wvp5 * wvp
        let varh2: Double = va * wvp2
        let va2_rh: Double = va2 * wvp
        let va2_e_mrt: Double = va2 * e_mrt
        let e_mrt_rh: Double = e_mrt * wvp
        let e_mrt_rh2: Double = e_mrt * wvp2
        let e_mrt2_rh: Double = e_mrt2 * wvp
        let e_mrt2_rh2: Double = e_mrt2 * wvp2
        let e_mrt_rh3: Double = e_mrt * wvp3
        let va_e_mrt: Double = va * e_mrt
        let va_e_mrt2: Double = va * e_mrt2
        let va_rh: Double = va * wvp
        let t2m_va: Double = t2m * va
        let e_mrt3_rh: Double = e_mrt3 * wvp
        let e_mrt4_rh: Double = e_mrt4 * wvp
        var u = 0.0
        u += t2m
        u += 6.07562052e-01
        u += -2.27712343e-02 * t2m
        u += 8.06470249e-04 * t2m2
        u += -1.54271372e-04 * t2m3
        u += -3.24651735e-06 * t2m4
        u += 7.32602852e-08 * t2m5
        u += 1.35959073e-09 * t2m6
        u += -2.25836520e00 * va
        u += 8.80326035e-02 * t2m * va
        u += 2.16844454e-03 * t2m2 * va
        u += -1.53347087e-05 * t2m3 * va
        u += -5.72983704e-07 * t2m4 * va
        u += -2.55090145e-09 * t2m5 * va
        u += -7.51269505e-01 * va2
        u += -4.08350271e-03 * t2m * va2
        u += -5.21670675e-05 * t2m2 * va2
        u += 1.94544667e-06 * t2m3 * va2
        u += 1.14099531e-08 * t2m4 * va2
        u += 1.58137256e-01 * va3
        u += -6.57263143e-05 * t2m * va3
        u += 2.22697524e-07 * t2m2 * va3
        u += -4.16117031e-08 * t2m3 * va3
        u += -1.27762753e-02 * va4
        u += 9.66891875e-06 * t2m * va4
        u += 2.52785852e-09 * t2m2 * va4
        u += 4.56306672e-04 * va5
        u += -1.74202546e-07 * t2m * va5
        u += -5.91491269e-06 * va6
        u += 3.98374029e-01 * e_mrt
        u += 1.83945314e-04 * t2m * e_mrt
        u += -1.73754510e-04 * t2m2 * e_mrt
        u += -7.60781159e-07 * t2m3 * e_mrt
        u += 3.77830287e-08 * t2m4 * e_mrt
        u += 5.43079673e-10 * t2m5 * e_mrt
        u += -2.00518269e-02 * va_e_mrt
        u += 8.92859837e-04 * t2m * va_e_mrt
        u += 3.45433048e-06 * t2m2 * va_e_mrt
        u += -3.77925774e-07 * t2m3 * va_e_mrt
        u += -1.69699377e-09 * t2m4 * va_e_mrt
        u += 1.69992415e-04 * va2_e_mrt
        u += -4.99204314e-05 * t2m * va2_e_mrt
        u += 2.47417178e-07 * t2m2 * va2_e_mrt
        u += 1.07596466e-08 * t2m3 * va2_e_mrt
        u += 8.49242932e-05 * va3 * e_mrt
        u += 1.35191328e-06 * t2m * va3 * e_mrt
        u += -6.21531254e-09 * t2m2 * va3 * e_mrt
        u += -4.99410301e-06 * va4 * e_mrt
        u += -1.89489258e-08 * t2m * va4 * e_mrt
        u += 8.15300114e-08 * va5 * e_mrt
        u += 7.55043090e-04 * e_mrt2
        u += -5.65095215e-05 * t2m * e_mrt2
        u += -4.52166564e-07 * t2m2 * e_mrt2
        u += 2.46688878e-08 * t2m3 * e_mrt2
        u += 2.42674348e-10 * t2m4 * e_mrt2
        u += 1.54547250e-04 * va_e_mrt2
        u += 5.24110970e-06 * t2m * va_e_mrt2
        u += -8.75874982e-08 * t2m2 * va_e_mrt2
        u += -1.50743064e-09 * t2m3 * va_e_mrt2
        u += -1.56236307e-05 * va2 * e_mrt2
        u += -1.33895614e-07 * t2m * va2 * e_mrt2
        u += 2.49709824e-09 * t2m2 * va2 * e_mrt2
        u += 6.51711721e-07 * va3 * e_mrt2
        u += 1.94960053e-09 * t2m * va3 * e_mrt2
        u += -1.00361113e-08 * va4 * e_mrt2
        u += -1.21206673e-05 * e_mrt3
        u += -2.18203660e-07 * t2m * e_mrt3
        u += 7.51269482e-09 * t2m2 * e_mrt3
        u += 9.79063848e-11 * t2m3 * e_mrt3
        u += 1.25006734e-06 * va * e_mrt3
        u += -1.81584736e-09 * t2m_va * e_mrt3
        u += -3.52197671e-10 * t2m2 * va * e_mrt3
        u += -3.36514630e-08 * va2 * e_mrt3
        u += 1.35908359e-10 * t2m * va2 * e_mrt3
        u += 4.17032620e-10 * va3 * e_mrt3
        u += -1.30369025e-09 * e_mrt4
        u += 4.13908461e-10 * t2m * e_mrt4
        u += 9.22652254e-12 * t2m2 * e_mrt4
        u += -5.08220384e-09 * va * e_mrt4
        u += -2.24730961e-11 * t2m_va * e_mrt4
        u += 1.17139133e-10 * va2 * e_mrt4
        u += 6.62154879e-10 * e_mrt5
        u += 4.03863260e-13 * t2m * e_mrt5
        u += 1.95087203e-12 * va * e_mrt5
        u += -4.73602469e-12 * e_mrt6
        u += 5.12733497e00 * wvp
        u += -3.12788561e-01 * t2m * wvp
        u += -1.96701861e-02 * t2m2 * wvp
        u += 9.99690870e-04 * t2m3 * wvp
        u += 9.51738512e-06 * t2m4 * wvp
        u += -4.66426341e-07 * t2m5 * wvp
        u += 5.48050612e-01 * va_rh
        u += -3.30552823e-03 * t2m * va_rh
        u += -1.64119440e-03 * t2m2 * va_rh
        u += -5.16670694e-06 * t2m3 * va_rh
        u += 9.52692432e-07 * t2m4 * va_rh
        u += -4.29223622e-02 * va2_rh
        u += 5.00845667e-03 * t2m * va2_rh
        u += 1.00601257e-06 * t2m2 * va2_rh
        u += -1.81748644e-06 * t2m3 * va2_rh
        u += -1.25813502e-03 * va3 * wvp
        u += -1.79330391e-04 * t2m * va3 * wvp
        u += 2.34994441e-06 * t2m2 * va3 * wvp
        u += 1.29735808e-04 * va4 * wvp
        u += 1.29064870e-06 * t2m * va4 * wvp
        u += -2.28558686e-06 * va5 * wvp
        u += -3.69476348e-02 * e_mrt_rh
        u += 1.62325322e-03 * t2m * e_mrt_rh
        u += -3.14279680e-05 * t2m2 * e_mrt_rh
        u += 2.59835559e-06 * t2m3 * e_mrt_rh
        u += -4.77136523e-08 * t2m4 * e_mrt_rh
        u += 8.64203390e-03 * va * e_mrt_rh
        u += -6.87405181e-04 * t2m_va * e_mrt_rh
        u += -9.13863872e-06 * t2m2 * va * e_mrt_rh
        u += 5.15916806e-07 * t2m3 * va * e_mrt_rh
        u += -3.59217476e-05 * va2 * e_mrt_rh
        u += 3.28696511e-05 * t2m * va2 * e_mrt_rh
        u += -7.10542454e-07 * t2m2 * va2 * e_mrt_rh
        u += -1.24382300e-05 * va3 * e_mrt_rh
        u += -7.38584400e-09 * t2m * va3 * e_mrt_rh
        u += 2.20609296e-07 * va4 * e_mrt_rh
        u += -7.32469180e-04 * e_mrt2_rh
        u += -1.87381964e-05 * t2m * e_mrt2_rh
        u += 4.80925239e-06 * t2m2 * e_mrt2_rh
        u += -8.75492040e-08 * t2m3 * e_mrt2_rh
        u += 2.77862930e-05 * va * e_mrt2_rh
        u += -5.06004592e-06 * t2m_va * e_mrt2_rh
        u += 1.14325367e-07 * t2m2 * va * e_mrt2_rh
        u += 2.53016723e-06 * va2 * e_mrt2_rh
        u += -1.72857035e-08 * t2m * va2 * e_mrt2_rh
        u += -3.95079398e-08 * va3 * e_mrt2_rh
        u += -3.59413173e-07 * e_mrt3_rh
        u += 7.04388046e-07 * t2m * e_mrt3_rh
        u += -1.89309167e-08 * t2m2 * e_mrt3_rh
        u += -4.79768731e-07 * va * e_mrt3_rh
        u += 7.96079978e-09 * t2m_va * e_mrt3_rh
        u += 1.62897058e-09 * va2 * e_mrt3_rh
        u += 3.94367674e-08 * e_mrt4_rh
        u += -1.18566247e-09 * t2m * e_mrt4_rh
        u += 3.34678041e-10 * va * e_mrt4_rh
        u += -1.15606447e-10 * e_mrt5 * wvp
        u += -2.80626406e00 * wvp2
        u += 5.48712484e-01 * t2m * wvp2
        u += -3.99428410e-03 * t2m2 * wvp2
        u += -9.54009191e-04 * t2m3 * wvp2
        u += 1.93090978e-05 * t2m4 * wvp2
        u += -3.08806365e-01 * varh2
        u += 1.16952364e-02 * t2m * varh2
        u += 4.95271903e-04 * t2m2 * varh2
        u += -1.90710882e-05 * t2m3 * varh2
        u += 2.10787756e-03 * va2 * wvp2
        u += -6.98445738e-04 * t2m * va2 * wvp2
        u += 2.30109073e-05 * t2m2 * va2 * wvp2
        u += 4.17856590e-04 * va3 * wvp2
        u += -1.27043871e-05 * t2m * va3 * wvp2
        u += -3.04620472e-06 * va4 * wvp2
        u += 5.14507424e-02 * e_mrt_rh2
        u += -4.32510997e-03 * t2m * e_mrt_rh2
        u += 8.99281156e-05 * t2m2 * e_mrt_rh2
        u += -7.14663943e-07 * t2m3 * e_mrt_rh2
        u += -2.66016305e-04 * va * e_mrt_rh2
        u += 2.63789586e-04 * t2m_va * e_mrt_rh2
        u += -7.01199003e-06 * t2m2 * va * e_mrt_rh2
        u += -1.06823306e-04 * va2 * e_mrt_rh2
        u += 3.61341136e-06 * t2m * va2 * e_mrt_rh2
        u += 2.29748967e-07 * va3 * e_mrt_rh2
        u += 3.04788893e-04 * e_mrt2_rh2
        u += -6.42070836e-05 * t2m * e_mrt2_rh2
        u += 1.16257971e-06 * t2m2 * e_mrt2_rh2
        u += 7.68023384e-06 * va * e_mrt2_rh2
        u += -5.47446896e-07 * t2m_va * e_mrt2_rh2
        u += -3.59937910e-08 * va2 * e_mrt2_rh2
        u += -4.36497725e-06 * e_mrt3 * wvp2
        u += 1.68737969e-07 * t2m * e_mrt3 * wvp2
        u += 2.67489271e-08 * va * e_mrt3 * wvp2
        u += 3.23926897e-09 * e_mrt4 * wvp2
        u += -3.53874123e-02 * wvp3
        u += -2.21201190e-01 * t2m * wvp3
        u += 1.55126038e-02 * t2m2 * wvp3
        u += -2.63917279e-04 * t2m3 * wvp3
        u += 4.53433455e-02 * va * wvp3
        u += -4.32943862e-03 * t2m_va * wvp3
        u += 1.45389826e-04 * t2m2 * va * wvp3
        u += 2.17508610e-04 * va2 * wvp3
        u += -6.66724702e-05 * t2m * va2 * wvp3
        u += 3.33217140e-05 * va3 * wvp3
        u += -2.26921615e-03 * e_mrt_rh3
        u += 3.80261982e-04 * t2m * e_mrt_rh3
        u += -5.45314314e-09 * t2m2 * e_mrt_rh3
        u += -7.96355448e-04 * va * e_mrt_rh3
        u += 2.53458034e-05 * t2m_va * e_mrt_rh3
        u += -6.31223658e-06 * va2 * e_mrt_rh3
        u += 3.02122035e-04 * e_mrt2 * wvp3
        u += -4.77403547e-06 * t2m * e_mrt2 * wvp3
        u += 1.73825715e-06 * va * e_mrt2 * wvp3
        u += -4.09087898e-07 * e_mrt3 * wvp3
        u += 6.14155345e-01 * wvp4
        u += -6.16755931e-02 * t2m * wvp4
        u += 1.33374846e-03 * t2m2 * wvp4
        u += 3.55375387e-03 * va * wvp4
        u += -5.13027851e-04 * t2m_va * wvp4
        u += 1.02449757e-04 * va2 * wvp4
        u += -1.48526421e-03 * e_mrt * wvp4
        u += -4.11469183e-05 * t2m * e_mrt * wvp4
        u += -6.80434415e-06 * va * e_mrt * wvp4
        u += -9.77675906e-06 * e_mrt2 * wvp4
        u += 8.82773108e-02 * wvp5
        u += -3.01859306e-03 * t2m * wvp5
        u += 1.04452989e-03 * va * wvp5
        u += 2.47090539e-04 * e_mrt * wvp5
        u += 1.48348065e-03 * wvp6
        return u
    }

    /// Saturation vapour pressure over water (hPa), Hardy (1998), as in thermofeel.
    static func saturationVapourPressure(_ tK: Double) -> Double {
        let g = [-2.8365744e3, -6.028076559e3, 1.954263612e1, -2.737830188e-2, 1.6261698e-5, 7.0229056e-10, -1.8680009e-13, 2.7150305]
        var e = g[7] * log(tK)
        for i in 0..<7 { e += g[i] * pow(tK, Double(i - 2)) }
        return exp(e) * 0.01
    }

    /// Sun elevation (degrees) at a time (seconds since 1970) and place (NOAA approximation).
    static func sunElevation(time: Double, lat: Double, lon: Double) -> Double {
        let d = time / 86_400 + 2_440_587.5 - 2_451_545.0
        let g = (357.529 + 0.98560028 * d) * .pi / 180
        let q = 280.459 + 0.98564736 * d
        let l = (q + 1.915 * sin(g) + 0.020 * sin(2 * g)) * .pi / 180
        let e = (23.439 - 0.00000036 * d) * .pi / 180
        let ra = atan2(cos(e) * sin(l), cos(l))
        let dec = asin(sin(e) * sin(l))
        let gmst = (18.697374558 + 24.06570982441908 * d).truncatingRemainder(dividingBy: 24)
        let ha = (gmst * 15 + lon) * .pi / 180 - ra
        let la = lat * .pi / 180
        return asin(sin(la) * sin(dec) + cos(la) * cos(dec) * cos(ha)) * 180 / .pi
    }

    /// Mean radiant temperature (°C) for a standing person outdoors from air temperature and solar radiation
    /// (direct normal, diffuse and global, W/m²), with ground albedo 0.3 and surroundings at air temperature.
    static func meanRadiantTemperature(tC: Double, dni: Double, diffuse: Double, global: Double, sunElevation h: Double) -> Double {
        let sigma = 5.67e-8, absorb = 0.7, emiss = 0.97
        let fp = h > 0 ? 0.308 * cos(h * (0.998 - h * h / 50_000) * .pi / 180) : 0
        let s = absorb * (fp * max(0, dni) + 0.5 * max(0, diffuse) + 0.5 * 0.3 * max(0, global))
        let tk = tC + 273.15
        return pow(tk * tk * tk * tk + s / (emiss * sigma), 0.25) - 273.15
    }

    /// UTCI (°C) from air temperature, relative humidity, 10 m wind (km/h) and mean radiant temperature.
    static func utci(tC: Double, rh: Double, windKmh: Double, mrtC: Double) -> Double {
        let va = min(17, max(0.5, windKmh / 3.6))
        let wvp = saturationVapourPressure(tC + 273.15) * rh / 100 / 10
        return utciPolynomial(t2m: tC, mrt: mrtC, va: va, wvp: wvp)
    }

    /// −3 strong cold … 0 comfortable … 4 extreme heat stress (UTCI categories).
    static func utciLevel(_ u: Double) -> Int {
        if u > 46 { return 4 }
        if u > 38 { return 3 }
        if u > 32 { return 2 }
        if u > 26 { return 1 }
        if u >= 9 { return 0 }
        if u >= 0 { return -1 }
        if u >= -13 { return -2 }
        return -3
    }

    static func utciText(_ level: Int) -> String {
        switch level {
        case 4: return "إجهاد حراري شديد جداً"
        case 3: return "إجهاد حراري قوي جداً"
        case 2: return "إجهاد حراري قوي"
        case 1: return "إجهاد حراري معتدل"
        case 0: return "مريح"
        case -1: return "برودة خفيفة"
        case -2: return "برد معتدل"
        default: return "برد قوي"
        }
    }

    // Official warnings (CAP)

    /// 1 yellow, 2 orange, 3 red: from the headline ("الإنذار أصفر"…) or else from CAP severity.
    static func warningLevel(headline: String, severity: String) -> Int {
        if headline.contains("أحمر") || headline.lowercased().contains("red") { return 3 }
        if headline.contains("برتقالي") || headline.lowercased().contains("orange") { return 2 }
        if headline.contains("أصفر") || headline.lowercased().contains("yellow") { return 1 }
        switch severity { case "Extreme": return 3; case "Severe": return 2; default: return 1 }
    }

    /// CAP polygon "lat,lon lat,lon …" → points.
    static func capPolygon(_ s: String) -> [(lat: Double, lon: Double)] {
        s.split(whereSeparator: { $0 == " " || $0 == "\n" }).compactMap { p in
            let v = p.split(separator: ",")
            guard v.count == 2, let a = Double(v[0]), let b = Double(v[1]) else { return nil }
            return (a, b)
        }
    }

    /// Ray casting: is the point inside the polygon?
    static func inside(lat: Double, lon: Double, _ poly: [(lat: Double, lon: Double)]) -> Bool {
        guard poly.count >= 3 else { return false }
        var c = false
        var j = poly.count - 1
        for i in 0..<poly.count {
            let a = poly[i], b = poly[j]
            if (a.lat > lat) != (b.lat > lat), lon < (b.lon - a.lon) * (lat - a.lat) / (b.lat - a.lat) + a.lon { c.toggle() }
            j = i
        }
        return c
    }

    // Storms

    static func bearing(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let p = Double.pi / 180
        let y = sin((lon2 - lon1) * p) * cos(lat2 * p)
        let x = cos(lat1 * p) * sin(lat2 * p) - sin(lat1 * p) * cos(lat2 * p) * cos((lon2 - lon1) * p)
        return (atan2(y, x) / p + 360).truncatingRemainder(dividingBy: 360)
    }

    /// Minutes until a storm moving towards `dirDeg` at `speedKmh` reaches the place, if it is heading there
    /// (within 35° of the bearing) and would arrive within `maxHours`.
    static func stormArrival(cellLat: Double, cellLon: Double, dirDeg: Double, speedKmh: Double, lat: Double, lon: Double, maxHours: Double = 3) -> Int? {
        let km = distanceKm(cellLat, cellLon, lat, lon)
        if km < 8 { return 0 }
        guard speedKmh >= 5 else { return nil }
        var diff = abs(bearing(cellLat, cellLon, lat, lon) - dirDeg).truncatingRemainder(dividingBy: 360)
        if diff > 180 { diff = 360 - diff }
        guard diff <= 35 else { return nil }
        let h = km / speedKmh
        return h <= maxHours ? Int((h * 60).rounded()) : nil
    }

    // Wadis

    /// 0 none, 1 low, 2 medium, 3 high from rain in the next 24 hours over the valley (same as Shaqran).
    static func wadiLevel(rain24: Double) -> Int { rain24 < 3 ? 0 : rain24 < 8 ? 1 : rain24 < 15 ? 2 : 3 }

    // Weeks ahead (ECMWF EC46 anomalies)

    static func weekSentence(tempAnomaly: Double, rainAnomaly: Double) -> String {
        let t: String
        if abs(tempAnomaly) < 1 { t = "حرارة قريبة من المعتاد" }
        else { t = (tempAnomaly > 0 ? "أدفأ" : "أبرد") + " من المعتاد بـ \(Int(abs(tempAnomaly).rounded()))°" }
        let r: String
        if rainAnomaly >= 2 { r = "وأمطار أكثر من المعتاد" }
        else if rainAnomaly <= -2 { r = "وأمطار أقل من المعتاد" }
        else { r = "والأمطار قريبة من المعتاد" }
        return t + "، " + r
    }

    // Sea

    static func seaState(waveM: Double) -> String {
        waveM < 0.5 ? "هادئ" : waveM < 1.25 ? "خفيف الموج" : waveM < 2.5 ? "متوسط الموج" : waveM < 4 ? "مرتفع الموج" : "هائج"
    }
}

// MARK: - Muzn 1.3: model blend and ranking, daily confidence, pressure, tide, records, road, appointments

extension MuznCore {
    /// Weight of each model from its recent error: 1/e². Models without an error get the median weight.
    static func modelWeights(_ errors: [Double?]) -> [Double] {
        let known = errors.compactMap { $0 }.filter { $0.isFinite }
        guard !known.isEmpty else { return errors.map { _ in 1.0 } }
        let ws = known.map { 1 / pow(max($0, 0.1), 2) }.sorted()
        let median = ws[ws.count / 2]
        return errors.map { (e: Double?) -> Double in
            guard let e = e, e.isFinite else { return median }
            return 1 / pow(max(e, 0.1), 2)
        }
    }

    /// Weighted mean across models, hour by hour (one array per model; nil where a model has no value).
    static func blend(_ values: [[Double?]], weights: [Double]) -> [Double?] {
        guard let n = values.map({ $0.count }).max() else { return [] }
        return (0..<n).map { (i: Int) -> Double? in
            var s = 0.0, w = 0.0
            for (k, v) in values.enumerated() {
                guard i < v.count, let x = v[i], x.isFinite else { continue }
                let wk = k < weights.count ? weights[k] : 1
                s += x * wk; w += wk
            }
            return w > 0 ? s / w : nil
        }
    }

    /// Mean rank (1 = best) of each model across error tables (a row per metric, a column per model; nil = no data).
    static func meanRank(_ errors: [[Double?]]) -> [Double?] {
        guard let n = errors.map({ $0.count }).max(), n > 0 else { return [] }
        var sum = [Double](repeating: 0, count: n), cnt = [Int](repeating: 0, count: n)
        for row in errors {
            var order: [(i: Int, v: Double)] = []
            for (i, v) in row.enumerated() { if let v = v, v.isFinite { order.append((i, v)) } }
            order.sort { $0.v < $1.v }
            for (rank, item) in order.enumerated() { sum[item.i] += Double(rank + 1); cnt[item.i] += 1 }
        }
        return (0..<n).map { (i: Int) -> Double? in cnt[i] > 0 ? sum[i] / Double(cnt[i]) : nil }
    }

    struct DayConfidence: Equatable {
        var wet: Bool
        var share: Double
        var models: Int
        var tMaxLo: Double
        var tMaxHi: Double
        var rain: Double
    }

    /// One forecast day across models: rain totals and highest temperatures per model (nil where a model does not cover the day).
    static func dayConfidence(rain: [[Double?]], tMax: [[Double?]], day: Int) -> DayConfidence? {
        var totals: [Double] = [], temps: [Double] = []
        for r in rain { if day < r.count, let v = r[day] { totals.append(v) } }
        for t in tMax { if day < t.count, let v = t[day] { temps.append(v) } }
        guard totals.count >= 3, let a = agreement(totals), let lo = temps.min(), let hi = temps.max() else { return nil }
        return DayConfidence(wet: a.wet, share: a.share, models: totals.count, tMaxLo: lo, tMaxHi: hi, rain: quantile(totals, 0.5))
    }

    /// A message when most models newly expect rain tomorrow (nil when they already did, or too few agree).
    static func agreementAlert(prevWetShare: Double?, wetCount: Int, total: Int) -> String? {
        guard total >= 4 else { return nil }
        let share = Double(wetCount) / Double(total)
        guard share >= 0.7, (prevWetShare ?? 0) < 0.6 else { return nil }
        return "صار \(wetCount) من \(total) نماذج تتوقع مطراً غداً."
    }

    // MARK: Pressure

    /// Change in hPa between two instants (seconds), from hourly samples within 40 minutes of each.
    static func pressureChange(times: [Double], values: [Double?], from: Double, to: Double) -> Double? {
        func at(_ t: Double) -> Double? {
            var best: (d: Double, v: Double)? = nil
            for (i, x) in times.enumerated() {
                guard i < values.count, let v = values[i] else { continue }
                let d = abs(x - t)
                if d <= 2400, best == nil || d < best!.d { best = (d, v) }
            }
            return best?.v
        }
        guard let a = at(from), let b = at(to) else { return nil }
        return b - a
    }

    static func pressureTrendText(_ d: Double) -> String {
        d <= -3 ? "يهبط بسرعة" : d <= -1 ? "يهبط" : d >= 1 ? "يرتفع" : "مستقر"
    }

    /// A rapid fall (≥ 3 hPa within three hours) usually comes before unsettled weather.
    static func pressureAlert(times: [Double], values: [Double?], now: Double) -> Alert? {
        guard let d = pressureChange(times: times, values: values, from: now, to: now + 3 * 3600), d <= -3 else { return nil }
        return Alert(key: "pressure-" + String(Int(now / 86_400)), title: "هبوط سريع في الضغط",
                     body: "ينخفض الضغط نحو \(Int(abs(d).rounded())) هـ.ب خلال ٣ ساعات؛ توقّع تقلباً في الطقس.")
    }

    // MARK: Tide

    struct TideExtreme: Equatable {
        var time: Double
        var level: Double
        var high: Bool
    }

    static func tideExtremes(times: [Double], levels: [Double?]) -> [TideExtreme] {
        var pts: [(t: Double, v: Double)] = []
        for (i, t) in times.enumerated() { if i < levels.count, let v = levels[i] { pts.append((t, v)) } }
        guard pts.count >= 3 else { return [] }
        var out: [TideExtreme] = []
        for i in 1..<(pts.count - 1) {
            let a = pts[i - 1].v, b = pts[i].v, c = pts[i + 1].v
            if b >= a && b > c { out.append(TideExtreme(time: pts[i].t, level: b, high: true)) }
            else if b <= a && b < c { out.append(TideExtreme(time: pts[i].t, level: b, high: false)) }
        }
        return out
    }

    // MARK: Records for a calendar day

    struct DayRecords: Equatable {
        var tMax: Double
        var tMaxYear: Int
        var tMin: Double
        var tMinYear: Int
        var wetYears: Int
        var years: Int
    }

    /// Highest and lowest temperatures and rainy years for one calendar day across the archive ("yyyy-MM-dd" dates).
    static func dayRecords(dates: [String], tMax: [Double?], tMin: [Double?], precip: [Double?], month: Int, day: Int) -> DayRecords? {
        var hi = -Double.infinity, hiY = 0, lo = Double.infinity, loY = 0, wet = 0, years = 0
        let suffix = String(format: "-%02d-%02d", month, day)
        for (i, d) in dates.enumerated() where d.hasSuffix(suffix) {
            guard let y = Int(d.prefix(4)) else { continue }
            var seen = false
            if i < tMax.count, let v = tMax[i] { seen = true; if v > hi { hi = v; hiY = y } }
            if i < tMin.count, let v = tMin[i] { seen = true; if v < lo { lo = v; loY = y } }
            if i < precip.count, let p = precip[i] { seen = true; if p >= 1 { wet += 1 } }
            if seen { years += 1 }
        }
        guard years >= 10, hi.isFinite, lo.isFinite else { return nil }
        return DayRecords(tMax: hi, tMaxYear: hiY, tMin: lo, tMinYear: loY, wetYears: wet, years: years)
    }

    static func recordsSentence(_ r: DayRecords) -> String {
        "في مثل هذا اليوم: أعلى حرارة \(Int(r.tMax.rounded()))° عام \(r.tMaxYear)، وأدنى \(Int(r.tMin.rounded()))° عام \(r.tMinYear). أمطر في \(r.wetYears) من آخر \(r.years) عاماً."
    }

    // MARK: Road weather

    struct RoutePoint: Equatable {
        var lat: Double
        var lon: Double
        var km: Double
        var etaSec: Double
    }

    /// Points along a route about every `spacingKm`, each with the time (seconds after leaving) the driver gets there.
    static func routePoints(_ line: [(lat: Double, lon: Double)], durationSec: Double, spacingKm: Double = 100) -> [RoutePoint] {
        guard line.count >= 2 else { return [] }
        var cum: [Double] = [0]
        for i in 1..<line.count { cum.append(cum[i - 1] + distanceKm(line[i - 1].lat, line[i - 1].lon, line[i].lat, line[i].lon)) }
        let total = cum[cum.count - 1]
        guard total > 1 else { return [] }
        var targets: [Double] = []
        var d = 0.0
        while d < total - spacingKm * 0.3 { targets.append(d); d += spacingKm }
        targets.append(total)
        var out: [RoutePoint] = []
        var seg = 1
        for t in targets {
            while seg < cum.count - 1 && cum[seg] < t { seg += 1 }
            let span = cum[seg] - cum[seg - 1]
            let f = span > 0 ? min(1, max(0, (t - cum[seg - 1]) / span)) : 0
            let la = line[seg - 1].lat + (line[seg].lat - line[seg - 1].lat) * f
            let lo = line[seg - 1].lon + (line[seg].lon - line[seg - 1].lon) * f
            out.append(RoutePoint(lat: la, lon: lo, km: t, etaSec: durationSec * t / total))
        }
        return out
    }

    /// Driving conditions at one point and hour: 0 clear … 3 dangerous, with the reasons.
    static func routeLevel(precip: Double, gust: Double, visibility: Double?, dust: Int, lightning: Int) -> (level: Int, reasons: [String]) {
        var level = 0
        var reasons: [String] = []
        func add(_ l: Int, _ t: String) { level = max(level, l); reasons.append(t) }
        if precip >= 4 { add(3, "مطر غزير") } else if precip >= 1 { add(2, "مطر") } else if precip >= 0.2 { add(1, "مطر خفيف") }
        if lightning >= 2 { add(3, "رعد وبرق") }
        if gust >= 70 { add(3, "رياح شديدة") } else if gust >= 50 { add(2, "رياح قوية") }
        if let v = visibility { if v < 1000 { add(3, "ضباب كثيف") } else if v < 3000 { add(2, "رؤية ضعيفة") } }
        if dust >= 3 { add(3, "عاصفة غبار") } else if dust >= 2 { add(2, "غبار مثار") }
        return (level, reasons)
    }

    static func routeSummary(levels: [Int], reasons: [[String]], kms: [Double], etaSec: [Double]) -> String {
        guard let worst = levels.max(), worst > 0, let i = levels.firstIndex(of: worst) else { return "الطريق خالٍ من التقلبات المتوقعة." }
        let km = Int((i < kms.count ? kms[i] : 0).rounded())
        let h = (i < etaSec.count ? etaSec[i] : 0) / 3600
        let when = h < 0.75 ? "الآن تقريباً" : "بعد \(Int(h.rounded())) ساعة"
        let why = (i < reasons.count ? reasons[i] : []).joined(separator: " و")
        let n = levels.filter { $0 > 0 }.count
        return "أصعب نقطة عند الكيلو \(km) (\(when)): \(why)." + (n > 1 ? " وتقلبات في \(n - 1) نقطة أخرى." : "")
    }

    // MARK: Appointments

    /// How the weather looks around a time: 0 fine, 1 mild, 2 bad, 3 dangerous, with a short text. nil when the forecast does not reach it.
    static func appointmentVerdict(_ hs: [AlertHour], at: Double, th: Thresholds) -> (level: Int, text: String)? {
        let w = hs.filter { abs($0.time - at) <= 5400 }
        guard !w.isEmpty else { return nil }
        let temp = w.map { $0.temp }.reduce(0, +) / Double(w.count)
        var level = 0
        var parts: [String] = []
        if w.contains(where: { $0.lightning >= 2 }) { level = 3; parts.append("احتمال رعد وبرق") }
        let prob = w.map { $0.prob }.max() ?? 0, rain = w.map { $0.precip }.reduce(0, +)
        if rain >= 1 || (prob >= 60 && rain >= 0.3) { level = max(level, 2); parts.append("مطر محتمل (\(Int(prob))%)") }
        else if prob >= 40 && rain >= 0.2 { level = max(level, 1); parts.append("فرصة مطر خفيف") }
        let gust = w.map { $0.gust }.max() ?? 0
        if gust >= th.gust { level = max(level, 2); parts.append("رياح حتى \(Int(gust.rounded())) كم/س") }
        if w.contains(where: { $0.dust >= 2 }) { level = max(level, 2); parts.append("غبار") }
        if (w.map { $0.feels }.max() ?? temp) >= th.heat { level = max(level, 2); parts.append("حر شديد") }
        if let v = w.compactMap({ $0.visibility }).min(), v < 1000 { level = max(level, 2); parts.append("ضباب") }
        let t = "\(Int(temp.rounded()))°"
        return level == 0 ? (0, "طقس مناسب · " + t) : (level, parts.joined(separator: "، ") + " · " + t)
    }

    /// 1 when the weather for the appointment got worse (or is bad for the first time), -1 when a bad forecast cleared, 0 otherwise.
    static func appointmentChange(prev: Int?, now: Int) -> Int {
        guard let p = prev else { return now >= 2 ? 1 : 0 }
        if now >= 2 && now > p { return 1 }
        if p >= 2 && now == 0 { return -1 }
        return 0
    }

    // MARK: Speech, yesterday's check, lightning, warning outlines

    static func speech(place: String, temp: Double, condition: String, tMax: Double, tMin: Double, nowSentence: String, warnings: [String]) -> String {
        var s = "طقس \(place) الآن: \(condition)، الحرارة \(Int(temp.rounded())) درجة. العظمى اليوم \(Int(tMax.rounded())) والصغرى \(Int(tMin.rounded())). \(nowSentence)"
        if !warnings.isEmpty { s += " تنبيه: " + warnings.joined(separator: "، ") + "." }
        return s
    }

    static func verifySentence(fcMax: Double, obsMax: Double) -> String {
        let d = abs(fcMax - obsMax)
        let how = d <= 1 ? "دقيق" : d <= 2.5 ? "قريب" : "اختلف"
        return "أمس: توقعنا عظمى \(Int(fcMax.rounded()))° وسجّلت المحطة \(Int(obsMax.rounded()))° — \(how)"
    }

    /// Distance to the nearest lit pixel of a flash image covering [south, north] × [west, east].
    static func nearestFlashKm(lit: [(x: Int, y: Int)], width: Int, height: Int, north: Double, south: Double, east: Double, west: Double, lat: Double, lon: Double) -> Double? {
        var best: Double? = nil
        for p in lit {
            let la = north - (Double(p.y) + 0.5) / Double(height) * (north - south)
            let lo = west + (Double(p.x) + 0.5) / Double(width) * (east - west)
            let d = distanceKm(lat, lon, la, lo)
            if best == nil || d < best! { best = d }
        }
        return best
    }

    /// Outline of a group of warning polygons: edges shared by two neighbouring polygons cancel, identical polygons count once.
    static func boundaryEdges(_ polys: [[(lat: Double, lon: Double)]]) -> [[(lat: Double, lon: Double)]] {
        func key(_ p: (lat: Double, lon: Double)) -> String { "\(Int((p.lat * 10_000).rounded())),\(Int((p.lon * 10_000).rounded()))" }
        var seen = Set<String>()
        var uniq: [[(lat: Double, lon: Double)]] = []
        for poly in polys where poly.count >= 3 {
            let sig = poly.map { key($0) }.sorted().joined(separator: ";")
            if seen.insert(sig).inserted { uniq.append(poly) }
        }
        var count: [String: Int] = [:]
        var edges: [(k: String, a: (lat: Double, lon: Double), b: (lat: Double, lon: Double))] = []
        for poly in uniq {
            for i in 0..<poly.count {
                let a = poly[i], b = poly[(i + 1) % poly.count]
                let ka = key(a), kb = key(b)
                if ka == kb { continue }
                let k = ka < kb ? ka + "|" + kb : kb + "|" + ka
                count[k, default: 0] += 1
                edges.append((k, a, b))
            }
        }
        return edges.filter { count[$0.k] == 1 }.map { [$0.a, $0.b] }
    }

    // MARK: Muzn 1.4: grand ensemble and the day in one sentence

    /// Share of members at or above a threshold, with every system (ECMWF, AIFS, GFS, …) counting equally however many members it has.
    static func groupedShare(_ groups: [[Double]], atLeast t: Double) -> Double {
        let g = groups.filter { !$0.isEmpty }
        return g.isEmpty ? 0 : g.reduce(0) { $0 + share($1, atLeast: t) } / Double(g.count)
    }

    /// One day across several ensemble systems: rain chances balanced per system, the temperature range from every member.
    static func groupedOdds(precip: [[Double?]], tMax: [[Double?]]) -> DayOdds? {
        let groups = precip.map { $0.compactMap { $0 } }.filter { $0.count >= 5 }
        let t = tMax.flatMap { $0.compactMap { $0 } }
        guard !groups.isEmpty, t.count >= 5 else { return nil }
        return DayOdds(rain: groupedShare(groups, atLeast: 1), heavy: groupedShare(groups, atLeast: 10),
                       tLo: quantile(t, 0.1), tMid: quantile(t, 0.5), tHi: quantile(t, 0.9), members: groups.reduce(0) { $0 + $1.count })
    }

    struct SummaryHour {
        var hour: Int
        var temp: Double
        var precip: Double
        var prob: Double
        var gust: Double
        var code: Int
    }

    /// "صباحاً", "ظهراً", "عصراً", "مساءً" or "ليلاً" for a local hour.
    static func dayPart(_ h: Int) -> String {
        switch h {
        case 4..<11: return "صباحاً"
        case 11..<14: return "ظهراً"
        case 14..<17: return "عصراً"
        case 17..<20: return "مساءً"
        default: return "ليلاً"
        }
    }

    /// The rest of the day in one sentence: "صحو، والعظمى 38° عصراً، ومطر محتمل مساءً، ورياح نشطة ظهراً."
    static func daySummary(_ hs: [SummaryHour], dust: Int = 0) -> String? {
        guard hs.count >= 6, let hot = hs.max(by: { $0.temp < $1.temp }) else { return nil }
        let codes = hs.filter { (8...18).contains($0.hour) }.map(\.code)
        func part(_ f: (Int) -> Bool) -> Double { codes.isEmpty ? 0 : Double(codes.filter(f).count) / Double(codes.count) }
        let sky = part { $0 >= 3 } >= 0.6 ? "غائم" : (part { $0 >= 2 } >= 0.4 ? "غائم جزئياً" : "صحو")
        var s = "\(sky)، والعظمى \(Int(hot.temp.rounded()))° \(dayPart(hot.hour))"
        if let w = hs.first(where: { $0.precip >= 0.3 || $0.prob >= 60 }) {
            let total = hs.reduce(0) { $0 + $1.precip }
            let kind = total >= 10 ? "مطر غزير" : (total >= 2 ? "مطر" : "زخات خفيفة")
            s += "، و\(kind)\(hs.contains { $0.code >= 95 } ? " مع رعد" : "") محتمل \(dayPart(w.hour))"
        }
        if let g = hs.first(where: { $0.gust >= 50 }) { s += "، ورياح نشطة \(dayPart(g.hour))" }
        if dust >= 2 { s += "، وغبار يحدّ من الرؤية" }
        return s + "."
    }

    // MARK: Muzn 1.5

    /// The animated sky behind «الآن»: "rain", "snow", "dust", "cloud" or "clear".
    static func skyScene(code: Int, precip: Double, dusty: Bool) -> String {
        if (71...77).contains(code) || code == 85 || code == 86 { return "snow" }
        if (51...67).contains(code) || (80...82).contains(code) || (95...99).contains(code) || precip >= 0.1 { return "rain" }
        if dusty { return "dust" }
        if [2, 3, 45, 48].contains(code) { return "cloud" }
        return "clear"
    }

    // MARK: Muzn 2.1: model consensus sentence, wadis crossed by a route, dawn dew

    /// One sentence on how far the models agree about rain in 24 hours and the spread of their highs.
    static func consensusSummary(wetCount: Int, totalModels: Int, maxRainMm: Double, tempSpread: Double) -> String {
        guard totalModels > 0 else { return "جاري تحليل مخرجات النماذج..." }
        let pct = Int((Double(wetCount) / Double(totalModels) * 100).rounded())
        let rain: String
        if wetCount == 0 { rain = "تتفق جميع النماذج (\(totalModels)) على عدم هطول أمطار خلال ٢٤ ساعة" }
        else if pct >= 75 { rain = "توافق مرتفع: \(wetCount) من \(totalModels) نماذج تتوقع مطراً يصل إلى \(String(format: "%.1f", maxRainMm)) مم" }
        else if pct >= 40 { rain = "تباين بين النماذج: \(wetCount) من \(totalModels) تتوقع مطراً" }
        else { rain = "فرص مطر محدودة: \(wetCount) من \(totalModels) فقط تتوقع هطولاً خفيفاً" }
        return rain + (tempSpread >= 4 ? "، مع فرق \(Int(tempSpread.rounded()))° بين توقعاتها للعظمى." : "، وتوقعاتها للحرارة متقاربة.")
    }

    struct WadiCrossing: Equatable {
        var name: String
        var km: Double
        var lat: Double
        var lon: Double
    }

    /// Wadis that a route passes within `bufferKm` of, once each, at the closest point, ordered along the route.
    static func routeWadiCrossings(route: [(lat: Double, lon: Double)], wadis: [(name: String, pts: [(Double, Double)])], bufferKm: Double = 1) -> [WadiCrossing] {
        guard route.count >= 2 else { return [] }
        var cum = [0.0]
        for i in 1..<route.count { cum.append(cum[i - 1] + distanceKm(route[i - 1].lat, route[i - 1].lon, route[i].lat, route[i].lon)) }
        var best: [String: (d: Double, c: WadiCrossing)] = [:]
        for w in wadis {
            for (i, r) in route.enumerated() {
                for p in w.pts {
                    let d = distanceKm(r.lat, r.lon, p.0, p.1)
                    if d <= bufferKm, d < (best[w.name]?.d ?? .infinity) { best[w.name] = (d, WadiCrossing(name: w.name, km: cum[i], lat: r.lat, lon: r.lon)) }
                }
            }
        }
        return best.values.map { $0.c }.sorted { $0.km < $1.km }
    }

    /// Dew on tents and gear by dawn, from the night's lowest temperature and the dew point.
    static func dewAlert(minTemp: Double, dewPoint: Double) -> String {
        let spread = minTemp - dewPoint
        if spread <= 2 { return "ندى غزير متوقع قبيل الفجر على الخيام والأغراض." }
        if spread <= 4 { return "ندى خفيف محتمل قبيل الفجر." }
        return "ليلة جافة، لا ندى متوقع."
    }

    // MARK: Muzn 3.3: focused «الآن», smart card order, today's highlights, onboarding interests

    struct CardContext: Equatable {
        var rainSoon = false, warnings = false, storm = false, lightning = false
        var heat = false, wadiRisk = false, cyclones = false, badAir = false
        init(rainSoon: Bool = false, warnings: Bool = false, storm: Bool = false, lightning: Bool = false,
             heat: Bool = false, wadiRisk: Bool = false, cyclones: Bool = false, badAir: Bool = false) {
            self.rainSoon = rainSoon; self.warnings = warnings; self.storm = storm; self.lightning = lightning
            self.heat = heat; self.wadiRisk = wadiRisk; self.cyclones = cyclones; self.badAir = badAir
        }
    }

    /// Cards always on the main page of «الآن».
    static let essentialCards: Set<String> = ["warnings", "hero", "summary", "barr", "prayer", "tools", "hourly", "rainwind", "days"]
    /// Cards that only mean something while their event is happening; hidden entirely otherwise.
    static let eventCards: Set<String> = ["warnings", "storm", "lightning", "cyclones"]

    private static func activeCards(_ c: CardContext) -> [String] {
        var a: [String] = []
        if c.warnings { a.append("warnings") }
        if c.storm { a.append("storm") }
        if c.lightning { a.append("lightning") }
        if c.rainSoon { a.append("rain") }
        if c.wadiRisk { a.append("wadis") }
        if c.cyclones { a.append("cyclones") }
        if c.heat { a.append("activities") }
        if c.badAir { a.append("air") }
        return a
    }

    /// Splits the user's visible cards into the main page and «المزيد». With `smart`, cards whose event is
    /// happening move up under the hero (warnings above it), in order of urgency.
    static func arrangeCards(_ order: [String], _ c: CardContext, smart: Bool) -> (main: [String], more: [String]) {
        let active = activeCards(c)
        let shown = order.filter { !eventCards.contains($0) || active.contains($0) }
        var main = shown.filter { essentialCards.contains($0) || active.contains($0) }
        let more = shown.filter { !main.contains($0) }
        if smart {
            let boosted = active.filter { main.contains($0) && $0 != "warnings" }
            let rest = main.filter { !boosted.contains($0) && $0 != "warnings" && $0 != "hero" }
            main = (main.contains("warnings") ? ["warnings"] : []) + (main.contains("hero") ? ["hero"] : []) + boosted + rest
        }
        return (main, more)
    }

    struct HighlightHour {
        var hour: Int, temp: Double, precip: Double, prob: Double, gust: Double, uv: Double
        init(hour: Int, temp: Double, precip: Double, prob: Double, gust: Double, uv: Double) {
            self.hour = hour; self.temp = temp; self.precip = precip; self.prob = prob; self.gust = gust; self.uv = uv
        }
    }

    static func hourName(_ h: Int) -> String {
        if h == 0 { return "منتصف الليل" }
        if h == 12 { return "الظهر" }
        return h < 12 ? "\(h) صباحاً" : "\(h - 12) مساءً"
    }

    /// «أبرز اليوم»: up to three short lines (rain, temperatures, the one thing to watch).
    static func highlights(_ hs: [HighlightHour], dust: Int, warning: String?) -> [String] {
        guard !hs.isEmpty else { return [] }
        var out: [String] = []
        if let w = hs.first(where: { $0.precip >= 0.2 || $0.prob >= 50 }) {
            let sum = hs.reduce(0) { $0 + $1.precip }
            out.append(sum >= 0.1 ? "مطر متوقع نحو \(hourName(w.hour)) (\(String(format: "%.1f", sum)) مم)" : "فرصة مطر نحو \(hourName(w.hour)) (\(Int(w.prob.rounded()))٪)")
        } else { out.append("لا مطر متوقع") }
        let tMax = hs.map(\.temp).max()!, tMin = hs.map(\.temp).min()!
        out.append("العظمى \(Int(tMax.rounded()))° والصغرى \(Int(tMin.rounded()))°")
        let gMax = hs.map(\.gust).max()!, uvMax = hs.map(\.uv).max()!
        if let w = warning, !w.isEmpty { out.append("إنذار: " + w) }
        else if dust >= 2 { out.append("غبار متوقع يحد من الرؤية") }
        else if gMax >= 45 { out.append("هبات رياح تصل \(Int(gMax.rounded())) كم/س") }
        else if tMax >= 44 { out.append("حر شديد، تجنب الشمس وقت الظهر") }
        else if uvMax >= 8 { out.append("أشعة شمس شديدة قرب الظهر") }
        return out
    }

    /// First-run interests: the cards each one adds. Cards not covered by any interest stay as they are.
    static let interestCards: [(key: String, name: String, cards: [String])] = [
        ("barr", "البر والكشتات", ["barr", "activities", "best", "wadis"]),
        ("sea", "البحر", ["sea", "tide", "yanbuSea"]),
        ("garden", "الحديقة والزراعة", ["garden"]),
        ("solar", "الطاقة الشمسية", ["solar"]),
        ("prayer", "مواقيت الصلاة", ["prayer", "moon"]),
        ("road", "السفر والطرق", ["tools", "roadYM"]),
        ("science", "تفاصيل الأرصاد", ["confidence", "odds", "weeks", "station", "facts", "models", "season"]),
    ]

    /// Cards to hide for the interests the user did not pick.
    static func hiddenForInterests(_ picked: Set<String>) -> [String] {
        let keep = Set(interestCards.filter { picked.contains($0.key) }.flatMap(\.cards))
        return interestCards.filter { !picked.contains($0.key) }.flatMap(\.cards).filter { !keep.contains($0) }
    }

    // MARK: Muzn 3.4: retries, radar budget, camping and road verdicts that know about warnings and failed requests

    /// Milliseconds to wait before trying a failed request again, or nil to give up. `status` 0 = no answer.
    static func retryDelayMs(status: Int, attempt: Int) -> Int? {
        let waits: [Int]
        switch status {
        case 0, 500...599: waits = [800, 2500]
        case 429: waits = [4000]
        default: waits = []
        }
        return attempt >= 0 && attempt < waits.count ? waits[attempt] : nil
    }

    /// How many radar frames to load without passing the per-minute limit. `costs`: tiles still to download for each
    /// frame, newest first (0 when cached). The newest frame is always loaded.
    static func radarFrames(costs: [Int], remaining: Int) -> Int {
        var left = remaining, n = 0
        for c in costs {
            if n > 0 && c > left { break }
            left -= c; n += 1
        }
        return n
    }

    /// Roughly the kingdom: where a missing official warning feed matters.
    static func inKingdom(_ lat: Double, _ lon: Double) -> Bool { lat >= 16 && lat <= 32.4 && lon >= 34.4 && lon <= 55.8 }

    /// European air quality index in words, and the value from which the air card moves up.
    static func airLabel(_ aqi: Double) -> String {
        aqi <= 20 ? "جيدة" : aqi <= 40 ? "مقبولة" : aqi <= 60 ? "متوسطة" : aqi <= 80 ? "سيئة" : aqi <= 100 ? "سيئة جداً" : "بالغة السوء"
    }
    static let badAirIndex = 100.0

    struct Verdict: Equatable { var level: Int; var title: String; var why: String }

    /// «قرار البر اليوم»: the next 12 hours, official warnings, wadis and storms. level 0 fine, 1 careful, 2 no.
    static func barrVerdict(prob: Double, gust: Double, temp: Double, dust: Int, warningLevel: Int, wadiLevel: Int, storm: Bool) -> Verdict {
        var no: [String] = [], careful: [String] = []
        if warningLevel >= 2 { no.append("إنذار رسمي") } else if warningLevel == 1 { careful.append("إنذار رسمي أصفر") }
        if wadiLevel >= 2 { no.append("جريان أودية متوقع") } else if wadiLevel == 1 { careful.append("جريان أودية محتمل") }
        if storm { no.append("عاصفة رعدية قريبة") }
        if prob >= 50 { no.append("مطر متوقع") } else if prob >= 25 { careful.append("فرصة مطر") }
        if gust >= 45 { no.append("هبات قوية") } else if gust >= 32 { careful.append("هبات نشطة") }
        if dust >= 3 { no.append("غبار كثيف") } else if dust == 2 { careful.append("غبار") }
        if temp >= 45 { no.append("حر شديد") }
        let level = no.isEmpty ? (careful.isEmpty ? 0 : 1) : 2
        let title = ["البر مناسب اليوم", "البر بحذر وقريب", "لا تطلع للبر اليوم"][level]
        let why = (no + careful).isEmpty ? "لا شيء يمنع خلال ١٢ ساعة" : (no + careful).joined(separator: "، ")
        return Verdict(level: level, title: title, why: why)
    }

    /// Driving verdict from the weather now at each point; nil when any point is missing, so a failed request never reads as a clear road.
    static func roadVerdict(names: [String], precip: [Double?], gust: [Double?], visibility: [Double?]) -> Verdict? {
        var worst = 0; var notes: [String] = []
        for (i, name) in names.enumerated() {
            guard i < precip.count, i < gust.count, let p = precip[i], let g = gust[i] else { return nil }
            let v = i < visibility.count ? (visibility[i] ?? 99_999) : 99_999
            let level = p >= 2 || g >= 60 || v < 1000 ? 2 : (p > 0.1 || g >= 40 || v < 4000 ? 1 : 0)
            worst = max(worst, level)
            if level > 0 { notes.append(name + (p > 0.1 ? " مطر" : g >= 40 ? " رياح قوية" : " رؤية منخفضة")) }
        }
        return Verdict(level: worst, title: ["الطريق صافٍ", "امشِ بحذر", "الأفضل تأجيل السفر"][worst],
                       why: notes.isEmpty ? "لا مطر ولا رياح قوية على ينبع والمدينة ومنتصف الطريق الآن." : notes.joined(separator: " · "))
    }

    // MARK: Muzn 3.5: a sky for every hour, swiping between places, quiet hours

    /// "dawn", "day", "sunset" or "night", from whether the sun is up an hour before, now and an hour later.
    static func skyPhase(prev: Bool, now: Bool, next: Bool) -> String {
        if now { return !prev ? "dawn" : !next ? "sunset" : "day" }
        return next ? "dawn" : prev ? "sunset" : "night"
    }

    /// Page background, top to bottom. `scene` as in `skyScene`; `dark` when the app shows light text.
    static func skyColors(phase: String, scene: String, dark: Bool) -> [UInt32] {
        if scene == "clear" || scene == "cloud" {
            if phase == "dawn" { return dark ? [0x14204A, 0x4A2F5E, 0x5C3226] : [0xFBD9B8, 0xFBE8D3, 0xDCEFF8] }
            if phase == "sunset" { return dark ? [0x1B1E4B, 0x5A2D4E, 0x6A3A24] : [0xF6C9A4, 0xF8DCC6, 0xE3DDF0] }
        }
        let day = phase != "night"
        if dark {
            switch scene {
            case "rain": return day ? [0x0E2236, 0x17344E, 0x1F4460] : [0x050B1A, 0x0B1A33, 0x10233F]
            case "dust": return day ? [0x3A2813, 0x4A3318, 0x35260F] : [0x1A120A, 0x2B1D10, 0x1A130C]
            case "snow": return day ? [0x1E3A52, 0x264660, 0x223E55] : [0x0C1626, 0x16263D, 0x1C3049]
            case "cloud": return day ? [0x15293D, 0x1D3B54, 0x25465F] : [0x080D1C, 0x121A2E, 0x1A2540]
            default: return day ? [0x0A2B4D, 0x10406B, 0x1A4E75] : [0x050818, 0x0C1636, 0x141B45]
            }
        }
        switch scene {
            case "rain": return day ? [0xC9D6E2, 0xDCE5EC, 0xEDF1F4] : [0xC8D1E0, 0xD3DAE6, 0xE6EAF0]
            case "dust": return day ? [0xE9D3AE, 0xF2E3C8, 0xF7EEDD] : [0xE2D0B2, 0xE8D9C0, 0xF1E8D9]
            case "snow": return day ? [0xDCE8F2, 0xEAF2F8, 0xF7FAFC] : [0xCBD6E6, 0xDDE5F0, 0xECF0F6]
            case "cloud": return day ? [0xCFDDE9, 0xE1EAF1, 0xF1F5F8] : [0xCCD3E4, 0xD6DCEA, 0xE8EBF3]
            default: return day ? [0xA9D3F2, 0xCFE7F8, 0xF0F7FC] : [0xCDD3EA, 0xD8DDEF, 0xEBEBF6]
        }
    }

    /// The place to show after a sideways swipe of `dx` points (right is positive), or nil to stay.
    /// In Arabic the next place is on the left, so dragging right brings it in.
    static func swipeTarget(index: Int, count: Int, dx: Double, dy: Double) -> Int? {
        guard abs(dx) >= 70, abs(dx) > abs(dy) * 2 else { return nil }
        let t = index + (dx > 0 ? 1 : -1)
        return t >= 0 && t < count ? t : nil
    }

    /// Whether `hour` falls in the quiet hours; they may pass midnight. Equal ends mean none.
    static func inQuiet(hour: Int, from: Int, to: Int) -> Bool {
        from == to ? false : from < to ? (hour >= from && hour < to) : (hour >= from || hour < to)
    }
}
