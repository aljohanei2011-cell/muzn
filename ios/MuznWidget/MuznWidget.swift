import WidgetKit
import SwiftUI
import CoreLocation
import AppIntents

struct WxEntry: TimelineEntry, Codable {
    var date: Date
    var place: String
    var temp: Double
    var code: Int
    var isDay: Bool
    var tMax: Double
    var tMin: Double
    var sentence: String
    var bars: [Double]
    var days: [Day]
    var ok: Bool
    /// Rain expected in the next hour (mm), for the lock-screen gauge.
    var rain1h: Double? = nil
    /// 1.5: start of rain due within two hours, for a live countdown.
    var rainStart: Date? = nil
    var rainKind: String? = nil
    /// 2.3 large widget: next hours (temp + code) and current feels/wind.
    var hours: [Hour] = []
    var feels: Double? = nil
    var wind: Double? = nil
    /// 3.0: next prayer for the live countdown.
    var prayerName: String? = nil
    var prayerDate: Date? = nil

    /// Rain still ahead (the countdown runs by itself between updates).
    var rainSoon: Date? { rainStart.flatMap { $0 > Date() ? $0 : nil } }

    static let sample = WxEntry(date: Date(), place: "الرياض", temp: 24, code: 2, isDay: true, tMax: 29, tMin: 17,
                                sentence: "مطر خفيف خلال 40 دقيقة، ويستمر نحو ساعة.", bars: [0, 0, 0.3, 0.8, 1.2, 0.9, 0.4, 0.1], days: [], ok: true)
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> WxEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (WxEntry) -> Void) {
        if context.isPreview { completion(.sample); return }
        Task { completion(await load()) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WxEntry>) -> Void) {
        Task {
            let e = await load()
            completion(Timeline(entries: [e], policy: .after(Date().addingTimeInterval(e.ok ? 30 * 60 : 10 * 60))))
        }
    }

    private func load() async -> WxEntry {
        let loc: CLLocation? = await MainActor.run { CLLocationManager().location }
        var name = "الرياض", lat = 24.7136, lon = 46.6753
        if let l = loc {
            lat = l.coordinate.latitude; lon = l.coordinate.longitude
            let marks = try? await CLGeocoder().reverseGeocodeLocation(l, preferredLocale: Locale(identifier: "ar"))
            name = marks?.first?.locality ?? marks?.first?.administrativeArea ?? "موقعي"
        }
        let key = "last_entry"
        guard let f = try? await API.forecast(lat: lat, lon: lon, days: 6) else {
            if let d = UserDefaults.standard.data(forKey: key), var e = try? JSONDecoder().decode(WxEntry.self, from: d) { e.date = Date(); return e }
            var e = WxEntry.sample; e.ok = false; e.sentence = "تعذّر التحديث"; return e
        }
        let prayer = Self.nextPrayer(lat: lat, lon: lon)
        let spell = Read.spell(f).flatMap { $0.startMin <= 120 && $0.startMin > 5 ? $0 : nil }
        let e = WxEntry(date: Date(), place: name, temp: f.current.temp, code: f.current.code, isDay: f.current.isDay,
                        tMax: f.today?.tMax ?? f.current.temp, tMin: f.today?.tMin ?? f.current.temp,
                        sentence: Read.now(f, dustLevel: 0), bars: Read.nextTwoHours(f), days: Array(f.futureDays.prefix(5)), ok: true,
                        rain1h: Read.nextTwoHours(f).prefix(4).reduce(0, +) / 4,
                        rainStart: spell.map { Date().addingTimeInterval(Double($0.startMin) * 60) },
                        rainKind: spell.map { WxCore.rainKind($0.peakMMh, ar: true)},
                        hours: Array(f.futureHours.prefix(8)), feels: f.current.feels, wind: f.current.wind,
                        prayerName: prayer?.name, prayerDate: prayer?.date)
        if let d = try? JSONEncoder().encode(e) { UserDefaults.standard.set(d, forKey: key) }
        return e
    }
}

extension Provider {
    /// Next prayer (Umm al-Qura), rolling to tomorrow's Fajr after Isha.
    static func nextPrayer(lat: Double, lon: Double, now: Date = Date()) -> (name: String, date: Date)? {
        for offset in [0, 1] {
            let day = Calendar.current.date(byAdding: .day, value: offset, to: now) ?? now
            let c = Calendar.current.dateComponents([.year, .month, .day], from: day)
            let ramadan = Calendar(identifier: .islamicUmmAlQura).component(.month, from: day) == 9
            let tz = Double(TimeZone.current.secondsFromGMT(for: day)) / 3600
            let start = Calendar.current.startOfDay(for: day)
            let times = Muzn20.prayerTimes(year: c.year ?? 2026, month: c.month ?? 1, day: c.day ?? 1,
                                           lat: lat, lon: lon, tz: tz, ramadan: ramadan)
                .map { start.addingTimeInterval(Double($0) * 60) }
            for (i, t) in times.enumerated() where t > now && i != 1 {
                return (Muzn20.prayerNames[i], t)
            }
        }
        return nil
    }
}

