import SwiftUI

// Muzn 1.2 cards on the "الآن" screen.

extension Warning {
    var color: Color { level >= 3 ? Theme.red : level == 2 ? Theme.fixed(0xF08A1F) : Theme.fixed(0xE8B500) }
    var levelName: String { ["", "أصفر", "برتقالي", "أحمر"][max(1, min(3, level))] }
}

/// Official NCM warnings covering the place.
struct WarningsCard: View {
    let warnings: [Warning]
    /// The feed could not be read: say so instead of looking like "no warnings".
    var unknown = false
    @State private var open = false

    var body: some View {
        if let w = warnings.first {
            Button { withAnimation(.easeOut(duration: 0.2)) { open.toggle() } } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill").mFont(20).foregroundStyle(w.color)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("إنذار \(w.levelName): \(w.event)").mFont(15, .semibold).foregroundStyle(Theme.text)
                        Text("حتى \(Fmt.weekday(w.expires)) \(Fmt.clock(w.expires))" + (warnings.count > 1 ? " · و\(warnings.count - 1) إنذار آخر" : ""))
                            .mFont(12).foregroundStyle(Theme.text2)
                    }
                    Spacer()
                    Image(systemName: open ? "chevron.up" : "chevron.down").mFont(12, .bold).foregroundStyle(Theme.text2)
                }
                if open {
                    ForEach(warnings) { x in
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(x.levelName) · \(x.event)").mFont(13, .semibold).foregroundStyle(x.color)
                            if !x.detail.isEmpty { Text(x.detail).mFont(12).foregroundStyle(Theme.text) }
                            Text(x.area).mFont(11).foregroundStyle(Theme.text2)
                            Text("من \(Fmt.weekday(x.onset)) \(Fmt.clock(x.onset)) إلى \(Fmt.weekday(x.expires)) \(Fmt.clock(x.expires))").mFont(11).foregroundStyle(Theme.text2)
                        }
                        .padding(.vertical, 4)
                    }
                    Text("المصدر: المركز الوطني للأرصاد (CC BY 4.0)").mFont(10).foregroundStyle(Theme.text2)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(w.color.opacity(0.14), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(w.color.opacity(0.5), lineWidth: 1))
            .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint(open ? "إخفاء التفاصيل" : "عرض التفاصيل")
        } else if unknown {
            Link(destination: URL(string: "https://www.ncm.gov.sa/")!) {
                HStack(spacing: 10) {
                    Image(systemName: "questionmark.circle.fill").mFont(18).foregroundStyle(Theme.gold)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("تعذّر التحقق من الإنذارات الرسمية").mFont(14, .semibold).foregroundStyle(Theme.text)
                        Text("قد يوجد إنذار لم يصلنا. افتح موقع المركز الوطني للأرصاد.").mFont(12).foregroundStyle(Theme.text2)
                    }
                    Spacer(minLength: 0)
                }
            }
            .card()
        }
    }
}

/// A thunderstorm cell seen by satellite near the place.
struct StormCard: View {
    let storms: [StormNow]
    var body: some View {
        if let s = storms.first(where: { $0.minutes != nil }) ?? storms.first(where: { $0.km <= 80 }) {
            HStack(spacing: 12) {
                Image(systemName: "cloud.bolt.rain.fill").mFont(24).foregroundStyle(Theme.fixed(0xF08A1F))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title(s)).mFont(15, .semibold).foregroundStyle(Theme.text)
                    Text("على بعد \(Int(s.km.rounded())) كم · تتحرك نحو \(Fmt.dir(s.dir)) \(Int(s.speedKmh.rounded())) كم/س · رصد الأقمار الصناعية")
                        .mFont(12).foregroundStyle(Theme.text2)
                }
                Spacer(minLength: 0)
            }
            .card()
        }
    }

    private func title(_ s: StormNow) -> String {
        guard let m = s.minutes else { return "خلية رعدية قريبة منك" }
        return m <= 10 ? "عاصفة رعدية فوقك أو قريبة جداً" : "عاصفة رعدية تتجه نحوك · نحو \(m) دقيقة"
    }
}


struct CyclonesCard: View {
    let cyclones: [Cyclone]
    var body: some View {
        if let c = cyclones.first {
            HStack(spacing: 12) {
                Image(systemName: "hurricane").mFont(24).foregroundStyle(c.level == "أحمر" ? Theme.red : Theme.fixed(0xF08A1F))
                VStack(alignment: .leading, spacing: 2) {
                    Text("إعصار \(c.name) · على بعد \(Int(c.km.rounded())) كم").mFont(15, .semibold).foregroundStyle(Theme.text)
                    Text([c.severity, c.country.isEmpty ? nil : "قرب \(c.country)", "تنبيه \(c.level) · GDACS"].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                        .mFont(12).foregroundStyle(Theme.text2)
                }
                Spacer(minLength: 0)
            }
            .card()
        }
    }
}

struct WeeksCard: View {
    let weeks: [WeekOutlook]
    var body: some View {
        if !weeks.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                CardTitle(title: "الأسابيع القادمة", trailing: "ECMWF")
                ForEach(weeks.prefix(5), id: \.self) { w in
                    HStack(spacing: 10) {
                        Text("أسبوع " + Fmt.dayMonth(w.start)).mFont(12, .semibold).foregroundStyle(Theme.text).frame(width: 84, alignment: .leading)
                        Text(MuznCore.weekSentence(tempAnomaly: w.tempAnomaly, rainAnomaly: w.rainAnomaly)).mFont(12).foregroundStyle(Theme.text2)
                    }
                }
                Text("مقارنة بالمعتاد لهذه الأسابيع؛ اتجاه عام وليس توقعاً يومياً.").mFont(10).foregroundStyle(Theme.text2)
            }
            .card()
        }
    }
}

