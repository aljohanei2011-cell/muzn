import Foundation

/// Muzn 2.0: prayer times (Umm al-Qura), moon, heat stress, activities, garden and solar. Pure functions, mirrored in Kotlin.
enum Muzn20 {
    // MARK: Prayer times, Umm al-Qura: Fajr at 18.5°, Asr at shadow 1, Isha 90 min after Maghrib (120 in Ramadan)

    static let prayerNames = ["الفجر", "الشروق", "الظهر", "العصر", "المغرب", "العشاء"]

    private static let d2r = Double.pi / 180
    private static func fix(_ a: Double, _ b: Double) -> Double { a - b * floor(a / b) }

    static func julian(_ y0: Int, _ m0: Int, _ d: Int) -> Double {
        var y = y0, m = m0
        if m <= 2 { y -= 1; m += 12 }
        let a = y / 100, b = 2 - a + a / 4
        return floor(365.25 * Double(y + 4716)) + floor(30.6001 * Double(m + 1)) + Double(d) + Double(b) - 1524.5
    }

    /// Declination (°) and equation of time (hours).
    static func sun(_ jd: Double) -> (decl: Double, eqt: Double) {
        let d = jd - 2451545.0
        let g = fix(357.529 + 0.98560028 * d, 360), q = fix(280.459 + 0.98564736 * d, 360)
        let l = fix(q + 1.915 * sin(g * d2r) + 0.020 * sin(2 * g * d2r), 360), e = 23.439 - 0.00000036 * d
        let ra = atan2(cos(e * d2r) * sin(l * d2r), cos(l * d2r)) / d2r / 15
        return (asin(sin(e * d2r) * sin(l * d2r)) / d2r, q / 15 - fix(ra, 24))
    }

    /// Minutes after local midnight: Fajr, sunrise, Dhuhr, Asr, Maghrib, Isha.
    static func prayerTimes(year: Int, month: Int, day: Int, lat: Double, lon: Double, tz: Double, ramadan: Bool = false) -> [Int] {
        let jd = julian(year, month, day) - lon / (15 * 24)
        func mid(_ t: Double) -> Double { fix(12 - sun(jd + t).eqt, 24) }
        func angle(_ a: Double, _ t: Double, before: Bool) -> Double {
            let decl = sun(jd + t).decl
            let c = (-sin(a * d2r) - sin(decl * d2r) * sin(lat * d2r)) / (cos(decl * d2r) * cos(lat * d2r))
            let h = acos(max(-1, min(1, c))) / d2r / 15
            return mid(t) + (before ? -h : h)
        }
        func asr(_ t: Double) -> Double {
            let decl = sun(jd + t).decl
            return angle(-atan(1 / (1 + tan(abs(lat - decl) * d2r))) / d2r, t, before: false)
        }
        let raw = [angle(18.5, 5 / 24, before: true), angle(0.833, 6 / 24, before: true), mid(12 / 24), asr(13 / 24), angle(0.833, 18 / 24, before: false)]
        var m = raw.map { Int((($0 + tz - lon / 15) * 60).rounded()) }
        m.append(m[4] + (ramadan ? 120 : 90))
        return m
    }

    // MARK: Moon

    /// Phase 0…1 (0 new, 0.5 full) and lit fraction 0…1.
    static func moon(jd: Double) -> (phase: Double, lit: Double) {
        let p = fix((jd - 2451550.1) / 29.530588853, 1)
        return (p, (1 - cos(2 * Double.pi * p)) / 2)
    }

    static func moonName(_ p: Double) -> String {
        switch p {
        case ..<0.03, 0.97...: return "محاق"
        case ..<0.22: return "هلال متزايد"
        case ..<0.28: return "تربيع أول"
        case ..<0.47: return "أحدب متزايد"
        case ..<0.53: return "بدر"
        case ..<0.72: return "أحدب متناقص"
        case ..<0.78: return "تربيع أخير"
        default: return "هلال متناقص"
        }
    }

    // MARK: Heat stress

    /// Shade WBGT estimate (°C) from temperature and humidity (Australian BoM approximation).
    static func wbgt(temp: Double, rh: Double) -> Double {
        let e = rh / 100 * 6.105 * exp(17.27 * temp / (237.7 + temp))
        return 0.567 * temp + 0.393 * e + 3.94
    }

    /// 0 comfortable, 1 caution, 2 high, 3 danger.
    static func wbgtLevel(_ w: Double) -> Int { w < 28 ? 0 : w < 30 ? 1 : w < 32 ? 2 : 3 }
    static let wbgtNames = ["مريح", "انتبه", "مرتفع", "خطر"]

    // MARK: Activities

    struct ActHour {
        var hour: Int
        var temp: Double
        var rh: Double
        var precip: Double
        var prob: Double
        var wind: Double
        var gust: Double
        var code: Int
        var dust: Int
        var isDay: Bool
    }

    struct Activity: Equatable {
        var key: String
        var name: String
        var level: Int
        var reason: String
    }

    static let levelNames = ["غير مناسب", "مقبول", "جيد", "ممتاز"]

    static func hourText(_ h: Int) -> String { "\(h % 12 == 0 ? 12 : h % 12) \(h < 12 ? "ص" : "م")" }

