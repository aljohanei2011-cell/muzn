import Foundation

func check(_ condition: @autoclosure () -> Bool, _ message: String) { if !condition() { fatalError(message) } }
typealias C = WxCore
typealias M = MuznCore

// Shared weather rules (same as Shaqran)
check(C.glyph(code: 0, day: true) == .sun && C.glyph(code: 0, day: false) == .moon, "Clear day/night")
check(C.glyph(code: 95, day: true) == .thunder && C.glyph(code: 45, day: true) == .fog, "Storms and fog")
let soon: [(min: Double, mmh: Double)] = [(0, 0), (15, 0), (30, 0.5), (45, 6), (60, 3), (75, 0.1), (90, 0)]
check(C.rainSpell(soon) == C.RainSpell(startMin: 30, durationMin: 45, peakMMh: 6), "Rain spell")
let s1 = C.nowSentence(spell: C.RainSpell(startMin: 33, durationMin: 60, peakMMh: 6), lightning: 2, gustKmh: 20, dust: 0, ar: true)
check(s1 == "مطر غزير خلال 35 دقيقة، ويستمر نحو ساعة مع احتمال برق.", "Sentence: \(s1)")
check(C.lightningColor(ageMin: 0) == 0xFFFFE27A && C.lightningColor(ageMin: 100) == 0, "Lightning by age")
check(abs(C.meanAbsError([20, nil, 22, 25], [21, 30, nil, 23], minPairs: 2)!.mae - 1.5) < 1e-9, "MAE")

// Levels
check(M.lightningLevel(code: 95, cape: 2000, prob: 0, precip: 0) == 3 && M.lightningLevel(code: 3, cape: 900, prob: 30, precip: 0) == 1, "Lightning level")
check(M.dustLevel(250) == 0 && M.dustLevel(900) == 2 && M.dustLevel(2500) == 3, "Dust level")

// Normals
check(M.dayOfYear(month: 10, day: 16) == 289 && M.dayOfYear(month: 12, day: 7) == 341 && M.dayOfYear(month: 2, day: 29) == 59, "Day of year")
var dates: [String] = [], hi: [Double?] = [], lo: [Double?] = [], pr: [Double?] = []
for y in 2000...2005 {
    dates.append("\(y)-11-19"); hi.append(30); lo.append(15); pr.append(y % 3 == 0 ? 2 : 0)
    dates.append("\(y)-11-30"); hi.append(40); lo.append(25); pr.append(5)
}
let nm = M.normal(dates: dates, tMax: hi, tMin: lo, precip: pr, month: 11, day: 19)!
check(nm.tMax == 30 && nm.tMin == 15 && nm.years == 6 && abs(nm.rainChance - 1.0 / 3) < 1e-9, "Normal: \(nm)")
check(M.normal(dates: Array(dates.prefix(4)), tMax: hi, tMin: lo, precip: pr, month: 11, day: 19) == nil, "Too few years")
let table = M.normalsTable(dates: dates, tMax: hi, tMin: lo, precip: pr)
check(table.count == 365 && table[322] == nm && table[0] == nil, "Normals table matches")
check(M.normalSentence(value: 27.6, normal: 24) == "أحرّ من المعتاد لهذا اليوم بـ 4°", "Warmer than normal")
check(M.normalSentence(value: 24.5, normal: 24) == "قريبة من المعتاد لهذا اليوم" && M.normalSentence(value: 20, normal: 24) == "أبرد من المعتاد لهذا اليوم بـ 4°", "Near / colder")
check(M.yesterdaySentence(today: 21, yesterday: 24) == "أبرد من أمس بـ 3°", "Yesterday")

// Ensembles
check(M.quantile([1, 2, 3, 4, 5], 0.5) == 3 && abs(M.quantile([1, 2, 3, 4], 0.1) - 1.3) < 1e-9, "Quantile")
let od = M.odds(precip: [0, 0, 2, 12, 0.5, nil], tMax: [30, 31, 32, 33, 34, nil])!
check(abs(od.rain - 0.4) < 1e-9 && abs(od.heavy - 0.2) < 1e-9 && abs(od.tLo - 30.4) < 1e-9 && od.tMid == 32 && abs(od.tHi - 33.6) < 1e-9 && od.members == 5, "Odds: \(od)")
check(M.percent(0.37) == 35 && M.percent(0.38) == 40, "Percent")