struct SeaCard: View {
    let sea: SeaNow
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "water.waves").mFont(22).foregroundStyle(Theme.cyan)
            VStack(alignment: .leading, spacing: 2) {
                Text("البحر " + MuznCore.seaState(waveM: sea.wave)).mFont(15, .semibold).foregroundStyle(Theme.text)
                Text([String(format: "الموج %.1f م", sea.wave), sea.period.map { "كل \(Int($0.rounded())) ث" }, sea.water.map { "الماء " + Fmt.t($0) }]
                    .compactMap { $0 }.joined(separator: " · ")).mFont(12).foregroundStyle(Theme.text2)
            }
            Spacer(minLength: 0)
        }
        .card()
    }
}

struct WadisCard: View {
    let wadis: [WadiRisk]
    var body: some View {
        let risky = wadis.filter { $0.level > 0 }
        if !risky.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                CardTitle(title: "خطر جريان الأودية", trailing: "٢٤ ساعة")
                ForEach(risky.prefix(4), id: \.self) { w in
                    HStack {
                        Circle().fill([Theme.empty, Theme.fixed(0xE8B500), Theme.fixed(0xF08A1F), Theme.red][w.level]).frame(width: 10, height: 10)
                        Text(w.name).mFont(13, .medium).foregroundStyle(Theme.text).lineLimit(1)
                        Spacer()
                        Text(String(format: "%.0f مم · %.0f كم", w.rain24, w.km)).mFont(12).foregroundStyle(Theme.text2)
                    }
                }
                Text("لا تعبر الأودية أثناء الجريان، ولا تخيّم في بطونها.").mFont(11).foregroundStyle(Theme.text2)
            }
            .card()
        }
    }
}

extension Fmt {
    static func dayMonth(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = arabicLocale; f.dateFormat = "d MMM"
        return f.string(from: d)
    }

    /// UTCI for an hour (needs radiation; nil without it).
    static func utci(_ h: Hour, lat: Double, lon: Double) -> Double? {
        guard let sw = h.sw else { return nil }
        let elev = MuznCore.sunElevation(time: h.time.timeIntervalSince1970 + 1800, lat: lat, lon: lon)
        let mrt = MuznCore.meanRadiantTemperature(tC: h.temp, dni: h.dni ?? 0, diffuse: h.dhi ?? 0, global: sw, sunElevation: elev)
        return MuznCore.utci(tC: h.temp, rh: h.humidity, windKmh: h.wind, mrtC: mrt)
    }
}

// MARK: 3.1 cards — same exact glass, IBM Plex (mFont), both modes via Theme.

struct AirCard: View {
    let air: AirNow
    private var label: String { MuznCore.airLabel(air.aqi) }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            CardTitle(title: "جودة الهواء", trailing: "CAMS")
            Text("\(label) · المؤشر الأوروبي \(Int(air.aqi.rounded()))").mFont(17, .semibold).foregroundStyle(Theme.text)
            Text([air.pm25.map { String(format: "PM2.5 %.0f", $0) }, air.pm10.map { String(format: "PM10 %.0f", $0) },
                  air.dust.map { String(format: "الغبار %.0f ميكروغرام", $0) }].compactMap { $0 }.joined(separator: " · "))
                .mFont(12).foregroundStyle(Theme.text2)
        }.card()
    }
}

struct YanbuSeaCard: View {
    let sea: SeaNow
    let wind: Double?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            CardTitle(title: "بحر ينبع", trailing: "Open-Meteo Marine")
            Text("البحر " + MuznCore.seaState(waveM: sea.wave)).mFont(17, .semibold).foregroundStyle(Theme.text)
            Text([String(format: "الموج %.1f م", sea.wave), sea.water.map { "الماء " + Fmt.t($0) },
                  wind.map { String(format: "رياح البحر حتى %.0f كم/س", $0) }].compactMap { $0 }.joined(separator: " · "))
                .mFont(12).foregroundStyle(Theme.text2)
        }.card()
    }
}

struct RoadYMCard: View {
    let road: RoadStatus
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            CardTitle(title: "طريق ينبع والمدينة", trailing: "الآن")
            Text(road.verdict).mFont(17, .semibold)
                .foregroundStyle(road.level == 0 ? Theme.text : road.level == 1 ? Theme.gold : Theme.red)
            Text(road.detail).mFont(12).foregroundStyle(Theme.text2)
            Text("من طقس النقاط الثلاث فقط، لا يغني عن إنذارات الأرصاد وحالة الأودية.").mFont(10).foregroundStyle(Theme.text2)
        }.card()
    }
}
