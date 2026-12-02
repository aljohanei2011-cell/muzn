import Foundation

/// Pure display rules shared by the weather screens (no UI, no model types), mirrored in
/// muzn/android/.../core/WxCore.kt and tested on both platforms (muzn/Tests).
enum WxCore {
    private static func t(_ ar: Bool, _ a: String, _ e: String) -> String { ar ? a : e }

    // MARK: Weather symbols

    /// One consistent line-icon set for every weather state the app shows.
    enum Glyph: String, CaseIterable {
        case sun, moon, partlyDay, partlyNight, cloud, fog, drizzle, rain, heavyRain, thunder, hail, snow, dust
    }

    /// WMO weather code (Open-Meteo) → symbol. `dusty` swaps a dry sky for the dust symbol.
    static func glyph(code: Int, day: Bool, dusty: Bool = false) -> Glyph {
        switch code {
        case 0: return dusty ? .dust : (day ? .sun : .moon)
        case 1, 2: return dusty ? .dust : (day ? .partlyDay : .partlyNight)
        case 3: return .cloud
        case 45, 48: return .fog
        case 51, 53, 55, 56, 57: return .drizzle
        case 61, 63, 66, 80, 81: return .rain
        case 65, 67, 82: return .heavyRain
        case 71, 73, 75, 77, 85, 86: return .snow
        case 95: return .thunder
        case 96, 99: return .hail
        default: return .cloud
        }
    }

    // MARK: Lightning by age

    /// Colour of a lightning pixel by how long ago it flashed (ARGB): bright yellow under 10 minutes,
    /// orange to 30, faded brown to 90, nothing after that.
    static func lightningColor(ageMin: Double) -> UInt32 {
        if ageMin < 10 { return 0xFFFF_E27A }
        if ageMin < 30 { return 0xEBFF_8A1F }
        if ageMin <= 90 { return 0xBE8A_6A52 }
        return 0
    }

    /// MTG lightning frames, oldest first (one alpha byte per pixel, `times` in minutes) → for each
    /// frame, ARGB pixels showing every flash seen up to that frame, coloured by its age then.
    static func lightningHistory(alphas: [[UInt8]], times: [Double], threshold: UInt8 = 24) -> [[UInt32]] {
        guard let n = alphas.first?.count, alphas.count == times.count else { return [] }
        var last = [Int](repeating: -1, count: n)
        var out: [[UInt32]] = []
        for k in alphas.indices {
            let a = alphas[k]
            for i in 0..<min(n, a.count) where a[i] > threshold { last[i] = k }
            var px = [UInt32](repeating: 0, count: n)
            for i in 0..<n where last[i] >= 0 { px[i] = lightningColor(ageMin: times[k] - times[last[i]]) }
            out.append(px)
        }
        return out
    }

    // MARK: Rain spell

    struct RainSpell: Equatable {
        /// Minutes from now until rain starts; 0 when it is raining now.
        var startMin: Int
        /// How long it lasts; nil when it is still raining at the end of the window.
        var durationMin: Int?
        /// Highest rate during the spell, mm per hour.
        var peakMMh: Double
    }

    /// First rain spell in `slots` (minutes from now, mm per hour), sorted by time.
    /// A slot counts as wet from 0.2 mm/h.
    static func rainSpell(_ slots: [(min: Double, mmh: Double)], wet: Double = 0.2) -> RainSpell? {
        let s = slots.sorted { $0.min < $1.min }
        guard let i = s.firstIndex(where: { $0.mmh >= wet && $0.min >= -15 }) else { return nil }
        let start = max(0, s[i].min)
        var peak = s[i].mmh
        var end: Double?
        for j in (i + 1)..<s.count {
            if s[j].mmh < wet { end = s[j].min; break }
            peak = max(peak, s[j].mmh)
        }
        return RainSpell(startMin: Int(start.rounded()), durationMin: end.map { Int(($0 - start).rounded()) }, peakMMh: peak)
    }

    // MARK: "What will happen" sentence

    static func rainKind(_ peak: Double, ar: Bool) -> String {
        peak >= 4 ? t(ar, "مطر غزير", "Heavy rain") : peak >= 1 ? t(ar, "مطر", "Rain") : t(ar, "مطر خفيف", "Light rain")
    }

    /// "خلال 35 دقيقة" / "خلال ساعة" / "خلال 3 ساعات".
    static func within(_ m: Int, ar: Bool) -> String {
        if m < 55 { return ar ? "خلال \(max(5, (m + 4) / 5 * 5)) دقيقة" : "within \(max(5, (m + 4) / 5 * 5)) min" }
        let h = Int((Double(m) / 60).rounded())
        if !ar { return h == 1 ? "within an hour" : "within \(h) hours" }
        switch h { case 1: return "خلال ساعة"; case 2: return "خلال ساعتين"; case 3...10: return "خلال \(h) ساعات"; default: return "خلال \(h) ساعة" }
    }

