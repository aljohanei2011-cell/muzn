import Foundation

// Muzn 1.2 data shared by the app and its widget.

struct Warning: Codable, Hashable, Identifiable {
    var id: String
    var event: String
    var headline: String
    var level: Int
    var area: String
    var detail: String
    var onset: Date
    var expires: Date
    /// Each polygon as [lat, lon, lat, lon, …].
    var polygons: [[Double]]
    var web: String?

    func covers(lat: Double, lon: Double) -> Bool {
        polygons.contains { p in
            MuznCore.inside(lat: lat, lon: lon, stride(from: 0, to: p.count - 1, by: 2).map { (p[$0], p[$0 + 1]) })
        }
    }
}

struct StormNow: Codable, Hashable { var lat: Double; var lon: Double; var dir: Double; var speedKmh: Double; var minutes: Int?; var km: Double }
struct Cyclone: Codable, Hashable { var name: String; var level: String; var km: Double; var severity: String; var country: String }
struct WeekOutlook: Codable, Hashable { var start: Date; var tempAnomaly: Double; var rainAnomaly: Double }
struct SeaNow: Codable, Hashable { var wave: Double; var period: Double?; var water: Double? }
/// 3.1: air quality (CAMS), Yanbu sea wind, Yanbu–Madinah road status. Weather only.
struct AirNow: Codable, Hashable { var aqi: Double; var pm25: Double?; var pm10: Double?; var dust: Double? }
struct RoadStatus: Codable, Hashable { var verdict: String; var detail: String; var level: Int }
struct WadiRisk: Codable, Hashable { var name: String; var km: Double; var rain24: Double; var level: Int }