// Seasons
let sn = M.season(month: 11, day: 19)
check(sn.season.name == "الوسم" && sn.dayIndex == 35 && sn.next.name == "المربعانية" && sn.daysToNext == 18, "Wasm: \(sn)")
let jan = M.season(month: 1, day: 1)
check(jan.season.name == "المربعانية" && jan.dayIndex == 26 && jan.daysToNext == 14, "Murabbaniya across the new year: \(jan)")
check(M.season(month: 8, day: 24).season.name == "سهيل" && M.season(month: 8, day: 24).dayIndex == 1, "Suhail")
check(M.seasons.reduce(0) { $0 + $1.days } == 365, "Seasons fill the year")

// Stations
let st = [M.Station(id: "OERK", name: "الرياض", lat: 24.945, lon: 46.702), M.Station(id: "OEJN", name: "جدة", lat: 21.685, lon: 39.166)]
let near = M.nearest(st, lat: 24.71, lon: 46.67)!
check(near.station.id == "OERK" && near.km > 25 && near.km < 28, "Nearest: \(near.km)")
check(M.nearest(st, lat: 24.71, lon: 46.67, maxKm: 20) == nil, "Too far")
check(abs(M.humidity(temp: 22, dew: -1) - 21.53) < 0.01, "Humidity")

// Heat
check(M.heatIndex(temp: 25, rh: 50) == 25 && abs(M.heatIndex(temp: 35, rh: 60) - 45.05) < 0.01 && abs(M.heatIndex(temp: 40, rh: 20) - 39.38) < 0.01, "Heat index")
check(M.heatLevel(45) == 3 && M.heatLevel(29) == 1 && M.heatText(2) == "حذر شديد", "Heat level")

// Alerts
let tz = TimeZone(secondsFromGMT: 10800)!
let t0 = 1_795_104_000.0   // 19:00 Riyadh
func ah(_ h: Double, temp: Double = 24, gust: Double = 20, precip: Double = 0, prob: Double = 0, lightning: Int = 0) -> M.AlertHour {
    M.AlertHour(time: t0 + h * 3600, temp: temp, feels: temp, gust: gust, precip: precip, prob: prob, lightning: lightning, dust: 0, visibility: nil)
}
let al = M.alerts([ah(1, prob: 10), ah(2, precip: 1.2, prob: 70, lightning: 2), ah(3, gust: 55), ah(13, temp: 1)], now: t0, th: M.Thresholds(), tz: tz)
check(al.map(\.key) == ["rain-2026-11-19", "lightning-2026-11-19", "wind-2026-11-19"], "Alert keys: \(al.map(\.key))")
check(al[0].body == "يُتوقع مطر قرابة 9 م بنسبة 70%." && al[2].body == "هبّات حتى 55 كم/س قرابة 10 م.", "Alert text: \(al.map(\.body))")

// Brief
check(M.brief(tMax: 29.4, tMin: 17, rainProb: 70, rainSum: 3, gustMax: 30, dust: 0, normalMax: 25) == "العظمى 29° والصغرى 17°، أحرّ من المعتاد، ومطر محتمل (70%).", "Brief 1")
check(M.brief(tMax: 20, tMin: 10, rainProb: 0, rainSum: 0, gustMax: 50, dust: 2, normalMax: nil) == "العظمى 20° والصغرى 10°، وغبار مثار، ورياح نشطة حتى 50 كم/س.", "Brief 2")

// Agreement
let a1 = M.agreement([0, 0.6, 1, 2, 0.1])!, a2 = M.agreement([0, 0, 0, 1])!
check(a1.wet && abs(a1.share - 0.6) < 1e-9 && !a2.wet && a2.share == 0.75 && M.confidenceText(0.85) == "عالية", "Agreement")

print("Muzn core tests passed")