    /// "نحو 40 دقيقة" / "نحو ساعة" / "نحو ساعتين".
    static func span(_ m: Int, ar: Bool) -> String {
        if m < 50 { return ar ? "نحو \(max(10, (m + 5) / 10 * 10)) دقيقة" : "about \(max(10, (m + 5) / 10 * 10)) min" }
        let h = Int((Double(m) / 60).rounded())
        if !ar { return h == 1 ? "about an hour" : "about \(h) hours" }
        switch h { case 1: return "نحو ساعة"; case 2: return "نحو ساعتين"; case 3...10: return "نحو \(h) ساعات"; default: return "نحو \(h) ساعة" }
    }

    /// One sentence for the top of the weather screen.
    /// `lightning`: 0 none … 3 high over the next 3 hours; `dust`: 0 none … 3 high now.
    static func nowSentence(spell: RainSpell?, lightning: Int, gustKmh: Double, dust: Int, ar: Bool) -> String {
        var parts: [String] = []
        if let s = spell {
            let kind = rainKind(s.peakMMh, ar: ar)
            var p: String
            if s.startMin <= 5 {
                p = ar ? "\(kind) الآن" : "\(kind) now"
                if let d = s.durationMin { p += ar ? "، ويتوقف بعد \(span(d, ar: true))" : ", easing in \(span(d, ar: false))" }
            } else {
                p = "\(kind) \(within(s.startMin, ar: ar))"
                if let d = s.durationMin { p += ar ? "، ويستمر \(span(d, ar: true))" : ", lasting \(span(d, ar: false))" }
            }
            if lightning >= 2 { p += t(ar, " مع احتمال برق", " with possible lightning") }
            parts.append(p)
        } else {
            parts.append(t(ar, "لا مطر متوقع خلال الساعات الست القادمة", "No rain expected in the next six hours"))
            if lightning >= 2 { parts.append(t(ar, "مع احتمال برق قريب", "though lightning is possible nearby")) }
        }
        if gustKmh >= 50 { parts.append(ar ? "هبّات رياح حتى \(Int(gustKmh.rounded())) كم/س" : "gusts up to \(Int(gustKmh.rounded())) km/h") }
        if dust >= 3 { parts.append(t(ar, "وعاصفة غبار", "and a dust storm")) }
        else if dust >= 2 { parts.append(t(ar, "وغبار مثار", "and blowing dust")) }
        return parts.joined(separator: t(ar, "، ", ", ")) + "."
    }
}

// MARK: - Best window to go out

extension WxCore {
    /// One forecast hour, reduced to what decides whether it is pleasant to be outside.
    struct OutingHour: Equatable {
        var time: Double          // seconds since 1970
        var day: Int              // 0 today, 1 tomorrow…
        var feels: Double         // apparent temperature °C
        var wind: Double          // km/h
        var gust: Double          // km/h
        var prob: Double          // rain chance %
        var precip: Double        // mm in the hour
        var lightning: Int        // 0 none … 3 high
        var dust: Int             // 0 none … 3 high
    }

    /// 0–10: how pleasant the hour is outdoors (rain, lightning, heat or cold, wind, dust).
    static func outingScore(_ h: OutingHour) -> Double {
        var s = 10.0
        if h.precip >= 0.1 { s -= min(6, 2 + h.precip * 2) }
        s -= min(3, h.prob / 25)
        if h.lightning >= 2 { s -= 4 } else if h.lightning == 1 { s -= 1 }
        if h.feels < 18 { s -= min(6, (18 - h.feels) / 2.5) }
        if h.feels > 30 { s -= min(6, (h.feels - 30) / 1.5) }
        if h.wind > 20 { s -= min(4, (h.wind - 20) / 5) }
        if h.gust > 45 { s -= 1 }
        s -= [0, 1, 3, 6][max(0, min(3, h.dust))]
        return max(0, min(10, s))
    }

    struct OutingWindow: Equatable {
        var start: Int            // index of the first hour
        var end: Int              // index of the last hour (inclusive)
        var score: Double         // average score
    }

    /// Best run of 2–4 consecutive hours on one day; nil when no run is at least `floor` on
    /// average (and no hour in it is far below that). Longer runs win small ties.
    static func bestWindow(_ hs: [OutingHour], minLen: Int = 2, maxLen: Int = 4, floor: Double = 5) -> OutingWindow? {
        let scores = hs.map(outingScore)
        var best: (value: Double, w: OutingWindow)?
        for i in hs.indices {
            for len in minLen...maxLen where i + len <= hs.count {
                let r = i..<(i + len)
                guard r.dropFirst().allSatisfy({ hs[$0].day == hs[i].day && abs(hs[$0].time - hs[$0 - 1].time - 3600) < 60 }) else { break }
                let avg = r.map { scores[$0] }.reduce(0, +) / Double(len)
                guard avg >= floor, r.allSatisfy({ scores[$0] >= floor - 1 }) else { continue }
                let value = avg + 0.15 * Double(len - minLen)
                if best == nil || value > best!.value + 1e-9 { best = (value, OutingWindow(start: i, end: i + len - 1, score: avg)) }
            }
        }
        return best?.w
    }

    /// Label and level (2 excellent, 1 good, 0 fair) for a window score.
    static func windowLabel(_ score: Double, ar: Bool) -> (text: String, level: Int) {
        score >= 8 ? (t(ar, "ممتازة", "Excellent"), 2) : score >= 6.5 ? (t(ar, "جيدة", "Good"), 1) : (t(ar, "مقبولة", "Fair"), 0)
    }