    /// Next 48 hours from now (index 0 = this hour) and the moon's lit fraction tonight.
    static func activities(_ hs: [ActHour], moonLit: Double) -> [Activity] {
        guard hs.count >= 12 else { return [] }
        let day = Array(hs.prefix(24)), light = day.filter(\.isDay), dark = day.filter { !$0.isDay }
        var out: [Activity] = []

        let lt = light.isEmpty ? day : light
        let kashta: (Int, String)
        if lt.contains(where: { $0.prob >= 50 || $0.precip >= 0.5 }) { kashta = (0, "مطر متوقع") }
        else if (lt.map(\.dust).max() ?? 0) >= 2 { kashta = (0, "غبار يحدّ من الرؤية") }
        else if (lt.map(\.gust).max() ?? 0) >= 45 { kashta = (0, "رياح قوية") }
        else if (lt.map(\.temp).max() ?? 0) >= 40 { kashta = (1, "حار، الأفضل بعد العصر") }
        else if (lt.map(\.temp).min() ?? 20) <= 5 { kashta = (1, "برد شديد، جهّز الحطب") }
        else if (lt.map(\.gust).max() ?? 0) < 30 && (lt.map(\.temp).max() ?? 0) <= 32 { kashta = (3, "جو مناسب وهادئ") }
        else { kashta = (2, "مقبول مع بعض الرياح أو الحرارة") }
        out.append(Activity(key: "kashta", name: "الكشتة والبر", level: kashta.0, reason: kashta.1))

        let rain48 = hs.prefix(48).reduce(0) { $0 + $1.precip }, dust48 = hs.prefix(48).map(\.dust).max() ?? 0
        let gust48 = hs.prefix(48).map(\.gust).max() ?? 0
        let wash: (Int, String) = rain48 >= 1 ? (0, "مطر متوقع خلال يومين") : dust48 >= 2 ? (0, "غبار متوقع خلال يومين")
            : gust48 >= 50 ? (1, "رياح قد تثير الأتربة") : (3, "لا مطر ولا غبار ليومين")
        out.append(Activity(key: "wash", name: "غسيل السيارة", level: wash.0, reason: wash.1))

        let runs = day.filter { $0.precip < 0.2 && $0.dust < 2 }
        if let best = runs.min(by: { wbgt(temp: $0.temp, rh: $0.rh) < wbgt(temp: $1.temp, rh: $1.rh) }) {
            let w = wbgt(temp: best.temp, rh: best.rh)
            out.append(Activity(key: "run", name: "الجري والمشي", level: w < 25 ? 3 : w < 28 ? 2 : w < 31 ? 1 : 0,
                                reason: "أفضل وقت \(hourText(best.hour)) · \(Int(best.temp.rounded()))°"))
        } else {
            out.append(Activity(key: "run", name: "الجري والمشي", level: 0, reason: "مطر أو غبار طوال اليوم"))
        }

        let fly = lt.filter { $0.gust < 25 && $0.prob < 30 && $0.dust < 2 }
        if let calm = fly.min(by: { $0.gust < $1.gust }) {
            out.append(Activity(key: "drone", name: "طيران الدرون", level: calm.gust < 15 ? 3 : calm.gust < 20 ? 2 : 1,
                                reason: "أهدأ وقت \(hourText(calm.hour)) · هبّات \(Int(calm.gust.rounded())) كم/س"))
        } else {
            out.append(Activity(key: "drone", name: "طيران الدرون", level: 0, reason: "رياح أو مطر أو غبار"))
        }

        let nt = dark.isEmpty ? day : dark
        let clear = Double(nt.filter { $0.code <= 1 }.count) / Double(nt.count)
        let stars: (Int, String) = clear < 0.5 ? (0, "سحب الليلة") : (nt.map(\.dust).max() ?? 0) >= 2 ? (0, "غبار الليلة")
            : moonLit < 0.3 ? (3, "سماء صافية والقمر خافت") : moonLit < 0.7 ? (2, "صافية والقمر متوسط الإضاءة") : (1, "صافية لكن القمر ساطع")
        out.append(Activity(key: "stars", name: "رصد النجوم", level: stars.0, reason: stars.1))
        return out
    }

    // MARK: Garden and solar

    /// One line of watering advice from rain due in 48 hours (mm), today's evaporation (mm) and topsoil moisture (m³/m³).
    static func garden(rain48: Double, et0: Double, soil: Double?) -> String {
        if rain48 >= 5 { return "لا تسقِ، المطر قادم (\(Int(rain48.rounded())) مم خلال يومين)" }
        if let s = soil, s >= 0.25 { return "التربة رطبة، أجّل السقي" }
        let e = String(format: "%.1f", et0)
        if et0 >= 5 { return "اسقِ اليوم، التبخر عالٍ (\(e) مم)" }
        if et0 >= 3 { return "سقي معتدل يكفي (التبخر \(e) مم)" }
        return "سقي خفيف يكفي (التبخر \(e) مم)"
    }

    /// Expected output (kWh) of a system of kWp from hourly shortwave radiation (W/m²), with 80% performance.
    static func solarKWh(_ sw: [Double], kWp: Double) -> Double { sw.reduce(0) { $0 + max(0, $1) } / 1000 * kWp * 0.8 }
}
