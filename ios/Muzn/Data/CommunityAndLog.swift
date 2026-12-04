import Foundation
import CoreLocation

/// Crowd-sourced field report (Muzn 2.3)
struct FieldReport: Codable, Identifiable, Hashable {
    enum Kind: String, Codable, CaseIterable {
        case wadiFlow = "جريان وادٍ"
        case waterPool = "تجمع مياه"
        case denseDust = "غبار كثيف"
        case hail = "تساقط بَرَد"
        var icon: String {
            switch self {
            case .wadiFlow: return "water.waves"
            case .waterPool: return "drop.triangle.fill"
            case .denseDust: return "aqi.medium"
            case .hail: return "cloud.hail.fill"
            }
        }
    }
    var id: String = UUID().uuidString
    var kind: Kind
    var note: String
    var lat: Double
    var lon: Double
    var createdAt: Date = Date()
    var confirmations: Int = 1

    var isActive: Bool { Date().timeIntervalSince(createdAt) < 7200 } // Valid for 2 hours
}

/// Annual & Seasonal Rain Memory Log (Muzn 2.3)
struct RainLogEntry: Codable, Identifiable, Hashable {
    var id: String // yyyy-MM-dd|placeId
    var date: Date
    var placeName: String
    var mm: Double
}

@MainActor
final class FieldAndLogStore: ObservableObject {
    static let shared = FieldAndLogStore()
    @Published var reports: [FieldReport] = []
    @Published var rainLogs: [RainLogEntry] = []

    private let reportsKey = "field_reports_v1"
    private let logsKey = "rain_logs_v1"

    init() {
        if let d = UserDefaults.standard.data(forKey: reportsKey),
           let r = try? JSONDecoder().decode([FieldReport].self, from: d) {
            reports = r.filter(\.isActive)
        }
        if let d = UserDefaults.standard.data(forKey: logsKey),
           let l = try? JSONDecoder().decode([RainLogEntry].self, from: d) {
            rainLogs = l
        }
    }

    func addReport(kind: FieldReport.Kind, note: String, lat: Double, lon: Double) {
        reports.removeAll { !$0.isActive }
        reports.insert(FieldReport(kind: kind, note: note, lat: lat, lon: lon), at: 0)
        saveReports()
    }

    func confirmReport(_ id: String) {
        if let idx = reports.firstIndex(where: { $0.id == id }) {
            reports[idx].confirmations += 1
            saveReports()
        }
    }

    func recordRain(placeId: String, placeName: String, mm: Double) {
        guard mm >= 0.5 else { return }
        let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"
        let key = "\(df.string(from: Date()))|\(placeId)"
        if let idx = rainLogs.firstIndex(where: { $0.id == key }) {
            rainLogs[idx].mm = max(rainLogs[idx].mm, mm)
        } else {
            rainLogs.insert(RainLogEntry(id: key, date: Date(), placeName: placeName, mm: mm), at: 0)
        }
        if let d = try? JSONEncoder().encode(Array(rainLogs.prefix(200))) {
            UserDefaults.standard.set(d, forKey: logsKey)
        }
    }

    var totalLoggedMm: Double { rainLogs.reduce(0) { $0 + $1.mm } }
    var rainyDaysCount: Int { rainLogs.count }

    private func saveReports() {
        if let d = try? JSONEncoder().encode(reports) {
            UserDefaults.standard.set(d, forKey: reportsKey)
        }
    }
}