    /// The four reasons shown under a window: temperature, wind, dust, rain.
    static func windowReasons(_ hs: ArraySlice<OutingHour>, ar: Bool) -> [(title: String, value: String)] {
        guard !hs.isEmpty else { return [] }
        let feels = hs.map(\.feels).reduce(0, +) / Double(hs.count)
        let wind = hs.map(\.wind).max() ?? 0
        let dust = hs.map(\.dust).max() ?? 0
        let mm = hs.map(\.precip).reduce(0, +), prob = hs.map(\.prob).max() ?? 0
        let tWord = feels < 18 ? t(ar, "باردة", "cool") : feels > 32 ? t(ar, "حارة", "hot") : t(ar, "معتدلة", "mild")
        let wWord = wind < 15 ? t(ar, "خفيفة", "light") : wind < 30 ? t(ar, "معتدلة", "moderate") : t(ar, "قوية", "strong")
        let dWords = ar ? ["لا يوجد", "خفيف", "مثار", "عاصفة"] : ["None", "Light", "Blowing", "Storm"]
        let rain = mm >= 0.1 ? (ar ? "\(String(format: "%.1f", mm)) ملم" : "\(String(format: "%.1f", mm)) mm")
            : prob >= 20 ? (ar ? "احتمال \(Int(prob))%" : "\(Int(prob))% chance") : t(ar, "غير متوقع", "Not expected")
        return [
            (t(ar, "الحرارة", "Temperature"), "\(Int(feels.rounded()))° \(tWord)"),
            (t(ar, "الرياح", "Wind"), (ar ? "\(Int(wind.rounded())) كم/س " : "\(Int(wind.rounded())) km/h ") + wWord),
            (t(ar, "الغبار", "Dust"), dWords[max(0, min(3, dust))]),
            (t(ar, "المطر", "Rain"), rain),
        ]
    }
}

// MARK: - Models: spread, revisions, accuracy

extension WxCore {
    /// Per hour across models: lowest, median and highest value (models may have fewer hours).
    static func spread(_ series: [[Double]]) -> [(lo: Double, median: Double, hi: Double)] {
        let n = series.map(\.count).max() ?? 0
        return (0..<n).compactMap { i in
            let v = series.compactMap { i < $0.count ? $0[i] : nil }.sorted()
            guard !v.isEmpty else { return nil }
            let m = v.count % 2 == 1 ? v[v.count / 2] : (v[v.count / 2 - 1] + v[v.count / 2]) / 2
            return (v[0], m, v[v.count - 1])
        }
    }

    enum Trend: Equatable { case rising, falling, steady }

    /// Oldest first. Steady unless the newest differs from the oldest by `minDelta` (and, when
    /// `relative`, by a quarter of the larger value too — right for rain, not for temperature).
    static func trend(_ v: [Double], minDelta: Double, relative: Bool = true) -> Trend {
        guard let f = v.first, let l = v.last, v.count >= 2 else { return .steady }
        let d = l - f
        if abs(d) < (relative ? max(minDelta, 0.25 * max(abs(f), abs(l))) : minDelta) { return .steady }
        return d > 0 ? .rising : .falling
    }

    /// "Why did the forecast change": the next 24 h as forecast 3, 2, 1 and 0 days ago (oldest first).
    static func revisionSentence(rain: [Double], tmax: [Double], ar: Bool) -> String {
        if (rain.max() ?? 0) >= 0.5 {
            switch trend(rain, minDelta: 1) {
            case .falling: return t(ar, "التوقع يتراجع منذ ثلاثة أيام: ثقة أقل في المطر.", "The forecast has been dropping for three days: less confidence in rain.")
            case .rising: return t(ar, "التوقع يزداد منذ ثلاثة أيام: المطر أرجح.", "The forecast has been rising for three days: rain is more likely.")
            case .steady: return t(ar, "التوقع ثابت منذ ثلاثة أيام: ثقة أعلى.", "The forecast has held for three days: more confidence.")
            }
        }
        switch trend(tmax, minDelta: 1.5, relative: false) {
        case .rising: return t(ar, "توقع الحرارة يرتفع منذ ثلاثة أيام.", "The temperature forecast has been rising for three days.")
        case .falling: return t(ar, "توقع الحرارة ينخفض منذ ثلاثة أيام.", "The temperature forecast has been falling for three days.")
        case .steady: return t(ar, "التوقع ثابت منذ ثلاثة أيام: ثقة أعلى.", "The forecast has held for three days: more confidence.")
        }
    }

    /// Mean absolute error where both exist; nil with fewer than `minPairs` pairs.
    static func meanAbsError(_ forecast: [Double?], _ truth: [Double?], minPairs: Int = 48) -> (mae: Double, n: Int)? {
        var sum = 0.0, n = 0
        for (f, o) in zip(forecast, truth) { if let f, let o { sum += abs(f - o); n += 1 } }
        return n >= minPairs ? (sum / Double(n), n) : nil
    }
}
