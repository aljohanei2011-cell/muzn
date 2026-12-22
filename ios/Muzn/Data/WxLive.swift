import Foundation
import ActivityKit

/// Muzn 1.5: starts, updates and ends the storm, lightning and road Live Activities.
@MainActor
enum WxLive {
    /// Storm or lightning near the selected place; the storm wins when both are near.
    static func update(_ store: Store) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let e = store.extra, place = store.selected.name
        var state: WxAlertAttributes.ContentState?
        if let s = (e.storms ?? []).filter({ ($0.minutes ?? 999) <= 90 }).min(by: { ($0.minutes ?? 999) < ($1.minutes ?? 999) }), let m = s.minutes {
            state = .init(kind: "storm", title: m <= 10 ? "عاصفة رعدية فوقك أو قريبة جداً" : "عاصفة رعدية تتجه نحوك",
                          detail: "على بعد \(Int(s.km.rounded())) كم · تتحرك نحو \(Fmt.dir(s.dir)) · \(Int(s.speedKmh.rounded())) كم/س",
                          caption: "تصل بعد", value: "\(Int(s.km.rounded())) كم",
                          target: m <= 10 ? nil : Date().addingTimeInterval(Double(m) * 60), levels: [])
        } else if let km = e.lightningKm, km <= 30 {
            state = .init(kind: "lightning", title: km <= 10 ? "برق قريب جداً" : "برق قريب منك",
                          detail: (e.lightningAge.map { "آخر ضربة قبل \($0) د · " } ?? "") + "ابتعد عن الأماكن المكشوفة والماء",
                          caption: "أقرب ضربة", value: "\(Int(km.rounded())) كم", target: nil, levels: [])
        }
        let current = Activity<WxAlertAttributes>.activities.filter { $0.content.state.kind != "road" }
        guard let state else { current.forEach { a in Task { await a.end(nil, dismissalPolicy: .immediate) } }; return }
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(40 * 60))
        if let a = current.first, a.attributes.place == place {
            Task { await a.update(content) }
        } else {
            current.forEach { a in Task { await a.end(nil, dismissalPolicy: .immediate) } }
            _ = try? Activity.request(attributes: WxAlertAttributes(place: place), content: content, pushType: nil)
        }
    }

    /// A trip from the road screen: the next stop with weather to watch, counting down to arrival.
    static func startTrip(to dest: String, points: [RoadPoint]) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled, let last = points.last else { return }
        endTrip()
        let watch = points.first { $0.level >= 2 } ?? points.first { $0.level >= 1 }
        let title = watch.map { "الكيلو \(Int($0.km.rounded())) · " + ($0.reasons.first ?? "تقلبات") } ?? "طريق صافٍ حتى " + dest
        let detail = watch.map { "تصله نحو \(Fmt.dev.clock($0.eta)) · \(Fmt.t($0.temp))" } ?? "الوصول نحو \(Fmt.dev.clock(last.eta)) · \(Fmt.t(last.temp))"
        let state = WxAlertAttributes.ContentState(kind: "road", title: title, detail: detail, caption: "الوصول بعد",
                                                   value: Fmt.dev.clock(last.eta), target: last.eta, levels: points.map(\.level))
        let content = ActivityContent(state: state, staleDate: last.eta.addingTimeInterval(15 * 60))
        _ = try? Activity.request(attributes: WxAlertAttributes(place: dest), content: content, pushType: nil)
    }

    static func endTrip() {
        for a in Activity<WxAlertAttributes>.activities where a.content.state.kind == "road" { Task { await a.end(nil, dismissalPolicy: .immediate) } }
    }

    static func endAll() {
        for a in Activity<WxAlertAttributes>.activities { Task { await a.end(nil, dismissalPolicy: .immediate) } }
    }
}
