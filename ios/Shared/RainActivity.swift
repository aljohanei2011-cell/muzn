import Foundation
#if canImport(ActivityKit)
import ActivityKit

/// Live Activity that follows approaching rain on the lock screen and Dynamic Island.
struct RainAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var start: Date
        var end: Date?
        var peak: Double
        var sentence: String
        /// Next two hours in 15-minute steps, mm per hour.
        var bars: [Double]
    }
    var place: String
}
#endif