// 1.2
check(abs(M.saturationVapourPressure(303.15) - 42.4705) < 0.001, "Saturation vapour pressure")
check(abs(M.utciPolynomial(t2m: 30, mrt: 30, va: 2, wvp: 42.4705 * 0.3 / 10) - 28.276) < 0.01, "UTCI 1")
check(abs(M.utci(tC: 40, rh: 15, windKmh: 5.4, mrtC: 65) - 45.365) < 0.01, "UTCI 2: \(M.utci(tC: 40, rh: 15, windKmh: 5.4, mrtC: 65))")
check(M.utciLevel(45.4) == 3 && M.utciLevel(20) == 0 && M.utciText(2) == "إجهاد حراري قوي", "UTCI levels")
let mrt = M.meanRadiantTemperature(tC: 40, dni: 900, diffuse: 100, global: 1000, sunElevation: 60)
check(mrt > 68 && mrt < 75 && abs(M.meanRadiantTemperature(tC: 20, dni: 0, diffuse: 0, global: 0, sunElevation: -10) - 20) < 1e-9, "MRT \(mrt)")
let noon = M.sunElevation(time: 1_795_082_400, lat: 24.71, lon: 46.67)   // 21 Nov 2026 09:00 UTC ≈ Riyadh noon
check(noon > 40 && noon < 46, "Sun elevation \(noon)")
check(M.warningLevel(headline: "الإنذار أصفر, أمطار خفيفة", severity: "Moderate") == 1 && M.warningLevel(headline: "", severity: "Severe") == 2 && M.warningLevel(headline: "الإنذار أحمر", severity: "") == 3, "Warning levels")
let poly = M.capPolygon("24,46 24,47 25,47 25,46")
check(poly.count == 4 && M.inside(lat: 24.5, lon: 46.5, poly) && !M.inside(lat: 25.5, lon: 46.5, poly), "Polygon")
check(M.stormArrival(cellLat: 24.71, cellLon: 46.17, dirDeg: 90, speedKmh: 50, lat: 24.71, lon: 46.67) == 61, "Storm heading east reaches in ~1 h: \(String(describing: M.stormArrival(cellLat: 24.71, cellLon: 46.17, dirDeg: 90, speedKmh: 50, lat: 24.71, lon: 46.67)))")
check(M.stormArrival(cellLat: 24.71, cellLon: 46.17, dirDeg: 270, speedKmh: 50, lat: 24.71, lon: 46.67) == nil, "Storm moving away")
check(M.wadiLevel(rain24: 2) == 0 && M.wadiLevel(rain24: 10) == 2, "Wadi levels")
check(M.weekSentence(tempAnomaly: 2.2, rainAnomaly: -3) == "أدفأ من المعتاد بـ 2°، وأمطار أقل من المعتاد", "Week sentence")
check(M.seaState(waveM: 1.8) == "متوسط الموج", "Sea")
print("Muzn 1.2 tests passed")