struct WidgetBody: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    private var fg: Color { scheme == .dark ? .white : Theme.text }
    private var fg2: Color { scheme == .dark ? Color(white: 0.82) : Theme.text2 }
    @ViewBuilder private var prayerRow: some View {
        if let n = e.prayerName, let d = e.prayerDate, d > Date() {
            HStack(spacing: 5) {
                Image(systemName: "moon.stars").font(.system(size: 11)).foregroundStyle(Theme.gold)
                Text(n + " بعد").font(.system(size: 11, weight: .semibold)).foregroundStyle(fg)
                Text(timerInterval: Date()...d, countsDown: true, showsHours: true)
                    .font(.system(size: 12, weight: .bold).monospacedDigit()).foregroundStyle(Theme.gold)
                    .environment(\.layoutDirection, .leftToRight)
            }.padding(.horizontal, 8).padding(.vertical, 4)
             .background { Capsule().fill(.ultraThinMaterial.opacity(0.55)) }
             .overlay { Capsule().stroke(Theme.gold.opacity(0.5), lineWidth: 1) }
        }
    }
    let e: WxEntry

    var body: some View {
        switch family {
        case .systemSmall: small
        case .systemMedium: medium
        case .systemLarge, .systemExtraLarge: large
        case .accessoryCircular:
            // The ring fills with the rain expected in the next hour (full at 2 mm).
            Gauge(value: min(1, (e.rain1h ?? 0) / 2)) {
                Image(systemName: "drop.fill")
            } currentValueLabel: {
                Text(Fmt.t(e.temp)).font(.system(size: 14, weight: .semibold))
            }
            .gaugeStyle(.accessoryCircular)
        case .accessoryInline:
            if let r = e.rainSoon { Text("المطر بعد ") + Text(r, style: .timer) } else { Text("\(Fmt.t(e.temp)) · \(e.sentence)") }
        default:
            if let r = e.rainSoon {
                VStack(alignment: .leading, spacing: 1) {
                    Text((e.rainKind ?? "مطر") + " · " + e.place).font(.system(size: 12)).lineLimit(1)
                    HStack(spacing: 6) {
                        Text("المطر بعد").font(.system(size: 13, weight: .semibold))
                        Text(timerInterval: Date()...r, countsDown: true, showsHours: false)
                            .font(.system(size: 20, weight: .semibold).monospacedDigit()).environment(\.layoutDirection, .leftToRight)
                    }
                    Bars(values: e.bars, maxValue: max(2, e.bars.max() ?? 0), highlight: peak).frame(height: 14)
                }
            } else {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(e.place) \(Fmt.t(e.temp))").font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(e.sentence).font(.system(size: 11)).lineLimit(2)
                }
                Bars(values: e.bars, maxValue: max(2, e.bars.max() ?? 0), highlight: nil).frame(width: 40, height: 30)
            }
            }
        }
    }

    private var peak: Int? { e.bars.indices.max(by: { e.bars[$0] < e.bars[$1] }).flatMap { e.bars[$0] > 0.05 ? $0 : nil } }

    /// Big countdown to rain in the cyan of the mockups, or the temperature.
    @ViewBuilder private var headline: some View {
        if let r = e.rainSoon {
            VStack(alignment: .leading, spacing: 0) {
                Text("المطر بعد").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.cyan)
                Text(timerInterval: Date()...r, countsDown: true, showsHours: false)
                    .font(.system(size: 34, weight: .semibold).monospacedDigit()).foregroundStyle(Theme.cyan)
                    .environment(\.layoutDirection, .leftToRight)
            }
        } else {
            Text(Fmt.t(e.temp)).font(.system(size: 56, weight: .bold)).foregroundStyle(fg)
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(e.place).font(.system(size: 12)).foregroundStyle(fg2).lineLimit(1)
                Spacer()
                WxGlyph(code: e.code, day: e.isDay, size: 26, onDark: true)
            }
            headline
            prayerRow
            Spacer(minLength: 0)
            Text(e.sentence).font(.system(size: 11, weight: .medium)).foregroundStyle(fg).lineLimit(3)
            Text("ع \(Fmt.t(e.tMax)) · ص \(Fmt.t(e.tMin))").font(.system(size: 10)).foregroundStyle(fg2)
        }
    }

    private var medium: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(e.place).font(.system(size: 12)).foregroundStyle(fg2).lineLimit(1)
                headline
                Spacer(minLength: 0)
                Text(e.sentence).font(.system(size: 11, weight: .medium)).foregroundStyle(fg).lineLimit(3)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 6) {
                Text("مطر الساعتين").font(.system(size: 11)).foregroundStyle(fg2)
                Bars(values: e.bars, maxValue: max(2, e.bars.max() ?? 0), highlight: peak).frame(height: 54)
                HStack(spacing: 6) {
                    ForEach(e.days.prefix(4)) { d in
                        VStack(spacing: 1) {
                            WxGlyph(code: d.code, size: 18, onDark: true)
                            Text(Fmt.t(d.tMax)).font(.system(size: 11, weight: .medium)).foregroundStyle(fg)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
    }
}

extension WidgetBody {
    /// Large widget (Weather Strip / CARROT style): now + rain strip + hours + days.
    var large: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(e.place).font(.system(size: 13, weight: .semibold)).foregroundStyle(fg2).lineLimit(1)
                    headline
                    prayerRow
                    Text(e.sentence).font(.system(size: 12, weight: .medium)).foregroundStyle(fg).lineLimit(2)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    WxGlyph(code: e.code, day: e.isDay, size: 44, onDark: true)
                    Button(intent: RefreshWidgetIntent()) {
                        Image(systemName: "arrow.clockwise").font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.cyan)
                            .frame(width: 44, height: 44)
                            .background { Circle().fill(.white.opacity(0.12)).frame(width: 32, height: 32) }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("تحديث")
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("مطر الساعتين").font(.system(size: 11)).foregroundStyle(fg2)
                Bars(values: e.bars, maxValue: max(2, e.bars.max() ?? 0), highlight: peak).frame(height: 44)
            }
            if !e.hours.isEmpty {
                HStack(spacing: 6) {
                    ForEach(Array(e.hours.prefix(family == .systemExtraLarge ? 12 : 8).enumerated()), id: \.offset) { _, h in
                        VStack(spacing: 2) {
                            Text(Fmt.hour(h.time)).font(.system(size: 10)).foregroundStyle(fg2)
                            WxGlyph(code: h.code, day: h.isDay, size: 20, onDark: true)
                            Text(Fmt.t(h.temp)).font(.system(size: 12, weight: .semibold)).foregroundStyle(fg)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            Divider().overlay(.white.opacity(0.15))
            ForEach(e.days.prefix(5)) { d in
                HStack(spacing: 8) {
                    Text(Fmt.weekday(d.date)).font(.system(size: 12, weight: .medium)).foregroundStyle(fg)
                        .frame(width: 64, alignment: .leading)
                    WxGlyph(code: d.code, size: 20, onDark: true)
                    if d.prob >= 20 {
                        Text("\(Int(d.prob))٪").font(.system(size: 11)).foregroundStyle(Theme.cyan)
                    }
                    Spacer()
                    Text(Fmt.t(d.tMin)).font(.system(size: 12)).foregroundStyle(fg2)
                    Capsule().fill(LinearGradient(colors: [Theme.cyan, Theme.amber],
                                                  startPoint: .leading, endPoint: .trailing))
                        .frame(width: 56, height: 5)
                    Text(Fmt.t(d.tMax)).font(.system(size: 12, weight: .semibold)).foregroundStyle(fg)
                }
            }
        }
    }
}

/// Interactive widget button: ask WidgetKit for a fresh timeline.
struct RefreshWidgetIntent: AppIntent {
    static var title: LocalizedStringResource = "تحديث مُزن"
    func perform() async throws -> some IntentResult {
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

/// Bars for the widget (no app colours that depend on the light/dark card).
struct Bars: View {
    let values: [Double]
    var maxValue: Double
    var highlight: Int?
    var body: some View {
        GeometryReader { g in
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(values.indices, id: \.self) { i in
                    ZStack(alignment: .bottom) {
                        Capsule().fill(Color.white.opacity(0.1))
                        if values[i] > 0.02 {
                            Capsule().fill(i == highlight ? Theme.cyan : Theme.cyan.opacity(0.55))
                                .frame(height: max(4, g.size.height * CGFloat(min(1, values[i] / maxValue))))
                        }
                    }
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}

struct MuznWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MuznWeather", provider: Provider()) { e in
            WidgetBody(e: e)
                .environment(\.layoutDirection, .rightToLeft)
                .containerBackground(for: .widget) {
                WidgetBackdrop(code: e.code, isDay: e.isDay)
            }
        }
        .configurationDisplayName("مُزن")
        .description("الحرارة الآن والمطر في الساعتين القادمتين، وعلى شاشة القفل حلقة المطر للساعة القادمة.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

@main
struct MuznWidgets: WidgetBundle {
    var body: some Widget {
        MuznWidget()
        RainActivityWidget()
        WxAlertActivityWidget()
    }
}


/// 3.0: same glass in both modes — rainy night (dark) / dawn (light).
struct WidgetBackdrop: View {
    @Environment(\.colorScheme) private var scheme
    let code: Int
    let isDay: Bool
    var body: some View {
        ZStack {
            if scheme == .dark {
                Theme.skyGradient(code: code, isDay: false)
            } else {
                LinearGradient(colors: [Theme.fixed(0xFDEBD2), Theme.fixed(0xF9D9C4), Theme.fixed(0xDCEFF8)],
                               startPoint: .top, endPoint: .bottom)
            }
            LinearGradient(colors: [.white.opacity(scheme == .dark ? 0.16 : 0.45), .clear],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}
