import Foundation

// Muzn 1.3 shared types.

extension Fmt {
    /// "قبل ٣ أيام" style age for things that can be old (model run times).
    static func agoLong(_ d: Date) -> String {
        let h = Int(Date().timeIntervalSince(d) / 3600)
        return h < 48 ? ago(d) : "قبل \(h / 24) يوماً"
    }
}

/// Sea level high or low from Open-Meteo Marine.
struct TideEx: Codable, Hashable {
    var time: Date
    var level: Double
    var high: Bool
}

struct TideInfo: Codable, Hashable {
    var extremes: [TideEx]
    var level: Double?
    var rising: Bool?
}

/// One stop on a road trip with the weather expected when the driver arrives.
struct RoadPoint: Hashable, Identifiable {
    var km: Double
    var lat: Double
    var lon: Double
    var eta: Date
    var level: Int
    var reasons: [String]
    var temp: Double
    var id: Double { km }
}

/// An appointment whose weather the app watches.
struct Appointment: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var placeName: String
    var lat: Double
    var lon: Double
    var date: Date
    var lastLevel: Int?
}