// 1.3
let wts = M.modelWeights([1, 2, nil])
check(abs(wts[0] - 1) < 1e-9 && abs(wts[1] - 0.25) < 1e-9 && wts[2] == 1, "Model weights \(wts)")
let bl = M.blend([[10, nil, 20], [20, 30, nil]], weights: [3, 1])
check(abs(bl[0]! - 12.5) < 1e-9 && bl[1] == 30 && bl[2] == 20, "Blend \(bl)")
let mr = M.meanRank([[1, 2, 3], [3, 2, nil], [nil, 1, 2]])
check(mr[0] == 1.5 && abs(mr[1]! - 4.0 / 3) < 1e-9 && mr[2] == 2.5, "Mean rank \(mr)")
let dc = M.dayConfidence(rain: [[0, 5], [0, 3], [0.2, 4], [nil, 0.1]], tMax: [[40, 41], [42, 43], [nil, 44]], day: 1)!
check(dc.wet && dc.share == 0.75 && dc.models == 4 && dc.tMaxLo == 41 && dc.tMaxHi == 44, "Day confidence \(dc)")
check(M.dayConfidence(rain: [[1], [1]], tMax: [[1]], day: 0) == nil, "Day confidence needs models")
check(M.agreementAlert(prevWetShare: 0.2, wetCount: 8, total: 10) == "صار 8 من 10 نماذج تتوقع مطراً غداً." && M.agreementAlert(prevWetShare: 0.8, wetCount: 9, total: 10) == nil && M.agreementAlert(prevWetShare: nil, wetCount: 3, total: 10) == nil, "Agreement alert")
let pt = [0.0, 3600, 7200, 10_800, 14_400]
check(M.pressureChange(times: pt, values: [1012, 1011, 1010, 1008, 1005], from: 0, to: 10_800) == -4 && M.pressureAlert(times: pt, values: [1012, 1011, 1010, 1008, 1005], now: 0) != nil && M.pressureAlert(times: pt, values: [1012, 1012, 1011.5, 1011, 1011], now: 0) == nil, "Pressure")
check(M.pressureTrendText(-4) == "يهبط بسرعة" && M.pressureTrendText(0.2) == "مستقر" && M.pressureTrendText(2) == "يرتفع", "Pressure text")
let tides = M.tideExtremes(times: [0, 1, 2, 3, 4, 5, 6], levels: [0.1, 0.3, 0.5, 0.4, 0.2, 0.3, nil])
check(tides.count == 2 && tides[0].high && tides[0].level == 0.5 && !tides[1].high && tides[1].level == 0.2, "Tides \(tides)")
var rdates: [String] = [], rmax: [Double?] = [], rmin: [Double?] = [], rrain: [Double?] = []
for y in 2000...2024 { rdates.append("\(y)-11-22"); rmax.append(y == 2010 ? 38 : 30); rmin.append(y == 2003 ? 2 : 10); rrain.append(y % 8 == 0 ? 3 : 0) }
let rec = M.dayRecords(dates: rdates, tMax: rmax, tMin: rmin, precip: rrain, month: 11, day: 22)!
check(rec.tMax == 38 && rec.tMaxYear == 2010 && rec.tMin == 2 && rec.tMinYear == 2003 && rec.wetYears == 4 && rec.years == 25, "Records \(rec)")
check(M.dayRecords(dates: ["2020-11-22"], tMax: [30], tMin: [10], precip: [0], month: 11, day: 22) == nil, "Records need years")
let line: [(lat: Double, lon: Double)] = [(0, 0), (1, 0)]
let rp = M.routePoints(line, durationSec: 3600, spacingKm: 50)
check(rp.count == 3 && rp[0].km == 0 && abs(rp[2].km - 111.19) < 0.1 && rp[2].etaSec == 3600 && abs(rp[1].lat - 0.45) < 0.01, "Route points \(rp)")
check(M.routeLevel(precip: 5, gust: 20, visibility: nil, dust: 0, lightning: 0).level == 3 && M.routeLevel(precip: 0, gust: 55, visibility: 2000, dust: 0, lightning: 0).reasons == ["رياح قوية", "رؤية ضعيفة"] && M.routeLevel(precip: 0, gust: 10, visibility: 9000, dust: 0, lightning: 0).level == 0, "Route level")
check(M.routeSummary(levels: [0, 2, 3, 1], reasons: [[], ["مطر"], ["رياح شديدة"], []], kms: [0, 100, 200, 300], etaSec: [0, 3600, 7200, 10_800]) == "أصعب نقطة عند الكيلو 200 (بعد 2 ساعة): رياح شديدة. وتقلبات في 2 نقطة أخرى." && M.routeSummary(levels: [0, 0], reasons: [[], []], kms: [0, 1], etaSec: [0, 1]) == "الطريق خالٍ من التقلبات المتوقعة.", "Route summary")
func apH(_ h: Double, precip: Double = 0, prob: Double = 0, gust: Double = 10, lightning: Int = 0) -> M.AlertHour {
    M.AlertHour(time: t0 + h * 3600, temp: 30, feels: 30, gust: gust, precip: precip, prob: prob, lightning: lightning, dust: 0, visibility: nil)
}
let av1 = M.appointmentVerdict([apH(4), apH(5), apH(6)], at: t0 + 5 * 3600, th: M.Thresholds())!
let av2 = M.appointmentVerdict([apH(4), apH(5, precip: 2, prob: 80), apH(6)], at: t0 + 5 * 3600, th: M.Thresholds())!
check(av1.level == 0 && av1.text == "طقس مناسب · 30°" && av2.level == 2 && av2.text == "مطر محتمل (80%) · 30°" && M.appointmentVerdict([apH(40)], at: t0, th: M.Thresholds()) == nil, "Appointment \(av1) \(av2)")
check(M.appointmentChange(prev: 0, now: 2) == 1 && M.appointmentChange(prev: 2, now: 0) == -1 && M.appointmentChange(prev: 2, now: 2) == 0 && M.appointmentChange(prev: nil, now: 3) == 1 && M.appointmentChange(prev: nil, now: 1) == 0, "Appointment change")
check(M.verifySentence(fcMax: 43.2, obsMax: 41) == "أمس: توقعنا عظمى 43° وسجّلت المحطة 41° — قريب", "Verify sentence")
check(M.speech(place: "الرياض", temp: 30.2, condition: "صافٍ", tMax: 35, tMin: 20, nowSentence: "لا مطر.", warnings: ["أمطار"]) == "طقس الرياض الآن: صافٍ، الحرارة 30 درجة. العظمى اليوم 35 والصغرى 20. لا مطر. تنبيه: أمطار.", "Speech")
let nf = M.nearestFlashKm(lit: [(x: 0, y: 0), (x: 5, y: 5)], width: 10, height: 10, north: 25, south: 24, east: 47, west: 46, lat: 24.5, lon: 46.5)!
check(nf > 0 && nf < 10, "Nearest flash \(nf)")
let sq1: [(lat: Double, lon: Double)] = [(0, 0), (0, 1), (1, 1), (1, 0), (0, 0)], sq2: [(lat: Double, lon: Double)] = [(0, 1), (0, 2), (1, 2), (1, 1), (0, 1)]
check(M.boundaryEdges([sq1, sq2]).count == 6 && M.boundaryEdges([sq1, sq1]).count == 4 && M.boundaryEdges([sq1]).count == 4, "Boundary edges \(M.boundaryEdges([sq1, sq2]).count)")
print("Muzn 1.3 tests passed")

