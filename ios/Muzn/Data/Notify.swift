import Foundation
import BackgroundTasks
import UserNotifications

/// Weather alerts and the morning brief. Background refresh checks the forecast about every
/// half hour (iOS decides the exact times); the brief is scheduled ahead from the forecast.
enum Notify {
    static let task = "app.muzn.refresh"

    /// Shows alerts as banners while the app is open too.
    private final class Presenter: NSObject, UNUserNotificationCenterDelegate {
        func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .list, .sound] }
    }
    private static let presenter = Presenter()

    /// «جرّب التنبيه»: false when the phone does not allow Muzn's notifications.
    static func test() async -> Bool {
        guard await requestPermission() else { return false }
        let c = UNMutableNotificationContent()
        c.title = "تنبيه تجريبي من مُزن"
        c.body = "التنبيهات تصل إلى هذا الجوال."
        c.sound = .default
        do {
            try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "test", content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 2, repeats: false)))
            return true
        } catch { return false }
    }

    static func register() {
        UNUserNotificationCenter.current().delegate = presenter
        BGTaskScheduler.shared.register(forTaskWithIdentifier: task, using: nil) { t in
            guard let t = t as? BGAppRefreshTask else { return }
            handle(t)
        }
    }

    static func schedule() {
        let r = BGAppRefreshTaskRequest(identifier: task)
        r.earliestBeginDate = Date().addingTimeInterval(30 * 60)
        try? BGTaskScheduler.shared.submit(r)
    }

    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    /// The place alerts are about: the selected one (or the current location).
    static func savedPlace() -> Place {
        let ud = UserDefaults.standard
        let sel = ud.string(forKey: "selected") ?? "gps"
        if sel == "gps", let d = ud.data(forKey: "gps"), let g = try? JSONDecoder().decode(Place.self, from: d) { return g }
        if let d = ud.data(forKey: "places"), let ps = try? JSONDecoder().decode([Place].self, from: d), let p = ps.first(where: { $0.id == sel }) ?? ps.first { return p }
        return Store.riyadh
    }

    /// The selected place first, then the other saved ones (at most `limit` in all).
    static func savedPlaces(limit: Int = 5) -> [Place] {
        let ud = UserDefaults.standard
        var all: [Place] = []
        if let d = ud.data(forKey: "gps"), let g = try? JSONDecoder().decode(Place.self, from: d) { all.append(g) }
        if let d = ud.data(forKey: "places"), let ps = try? JSONDecoder().decode([Place].self, from: d) { all += ps }
        let primary = savedPlace()
        return Array(([primary] + all.filter { $0.id != primary.id }).prefix(limit))
    }

    private static func handle(_ t: BGAppRefreshTask) {
        schedule()
        let work = Task {
            let s = Settings.load()
            guard s.alerts || s.brief || s.evening || !Appointments.load().isEmpty else { t.setTaskCompleted(success: true); return }
            let primary = savedPlace()
            let targets = s.alerts && s.allSaved ? savedPlaces() : [primary]
            let allWarnings = s.alerts && s.warnings ? await Services12.warnings()?.list : nil
            for p in targets {
                let isPrimary = p.id == primary.id
                async let f = try? API.forecast(lat: p.lat, lon: p.lon, days: 3)
                async let d = Services.dust(lat: p.lat, lon: p.lon)
                async let st = s.alerts && s.stormAlerts ? Services12.storms(lat: p.lat, lon: p.lon) : []
                async let fl = s.alerts && s.lightning ? Services13.lightning(lat: p.lat, lon: p.lon) : nil
                if let fc = await f {
                    var e = Extras(); e.dust = await d
                    e.warnings = allWarnings?.filter { $0.covers(lat: p.lat, lon: p.lon) }
                    e.storms = await st
                    if let l = await fl, l.km <= 100 { e.lightningKm = l.km; e.lightningAge = l.ageMin }
                    e.normals = (Disk.load("ex_\(p.id).json") as Extras?)?.normals
                    if s.alerts { await check(fc, e, s, place: p, prefix: isPrimary ? "" : p.id + "-") }
                    if isPrimary {
                        await scheduleBrief(fc, e, s, place: p)
                        await scheduleEvening(fc, e, s, place: p)
                    }
                }
                if s.alerts && s.modelAlerts && !s.isQuiet() { await modelAlert(p) }
            }
            await checkAppointments(s, force: true)
            t.setTaskCompleted(success: true)
        }
        t.expirationHandler = { work.cancel() }
    }

    static func hours(_ f: Forecast, _ e: Extras) -> [MuznCore.AlertHour] {
        f.futureHours.map {
            MuznCore.AlertHour(time: $0.time.timeIntervalSince1970, temp: $0.temp, feels: $0.feels, gust: $0.gust, precip: $0.precip,
                               prob: $0.prob, lightning: $0.lightning, dust: e.dust(at: $0.time), visibility: $0.visibility)
        }
    }

    /// Sends alerts that have not been sent yet (one per kind per day).
    static func check(_ f: Forecast, _ e: Extras, _ s: Settings, place: Place, prefix: String = "") async {
        let ud = UserDefaults.standard
        var sent = (ud.dictionary(forKey: "sentAlerts") as? [String: Double]) ?? [:]
        let now = Date().timeIntervalSince1970
        sent = sent.filter { now - $0.value < 3 * 86_400 }
        var list = MuznCore.alerts(hours(f, e), now: now, th: s.thresholds)
        if s.pressureAlert {
            let ph = f.futureHours.filter { $0.pressure != nil }
            if let a = MuznCore.pressureAlert(times: ph.map { $0.time.timeIntervalSince1970 }, values: ph.map { $0.pressure }, now: now) { list.append(a) }
        }
        if s.lightning, let km = e.lightningKm, km <= Double(s.lightningAlertKm) {
            list.append(MuznCore.Alert(key: "flash-" + String(Int(now / 3600)), title: "برق قريب",
                                       body: "رُصد برق على بعد نحو \(Int(km.rounded())) كم منك (القمر الصناعي MTG)."))
        }
        // Kept for after the quiet hours if still true then; a red warning always goes out.
        let quiet = s.isQuiet()
        for a in list where !quiet && sent[prefix + a.key] == nil {
            let c = UNMutableNotificationContent()
            c.title = a.title + " · " + place.name
            c.body = a.body
            c.sound = .default
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: prefix + a.key, content: c, trigger: nil))
            sent[prefix + a.key] = now
        }
        // Official warnings for this place.
        if s.warnings {
            for w in e.warnings ?? [] where sent["warn-" + w.id] == nil && (!quiet || w.level >= 3) {
                let c = UNMutableNotificationContent()
                c.title = "إنذار " + ["", "أصفر", "برتقالي", "أحمر"][max(1, min(3, w.level))] + ": " + w.event
                c.body = (w.area.isEmpty ? place.name : w.area) + " · حتى " + Fmt.dev.weekday(w.expires) + " " + Fmt.dev.clock(w.expires) + " · المركز الوطني للأرصاد"
                c.sound = .default
                try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "warn-" + w.id, content: c, trigger: nil))
                sent["warn-" + w.id] = now
            }
        }
        // A thunderstorm cell seen by satellite and heading here.
        if s.stormAlerts, !quiet, let st = (e.storms ?? []).filter({ ($0.minutes ?? 999) <= 120 }).min(by: { ($0.minutes ?? 0) < ($1.minutes ?? 0) }) {
            let key = prefix + "storm-" + String(Int(now / 7200))
            if sent[key] == nil {
                let c = UNMutableNotificationContent()
                c.title = "عاصفة رعدية تتجه نحوك · " + place.name
                c.body = (st.minutes ?? 0) <= 10 ? "خلية رعدية فوقك أو قريبة جداً (رصد الأقمار الصناعية)." : "قد تصل خلال نحو \(st.minutes ?? 0) دقيقة (رصد الأقمار الصناعية)."
                c.sound = .default
                try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: key, content: c, trigger: nil))
                sent[key] = now
            }
        }
        ud.set(sent, forKey: "sentAlerts")
    }

    /// Morning brief for the next occurrence of the chosen hour, written from the forecast for that day.
    static func scheduleBrief(_ f: Forecast, _ e: Extras, _ s: Settings, place: Place) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["brief"])
        guard s.brief else { return }
        let cal = Calendar.current
        var fire = cal.date(bySettingHour: s.briefHour, minute: 0, second: 0, of: Date()) ?? Date()
        if fire <= Date() { fire = cal.date(byAdding: .day, value: 1, to: fire) ?? fire }
        guard let day = f.days.first(where: { cal.isDate($0.date, inSameDayAs: fire) }) else { return }
        let dayHours = f.hours.filter { cal.isDate($0.time, inSameDayAs: fire) }
        let dust = dayHours.map { e.dust(at: $0.time) }.max() ?? 0
        let c = UNMutableNotificationContent()
        c.title = "طقس اليوم · " + place.name
        c.body = MuznCore.brief(tMax: day.tMax, tMin: day.tMin, rainProb: day.prob, rainSum: day.precip, gustMax: day.gust,
                                dust: dust, normalMax: e.normal(for: day.date).map(\.tMax).flatMap { $0.isNaN ? nil : $0 })
        let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
        try? await center.add(UNNotificationRequest(identifier: "brief", content: c, trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
    }

    /// Evening brief for tomorrow, scheduled for the next occurrence of the chosen hour.
    static func scheduleEvening(_ f: Forecast, _ e: Extras, _ s: Settings, place: Place) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["brief-evening"])
        guard s.evening else { return }
        let cal = Calendar.current
        var fire = cal.date(bySettingHour: s.eveningHour, minute: 0, second: 0, of: Date()) ?? Date()
        if fire <= Date() { fire = cal.date(byAdding: .day, value: 1, to: fire) ?? fire }
        guard let target = cal.date(byAdding: .day, value: 1, to: fire), let day = f.days.first(where: { cal.isDate($0.date, inSameDayAs: target) }) else { return }
        let dayHours = f.hours.filter { cal.isDate($0.time, inSameDayAs: target) }
        let dust = dayHours.map { e.dust(at: $0.time) }.max() ?? 0
        let c = UNMutableNotificationContent()
        c.title = "طقس الغد · " + place.name
        c.body = MuznCore.brief(tMax: day.tMax, tMin: day.tMin, rainProb: day.prob, rainSum: day.precip, gustMax: day.gust,
                                dust: dust, normalMax: e.normal(for: day.date).map(\.tMax).flatMap { $0.isNaN ? nil : $0 })
        let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
        try? await center.add(UNNotificationRequest(identifier: "brief-evening", content: c, trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
    }

    /// "صار ٩ من ١١ نموذجاً يتوقع مطراً غداً": a change in how many models expect rain tomorrow.
    static func modelAlert(_ p: Place) async {
        guard let r = await ModelsService.tomorrowWet(lat: p.lat, lon: p.lon) else { return }
        let ud = UserDefaults.standard
        let k = "wetShare|" + p.id
        let prev = ud.object(forKey: k) as? Double
        ud.set(Double(r.wet) / Double(r.total), forKey: k)
        guard let msg = MuznCore.agreementAlert(prevWetShare: prev, wetCount: r.wet, total: r.total) else { return }
        let c = UNMutableNotificationContent()
        c.title = "اتفاق النماذج · " + p.name
        c.body = msg
        c.sound = .default
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "models-\(p.id)-\(Int(Date().timeIntervalSince1970 / 86_400))", content: c, trigger: nil))
    }

    /// Tells the user when the weather for an appointment got worse (or cleared).
    static func checkAppointments(_ s: Settings, force: Bool = false) async {
        var list = Appointments.load()
        let now = Date()
        guard !list.isEmpty, !s.isQuiet() else { return }
        let ud = UserDefaults.standard
        if !force, now.timeIntervalSince1970 - ud.double(forKey: "apptCheck") < 20 * 60 { return }
        ud.set(now.timeIntervalSince1970, forKey: "apptCheck")
        var changed = false
        for i in list.indices where list[i].date > now && list[i].date < now.addingTimeInterval(60 * 3600) {
            let a = list[i]
            guard let f = try? await API.forecast(lat: a.lat, lon: a.lon, days: 3),
                  let v = MuznCore.appointmentVerdict(hours(f, Extras()), at: a.date.timeIntervalSince1970, th: s.thresholds) else { continue }
            let change = MuznCore.appointmentChange(prev: a.lastLevel, now: v.level)
            if change != 0 {
                let c = UNMutableNotificationContent()
                c.title = change > 0 ? "الطقس لا يناسب موعدك" : "تحسّن الطقس على موعدك"
                c.body = "\(a.title) · \(Fmt.dev.weekday(a.date)) \(Fmt.dev.clock(a.date)): \(v.text)"
                c.sound = .default
                try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "appt-\(a.id)-\(v.level)", content: c, trigger: nil))
            }
            list[i].lastLevel = v.level
            changed = true
        }
        if changed { Appointments.save(list) }
    }

    @MainActor static func reschedule(_ store: Store) {
        schedule()
        guard let f = store.forecast else { return }
        let s = store.settings, e = store.extra, p = store.selected
        Task {
            if s.alerts { await check(f, e, s, place: p) }
            await scheduleBrief(f, e, s, place: p)
            await scheduleEvening(f, e, s, place: p)
            await checkAppointments(s)
            await scheduleRainAndPrayer(f, s, place: p)
        }
    }

    /// 3.0: rain alert one hour before it starts, prayer alert 10 minutes before.
    static func scheduleRainAndPrayer(_ f: Forecast, _ s: Settings, place: Place) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["rain-1h", "prayer-next"])
        guard s.alerts else { return }
        if s.rain, let spell = Read.spell(f), spell.startMin > 65, !s.isQuiet(at: Date().addingTimeInterval(Double(spell.startMin - 60) * 60)) {
            let fire = Date().addingTimeInterval(Double(spell.startMin - 60) * 60)
            let c = UNMutableNotificationContent()
            c.title = "مطر بعد ساعة · " + place.name
            c.body = Read.now(f, dustLevel: 0)
            c.sound = .default
            let trig = UNTimeIntervalNotificationTrigger(timeInterval: max(60, fire.timeIntervalSinceNow), repeats: false)
            try? await center.add(UNNotificationRequest(identifier: "rain-1h", content: c, trigger: trig))
        }
        guard s.prayer else { return }
        let now = Date()
        for offset in [0, 1] {
            let day = Calendar.current.date(byAdding: .day, value: offset, to: now) ?? now
            let times = Day20.prayers(lat: place.lat, lon: place.lon, now: day)
            if let i = times.firstIndex(where: { $0 > now.addingTimeInterval(600) && times.firstIndex(of: $0) != 1 }) {
                let c = UNMutableNotificationContent()
                c.title = "صلاة " + Muzn20.prayerNames[i] + " بعد ١٠ دقائق"
                c.body = place.name + " · " + Fmt.dev.clock(times[i])
                c.sound = .default
                let trig = UNTimeIntervalNotificationTrigger(
                    timeInterval: max(60, times[i].addingTimeInterval(-600).timeIntervalSinceNow), repeats: false)
                try? await center.add(UNNotificationRequest(identifier: "prayer-next", content: c, trigger: trig))
                break
            }
        }
    }
}
