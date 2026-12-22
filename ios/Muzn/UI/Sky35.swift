import SwiftUI

/// 3.5: the page behind every screen follows the hour and the weather at the selected place.
/// The approved Madinah photo stays for rainy nights, and for everyone who turns the changing sky off.
struct SkyBackground: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var scheme
    /// Falling rain, clouds or stars on top («الآن» only).
    var live = false

    var body: some View {
        if let sky = store.sky, !store.usesPhoto(dark: scheme == .dark) {
            ZStack {
                LinearGradient(colors: MuznCore.skyColors(phase: sky.phase, scene: sky.scene, dark: scheme == .dark).map { Theme.fixed($0) },
                               startPoint: .top, endPoint: .bottom)
                if live && scheme == .dark && store.settings.animatedSky {
                    SkyBackdrop(scene: sky.scene, isDay: sky.phase != "night").opacity(0.7)
                }
            }
            .ignoresSafeArea()
        } else {
            NightBackground()
        }
    }
}

extension Store {
    /// Time of day and weather for the background, from the hours around now.
    var sky: (phase: String, scene: String)? {
        guard let f = forecast else { return nil }
        let now = Date()
        func day(_ offset: Double) -> Bool {
            let t = now.addingTimeInterval(offset)
            return f.hours.min { abs($0.time.timeIntervalSince(t)) < abs($1.time.timeIntervalSince(t)) }?.isDay ?? f.current.isDay
        }
        return (MuznCore.skyPhase(prev: day(-3600), now: day(0), next: day(3600)),
                MuznCore.skyScene(code: f.current.code, precip: f.current.precip, dusty: extra.dust(at: now) >= 2))
    }

    func usesPhoto(dark: Bool) -> Bool {
        guard settings.skyAuto, let s = sky else { return true }
        return dark && s.phase == "night" && s.scene == "rain"
    }

    /// Moves to the neighbouring place after a sideways swipe on the top of «الآن».
    func swipe(_ v: DragGesture.Value) {
        let all = allPlaces
        guard let i = all.firstIndex(where: { $0.id == selected.id }),
              let t = MuznCore.swipeTarget(index: i, count: all.count, dx: v.translation.width, dy: v.translation.height) else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(.snappy(duration: 0.3)) { select(all[t]) }
    }
}

/// Which place of how many is shown.
struct PlaceDots: View {
    @EnvironmentObject var store: Store
    var body: some View {
        let all = store.allPlaces
        if all.count > 1 && all.count <= 12 {
            HStack(spacing: 6) {
                ForEach(all) { p in
                    Circle().fill(p.id == store.selected.id ? Theme.text : Theme.text2.opacity(0.45)).frame(width: 7, height: 7)
                }
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("المدينة \((all.firstIndex { $0.id == store.selected.id } ?? 0) + 1) من \(all.count): \(store.selected.name)")
            .accessibilityAdjustableAction { d in
                guard let i = all.firstIndex(where: { $0.id == store.selected.id }) else { return }
                let t = i + (d == .increment ? 1 : -1)
                if all.indices.contains(t) { store.select(all[t]) }
            }
        }
    }
}
