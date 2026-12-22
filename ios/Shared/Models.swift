import Foundation

struct Place: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var lat: Double
    var lon: Double
    var isGPS = false
}

struct Current: Codable, Hashable {
    var time: Date
    var temp: Double
    var feels: Double
    var humidity: Double
    var dew: Double
    var code: Int
    var isDay: Bool
    var wind: Double
    var gust: Double
    var windDir: Double
    var precip: Double
    var uv: Double
    var visibility: Double?
}

struct Hour: Codable, Hashable, Identifiable {
    var time: Date
    var temp: Double
    var feels: Double
    var precip: Double
    var prob: Double
    var code: Int
    var isDay: Bool
    var wind: Double
    var gust: Double
    var uv: Double
    var humidity: Double
    var cape: Double
    var visibility: Double?
    var sw: Double? = nil
    var dni: Double? = nil
    var dhi: Double? = nil
    var pressure: Double? = nil
    var id: Date { time }
    var lightning: Int { MuznCore.lightningLevel(code: code, cape: cape, prob: prob, precip: precip) }
}

struct Quarter: Codable, Hashable { var time: Date; var precip: Double }

struct Day: Codable, Hashable, Identifiable {
    var date: Date
    var code: Int
    var tMax: Double
    var tMin: Double
    var precip: Double
    var prob: Double
    var gust: Double
    var uv: Double
    var sunrise: Date?
    var sunset: Date?
    var id: Date { date }
}

struct Forecast: Codable {
    var current: Current
    var hours: [Hour]
    var quarters: [Quarter]
    var days: [Day]
    var fetchedAt: Date
    /// 3.4: the place's own time zone (IANA name).
    var tz: String? = nil

    var futureHours: [Hour] { let n = Date().addingTimeInterval(-3600); return hours.filter { $0.time >= n } }
    var today: Day? { days.first { Zone.cal.isDateInToday($0.date) } }
    var yesterday: Day? { days.first { Zone.cal.isDateInYesterday($0.date) } }
    var futureDays: [Day] { let t = Zone.cal.startOfDay(for: Date()); return days.filter { $0.date >= t } }
}

struct DustHour: Codable, Hashable { var time: Date; var dust: Double }

/// Latest report from the nearest airport weather station (METAR).
struct Observation: Codable, Hashable {
    var id: String
    var name: String
    var km: Double
    var time: Date
    var temp: Double?
    var dew: Double?
    var windDir: Double?
    var windKmh: Double?
    var gustKmh: Double?
    var visibility: String?
    var weather: String?
}

struct OddsDay: Codable, Hashable, Identifiable {
    var date: Date
    var rain: Double
    var heavy: Double
    var tLo: Double
    var tMid: Double
    var tHi: Double
    var members: Int
    var id: Date { date }
}

/// Everything shown for one place beyond the forecast; each part may be missing.
struct Extras: Codable {
    var dust: [DustHour] = []
    var normals: [MuznCore.NormalDay]? = nil
    var observation: Observation? = nil
    var odds: [OddsDay] = []
    var fetchedAt = Date()
    // 1.2
    var warnings: [Warning]? = nil
    var satRain: Bool? = nil
    var storms: [StormNow]? = nil
    var cyclones: [Cyclone]? = nil
    var weeks: [WeekOutlook]? = nil
    var sea: SeaNow? = nil
    var pastDay: Double? = nil
    var pastWeek: Double? = nil
    var wadis: [WadiRisk]? = nil
    // 1.3
    var tide: TideInfo? = nil
    var lightningKm: Double? = nil
    var lightningAge: Int? = nil
    var records: String? = nil
    var verify: String? = nil
    // 3.1
    var air: AirNow? = nil
    var yanbuSea: SeaNow? = nil
    var yanbuWind: Double? = nil
    var roadYM: RoadStatus? = nil
    // 3.4
    /// The last request for official warnings failed or was incomplete.
    var warningsFailed: Bool? = nil
    var weeksAt: Date? = nil

    /// Official warnings still in force (a saved one may have ended since).
    var liveWarnings: [Warning] { let n = Date(); return (warnings ?? []).filter { $0.expires > n } }

    func dust(at t: Date) -> Int {
        guard let d = dust.min(by: { abs($0.time.timeIntervalSince(t)) < abs($1.time.timeIntervalSince(t)) }),
              abs(d.time.timeIntervalSince(t)) <= 5400 else { return 0 }
        return MuznCore.dustLevel(d.dust)
    }

    func normal(for d: Date) -> MuznCore.NormalDay? {
        let c = Zone.cal.dateComponents([.month, .day], from: d)
        let doy = MuznCore.dayOfYear(month: c.month ?? 1, day: c.day ?? 1)
        return normals?[safe: doy - 1]
    }
}

extension MuznCore {
    /// Normal for one day of the year, stored compactly (365 per place).
    struct NormalDay: Codable, Hashable { var tMax: Double; var tMin: Double; var rainChance: Double }
}
