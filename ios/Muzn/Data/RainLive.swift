import Foundation
import ActivityKit

/// Starts, updates and ends the rain Live Activity from the latest forecast.
@MainActor
enum RainLive {
    static func update(_ store: Store) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled, let f = store.forecast else { return }
        let current = Activity<RainAttributes>.activities.first
        guard let s = Read.spell(f), s.startMin <= 120 else { end(); return }
        let start = Date().addingTimeInterval(Double(s.startMin) * 60)
        let state = RainAttributes.ContentState(start: start, end: s.durationMin.map { start.addingTimeInterval(Double($0) * 60) },
                                                peak: s.peakMMh, sentence: Read.now(f, dustLevel: store.extra.dust(at: Date())),
                                                bars: Read.nextTwoHours(f))
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(45 * 60))
        if let a = current, a.attributes.place == store.selected.name {
            Task { await a.update(content) }
        } else {
            end()
            _ = try? Activity.request(attributes: RainAttributes(place: store.selected.name), content: content, pushType: nil)
        }
    }

    static func end() {
        for a in Activity<RainAttributes>.activities { Task { await a.end(nil, dismissalPolicy: .immediate) } }
    }
}