// Muzn 1.4
let go = M.groupedOdds(precip: [[0, 0, 0, 0, 0, 0, 0, 0, 0, 2], [2, 2, 2, 2, 2]], tMax: [[30, 31], [32, 33, 34, nil]])!
check(abs(go.rain - 0.55) < 1e-9 && go.heavy == 0 && go.members == 15 && go.tMid == 32, "Grouped odds \(go)")
check(M.groupedOdds(precip: [[1, 2]], tMax: [[30, 31, 32, 33, 34]]) == nil, "Grouped odds needs 5 members")
func sh(_ h: Int, _ t: Double, precip: Double = 0, gust: Double = 20, code: Int = 0) -> M.SummaryHour { M.SummaryHour(hour: h, temp: t, precip: precip, prob: 0, gust: gust, code: code) }
let clear = (6...23).map { sh($0, $0 == 15 ? 37.6 : 30) }
check(M.daySummary(clear) == "صحو، والعظمى 38° عصراً.", "Day summary clear: \(M.daySummary(clear) ?? "")")
let busy = (6...23).map { sh($0, $0 == 15 ? 37.6 : 30, precip: $0 == 18 ? 3 : 0, gust: $0 == 12 ? 55 : 20, code: $0 == 18 ? 95 : 0) }
check(M.daySummary(busy, dust: 2) == "صحو، والعظمى 38° عصراً، ومطر مع رعد محتمل مساءً، ورياح نشطة ظهراً، وغبار يحدّ من الرؤية.", "Day summary busy: \(M.daySummary(busy, dust: 2) ?? "")")
check(M.daySummary(Array(clear.prefix(3))) == nil && M.dayPart(2) == "ليلاً" && M.dayPart(9) == "صباحاً", "Day parts")
print("Muzn 1.4 tests passed")

// Muzn 1.5
check(M.skyScene(code: 61, precip: 0, dusty: true) == "rain" && M.skyScene(code: 0, precip: 0.2, dusty: false) == "rain", "Sky rain")
check(M.skyScene(code: 73, precip: 1, dusty: false) == "snow" && M.skyScene(code: 1, precip: 0, dusty: true) == "dust", "Sky snow/dust")
check(M.skyScene(code: 3, precip: 0, dusty: false) == "cloud" && M.skyScene(code: 0, precip: 0, dusty: false) == "clear", "Sky cloud/clear")
print("Muzn 1.5 tests passed")

