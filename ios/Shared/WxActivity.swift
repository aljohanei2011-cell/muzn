import Foundation
#if canImport(ActivityKit)
import ActivityKit

/// Muzn 1.5: one Live Activity type for an approaching storm, nearby lightning and a road trip.
struct WxAlertAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// "storm", "lightning" or "road".
        var kind: String
        var title: String
        var detail: String
        /// Small caption over the big value ("تصل بعد", "أقرب ضربة", "الوصول بعد").
        var caption: String
        /// Big value when there is nothing to count down ("8 كم").
        var value: String
        /// Counts down to this time when set (storm arrival, trip arrival).
        var target: Date?
        /// Road: risk level per stop (0…3); empty otherwise.
        var levels: [Int]
    }
    var place: String
}
#endif
