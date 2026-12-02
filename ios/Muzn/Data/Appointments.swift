import Foundation

/// Appointments ("موعدي") kept on the device.
enum Appointments {
    private static let key = "appointments"

    static func load() -> [Appointment] {
        guard let d = UserDefaults.standard.data(forKey: key), let a = try? JSONDecoder().decode([Appointment].self, from: d) else { return [] }
        return a.sorted { $0.date < $1.date }
    }

    static func save(_ list: [Appointment]) {
        if let d = try? JSONEncoder().encode(list) { UserDefaults.standard.set(d, forKey: key) }
    }

    static func add(_ a: Appointment) { save(load() + [a]) }

    static func remove(_ id: String) { save(load().filter { $0.id != id }) }

    /// Drops appointments that ended more than a day ago.
    static func prune() { save(load().filter { $0.date > Date().addingTimeInterval(-86_400) }) }
}