// Muzn 2.0
let P = Muzn20.self
func near(_ a: [Int], _ b: [Int]) -> Bool { a.count == b.count && zip(a, b).allSatisfy { abs($0 - $1) <= 1 } }
check(near(P.prayerTimes(year: 2026, month: 12, day: 2, lat: 24.7136, lon: 46.6753, tz: 3), [298, 381, 703, 884, 1024, 1114]), "Prayer Riyadh \(P.prayerTimes(year: 2026, month: 12, day: 2, lat: 24.7136, lon: 46.6753, tz: 3))")
check(near(P.prayerTimes(year: 2026, month: 6, day: 21, lat: 21.4225, lon: 39.8262, tz: 3), [251, 339, 742, 942, 1146, 1236]), "Prayer Makkah")
check(P.prayerTimes(year: 2026, month: 3, day: 1, lat: 24.7, lon: 46.7, tz: 3, ramadan: true)[5] - P.prayerTimes(year: 2026, month: 3, day: 1, lat: 24.7, lon: 46.7, tz: 3, ramadan: true)[4] == 120, "Isha in Ramadan")
let full = P.moon(jd: 2461043.5)  // 2026-01-03 00:00 UTC, full moon that day
check(abs(full.phase - 0.5) < 0.04 && full.lit > 0.98 && P.moonName(full.phase) == "بدر", "Moon full \(full)")
check(P.moonName(0.01) == "محاق" && P.moonName(0.1) == "هلال متزايد" && P.moonName(0.9) == "هلال متناقص", "Moon names")
check(abs(P.wbgt(temp: 40, rh: 20) - 32.5) < 0.6 && P.wbgtLevel(26) == 0 && P.wbgtLevel(33) == 3, "WBGT \(P.wbgt(temp: 40, rh: 20))")
func ah(_ h: Int, t: Double = 24, p: Double = 0, g: Double = 15, c: Int = 0, d: Int = 0) -> Muzn20.ActHour {
    Muzn20.ActHour(hour: h % 24, temp: t, rh: 30, precip: p, prob: p > 0 ? 70 : 0, wind: g / 2, gust: g, code: c, dust: d, isDay: (6..<18).contains(h % 24))
}
let nice = P.activities((8..<56).map { ah($0, t: $0 % 24 == 7 ? 18 : 24, g: $0 % 24 == 9 ? 8 : 15) }, moonLit: 0.1)
check(nice.map(\.level) == [3, 3, 3, 3, 3] && nice[2].reason.hasPrefix("أفضل وقت 7 ص") && nice[3].reason.hasPrefix("أهدأ وقت 9 ص"), "Activities nice \(nice)")
let wet = P.activities((8..<56).map { ah($0, p: $0 == 30 ? 3 : 0, d: $0 == 12 ? 2 : 0) }, moonLit: 0.9)
check(wet[0].level == 0 && wet[1].reason == "مطر متوقع خلال يومين" && wet[4].level == 1, "Activities wet \(wet)")
check(P.activities([], moonLit: 0).isEmpty, "Activities need hours")
check(P.garden(rain48: 6, et0: 6, soil: nil).hasPrefix("لا تسقِ") && P.garden(rain48: 0, et0: 6, soil: 0.3) == "التربة رطبة، أجّل السقي"
      && P.garden(rain48: 0, et0: 6.2, soil: 0.1) == "اسقِ اليوم، التبخر عالٍ (6.2 مم)", "Garden")
check(abs(P.solarKWh([0, 500, 1000, 500, -5], kWp: 5) - 8) < 1e-9, "Solar")
print("Muzn 2.0 tests passed")

// Muzn 2.1
check(M.consensusSummary(wetCount: 0, totalModels: 12, maxRainMm: 0, tempSpread: 2) == "تتفق جميع النماذج (12) على عدم هطول أمطار خلال ٢٤ ساعة، وتوقعاتها للحرارة متقاربة.", "Consensus dry")
check(M.consensusSummary(wetCount: 9, totalModels: 12, maxRainMm: 4.04, tempSpread: 5) == "توافق مرتفع: 9 من 12 نماذج تتوقع مطراً يصل إلى 4.0 مم، مع فرق 5° بين توقعاتها للعظمى.", "Consensus wet")
check(M.consensusSummary(wetCount: 2, totalModels: 12, maxRainMm: 1, tempSpread: 1).hasPrefix("فرص مطر محدودة: 2 من 12"), "Consensus few")
let road: [(lat: Double, lon: Double)] = [(24.0, 46.0), (24.0, 46.1), (24.0, 46.2)]
let xs = M.routeWadiCrossings(route: road, wadis: [("وادي حنيفة", [(24.005, 46.1), (24.2, 46.1)]), ("وادي بعيد", [(25, 47)]), ("وادي نمار", [(24.001, 46.0)])])
check(xs.map(\.name) == ["وادي نمار", "وادي حنيفة"] && abs(xs[1].km - M.distanceKm(24, 46, 24, 46.1)) < 1e-9, "Route wadis \(xs)")
check(M.routeWadiCrossings(route: [(24, 46)], wadis: [("x", [(24, 46)])]).isEmpty, "Route needs two points")
check(M.dewAlert(minTemp: 10, dewPoint: 9).hasPrefix("ندى غزير") && M.dewAlert(minTemp: 10, dewPoint: 7).hasPrefix("ندى خفيف") && M.dewAlert(minTemp: 10, dewPoint: 0) == "ليلة جافة، لا ندى متوقع.", "Dew")
print("Muzn 2.1 tests passed")

// Muzn 3.3
let order33 = ["warnings", "hero", "summary", "storm", "rain", "hourly", "wadis", "days", "garden", "activities"]
let calm33 = M.arrangeCards(order33, M.CardContext(), smart: true)
check(calm33.main == ["hero", "summary", "hourly", "days"] && calm33.more == ["rain", "wadis", "garden", "activities"], "Calm \(calm33)")
let wet33 = M.arrangeCards(order33, M.CardContext(rainSoon: true, warnings: true, storm: true, heat: true), smart: true)
check(wet33.main == ["warnings", "hero", "storm", "rain", "activities", "summary", "hourly", "days"] && wet33.more == ["wadis", "garden"], "Wet \(wet33)")
check(M.arrangeCards(order33, M.CardContext(rainSoon: true), smart: false).main == ["hero", "summary", "rain", "hourly", "days"], "Not smart")
let hl = M.highlights([M.HighlightHour(hour: 9, temp: 20, precip: 0, prob: 10, gust: 20, uv: 3), M.HighlightHour(hour: 15, temp: 28.4, precip: 1.2, prob: 70, gust: 50, uv: 9)], dust: 0, warning: nil)
check(hl == ["مطر متوقع نحو 3 مساءً (1.2 مم)", "العظمى 28° والصغرى 20°", "هبات رياح تصل 50 كم/س"], "Highlights \(hl)")
check(M.highlights([M.HighlightHour(hour: 12, temp: 45, precip: 0, prob: 0, gust: 10, uv: 11)], dust: 0, warning: "رياح نشطة") == ["لا مطر متوقع", "العظمى 45° والصغرى 45°", "إنذار: رياح نشطة"], "Highlights warning")
check(M.highlights([], dust: 0, warning: nil).isEmpty && M.hourName(0) == "منتصف الليل" && M.hourName(7) == "7 صباحاً", "Highlights empty")
check(Set(M.hiddenForInterests(["barr", "prayer"])) == Set(["sea", "tide", "yanbuSea", "garden", "solar", "tools", "roadYM", "confidence", "odds", "weeks", "station", "facts", "models", "season"]), "Interests")
check(M.hiddenForInterests(Set(M.interestCards.map { $0.key })).isEmpty, "All interests hide nothing")
print("Muzn 3.3 tests passed")

// Muzn 3.4
check(M.retryDelayMs(status: 503, attempt: 0) == 800 && M.retryDelayMs(status: 0, attempt: 1) == 2500 && M.retryDelayMs(status: 0, attempt: 2) == nil, "Retry server errors")
check(M.retryDelayMs(status: 404, attempt: 0) == nil && M.retryDelayMs(status: 429, attempt: 0) == 4000 && M.retryDelayMs(status: 429, attempt: 1) == nil, "Retry limits")
check(M.radarFrames(costs: Array(repeating: 16, count: 12), remaining: 90) == 5 && M.radarFrames(costs: Array(repeating: 0, count: 12), remaining: 0) == 12, "Radar budget")
check(M.radarFrames(costs: [16, 16], remaining: 0) == 1 && M.radarFrames(costs: [], remaining: 90) == 0, "Radar newest frame")
check(M.inKingdom(24.7, 46.7) && !M.inKingdom(41, 29), "Kingdom")
check(M.barrVerdict(prob: 0, gust: 10, temp: 25, dust: 0, warningLevel: 0, wadiLevel: 0, storm: false) == M.Verdict(level: 0, title: "البر مناسب اليوم", why: "لا شيء يمنع خلال ١٢ ساعة"), "Barr fine")
check(M.barrVerdict(prob: 0, gust: 10, temp: 25, dust: 0, warningLevel: 3, wadiLevel: 1, storm: false) == M.Verdict(level: 2, title: "لا تطلع للبر اليوم", why: "إنذار رسمي، جريان أودية محتمل"), "Barr warned")
let yanbu = ["ينبع", "منتصف الطريق", "المدينة"]
check(M.roadVerdict(names: yanbu, precip: [0, 0, nil], gust: [10, 10, 10], visibility: [nil, nil, nil]) == nil, "Road missing point")
check(M.roadVerdict(names: yanbu, precip: [0, 3, 0], gust: [10, 10, 45], visibility: [nil, 9000, 9000])! == M.Verdict(level: 2, title: "الأفضل تأجيل السفر", why: "منتصف الطريق مطر · المدينة رياح قوية"), "Road verdict")
check(M.airLabel(15) == "جيدة" && M.airLabel(130) == "بالغة السوء", "Air label")
print("Muzn 3.4 tests passed")

// Muzn 3.5
check(M.skyPhase(prev: true, now: true, next: true) == "day" && M.skyPhase(prev: true, now: true, next: false) == "sunset" && M.skyPhase(prev: true, now: false, next: false) == "sunset", "Sky phase day")
check(M.skyPhase(prev: false, now: false, next: true) == "dawn" && M.skyPhase(prev: false, now: false, next: false) == "night", "Sky phase night")
/// WCAG contrast between two colours.
func contrast(_ a: UInt32, _ b: UInt32) -> Double {
    func lum(_ c: UInt32) -> Double {
        let v = [16, 8, 0].map { s -> Double in let x = Double((c >> UInt32(s)) & 0xFF) / 255; return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        return 0.2126 * v[0] + 0.7152 * v[1] + 0.0722 * v[2]
    }
    let x = lum(a), y = lum(b)
    return (max(x, y) + 0.05) / (min(x, y) + 0.05)
}
for phase in ["dawn", "day", "sunset", "night"] {
    for scene in ["clear", "cloud", "rain", "snow", "dust"] {
        for c in M.skyColors(phase: phase, scene: scene, dark: true) { check(contrast(c, 0xF2F4F8) >= 7 && contrast(c, 0xA7C4DE) >= 4.5, "Light text on \(phase) \(scene)") }
        for c in M.skyColors(phase: phase, scene: scene, dark: false) { check(contrast(c, 0x1D2A3A) >= 7 && contrast(c, 0x3D4E63) >= 4.5, "Dark text on \(phase) \(scene)") }
    }
}
check(M.swipeTarget(index: 0, count: 3, dx: 90, dy: 5) == 1 && M.swipeTarget(index: 0, count: 3, dx: -90, dy: 5) == nil && M.swipeTarget(index: 1, count: 3, dx: -90, dy: 60) == nil, "Swipe")
check(M.inQuiet(hour: 2, from: 23, to: 6) && M.inQuiet(hour: 23, from: 23, to: 6) && !M.inQuiet(hour: 6, from: 23, to: 6) && !M.inQuiet(hour: 12, from: 23, to: 6) && !M.inQuiet(hour: 3, from: 5, to: 5), "Quiet hours")
print("Muzn 3.5 tests passed")
