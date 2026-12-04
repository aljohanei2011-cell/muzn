import SwiftUI

/// "الآن": hero card, rain tracking, hours, details, best time out, nearest station, odds, ten days, season.
struct NowView: View {
    @EnvironmentObject var store: Store
    @Binding var tab: Int
    var wide = false
    @State private var range = 0
    @State private var showSettings = false
    @State private var showModels = false
    @State private var showRoad = false
    @State private var showAppts = false
    @State private var shareImage: ShareImage?

    var body: some View {
        ScrollView {
            if let f = store.forecast {
                if wide { wideBody(f) } else { narrowBody(f) }
            } else if store.failed {
                ContentUnavailableView("تعذّر جلب الطقس", systemImage: "wifi.exclamationmark", description: Text("تحقق من الاتصال ثم اسحب للتحديث."))
                    .padding(.top, 120)
            } else {
                ProgressView().padding(.top, 200)
            }
        }
        .scrollIndicators(.hidden)
        .refreshable { await store.refresh(force: true) }
        .background(Theme.bg)
        .sheet(isPresented: $showSettings) { SettingsView().environmentObject(store) }
        .sheet(isPresented: $showModels) { ModelsView().environmentObject(store) }
        .sheet(isPresented: $showRoad) { RoadView().environmentObject(store) }
        .sheet(isPresented: $showAppts) { AppointmentsView().environmentObject(store) }
        .sheet(item: $shareImage) { ShareSheet(items: [$0.image]).ignoresSafeArea() }
    }

    /// 1.4: cards in the order the user chose, minus the hidden ones.
    private var order: [String] { NowCards.visible(store.settings) }

    private func card(_ k: String, _ f: Forecast) -> AnyView {
        switch k {
        case "warnings": return AnyView(WarningsCard(warnings: store.extra.warnings ?? []))
        case "hero": return AnyView(hero(f))
        case "summary": return AnyView(daySummaryCard(f))
        case "storm": return AnyView(StormCard(storms: store.extra.storms ?? []))
        case "lightning": return AnyView(lightningCard)
        case "rain": return AnyView(rainCard(f))
        case "tools": return AnyView(toolsRow)
        case "hourly": return AnyView(hourly(f))
        case "tiles": return AnyView(tiles(f))
        case "wadis": return AnyView(WadisCard(wadis: store.extra.wadis ?? []))
        case "best": return AnyView(bestWindow(f))
        case "station": return AnyView(stationCard(f))
        case "cyclones": return AnyView(CyclonesCard(cyclones: store.extra.cyclones ?? []))
        case "sea": return AnyView(store.extra.sea.map { SeaCard(sea: $0) })
        case "tide": return AnyView(tideCard)
        case "odds": return AnyView(oddsCard)
        case "days": return AnyView(days(f))
        case "weeks": return AnyView(WeeksCard(weeks: store.extra.weeks ?? []))
        case "season": return AnyView(seasonCard)
        case "facts": return AnyView(VStack(spacing: 14) { verifyCard; recordsCard })
        case "models": return AnyView(modelsCard)
        case "prayer": return AnyView(PrayerCard(f: f))
        case "activities": return AnyView(ActivitiesCard(f: f))
        case "camphealth": return AnyView(CampAndHealthCard(f: f))
        case "garden": return AnyView(GardenCard(f: f))
        case "solar": return AnyView(SolarCard(f: f))
        case "moon": return AnyView(MoonCard())
        default: return AnyView(EmptyView())
        }
    }

    private func narrowBody(_ f: Forecast) -> some View {
        VStack(spacing: 14) {
            header
            offlineBadge(f)
            ForEach(order, id: \.self) { k in card(k, f) }
            footer(f)
        }
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 100)
    }

    private func wideBody(_ f: Forecast) -> some View {
        let o = order, half = (o.count + 1) / 2
        return VStack(spacing: 14) {
            header
            offlineBadge(f)
            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 14) { ForEach(Array(o.prefix(half)), id: \.self) { k in card(k, f) } }
                VStack(spacing: 14) { ForEach(Array(o.dropFirst(half)), id: \.self) { k in card(k, f) }; footer(f) }
            }
        }
        .padding(20)
    }

    @ViewBuilder private func offlineBadge(_ f: Forecast) -> some View {
        if store.offline {
            Text("بلا اتصال · آخر تحديث " + Fmt.ago(f.fetchedAt)).font(.system(size: 12)).foregroundStyle(Theme.text2)
                .padding(.horizontal, 12).padding(.vertical, 6).background(Theme.card2, in: Capsule())
        }
    }

    /// "اليوم في جملة" (or tomorrow late in the evening).
    @ViewBuilder private func daySummaryCard(_ f: Forecast) -> some View {
        let cal = Calendar.current, now = Date()
        let today = f.hours.filter { cal.isDateInToday($0.time) && $0.time >= now.addingTimeInterval(-3600) }
        let useToday = today.count >= 6
        let hs = useToday ? today : f.hours.filter { cal.isDateInTomorrow($0.time) }
        let text = MuznCore.daySummary(hs.map { MuznCore.SummaryHour(hour: cal.component(.hour, from: $0.time), temp: $0.temp, precip: $0.precip,
                                                                        prob: $0.prob, gust: $0.gust, code: $0.code) },
                                       dust: hs.map { store.extra.dust(at: $0.time) }.max() ?? 0)
        if let text { InfoLineCard(icon: "sun.max", title: useToday ? "اليوم في جملة" : "غداً في جملة", text: text) }
    }

    // MARK: Header

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        return h < 12 ? "صباح الخير" : "مساء الخير"
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "cloud.rain.fill").font(.system(size: 18)).foregroundStyle(.white)
                .frame(width: 44, height: 44).background(Theme.accent, in: Circle())
                .accessibilityHidden(true)
            Button { tab = 3 } label: {
                VStack(alignment: .leading, spacing: 1) {
                    Text(greeting).font(.system(size: 12)).foregroundStyle(Theme.text2)
                    HStack(spacing: 4) {
                        Image(systemName: store.selected.isGPS ? "location.fill" : "mappin").font(.system(size: 11))
                        Text(store.selected.name).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                    }
                    .foregroundStyle(Theme.text)
                }
            }
            .buttonStyle(.plain)
            Spacer()
            if store.loading { ProgressView().controlSize(.small) }
            Button { showSettings = true } label: { IconCircle(system: "bell", label: "التنبيهات والإعدادات") }.buttonStyle(.plain)
        }
    }

    // MARK: Hero

    private func todayCurve(_ f: Forecast) -> (values: [Double], dot: Int?) {
        let cal = Calendar.current, now = Date()
        switch range {
        case 1:
            let hs = f.futureHours.prefix(48)
            return (hs.map(\.temp), 0)
        case 2:
            return (f.futureDays.prefix(10).map(\.tMax), 0)
        default:
            let hs = f.hours.filter { cal.isDateInToday($0.time) }
            let dot = hs.firstIndex { $0.time > now.addingTimeInterval(-1800) }
            return (hs.map(\.temp), dot)
        }
    }

    private func yesterdayLine(_ f: Forecast) -> String? {
        let target = f.current.time.addingTimeInterval(-86_400)
        guard let h = f.hours.min(by: { abs($0.time.timeIntervalSince(target)) < abs($1.time.timeIntervalSince(target)) }),
              abs(h.time.timeIntervalSince(target)) < 3600 else { return nil }
        return MuznCore.yesterdaySentence(today: f.current.temp, yesterday: h.temp)
    }

    private func normalLine(_ f: Forecast) -> String? {
        guard let d = f.today, let n = store.extra.normal(for: d.date), !n.tMax.isNaN else { return nil }
        return "العظمى " + MuznCore.normalSentence(value: d.tMax, normal: n.tMax)
    }

    private func hero(_ f: Forecast) -> some View {
        let c = f.current
        let dusty = store.extra.dust(at: Date()) >= 2
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("الآن · " + Fmt.condition(c.code)).font(.system(size: 12)).foregroundStyle(Theme.heroText2)
                    Text(Fmt.t(c.temp)).font(.system(size: 66, weight: .light)).monospacedDigit().foregroundStyle(.white)
                        .contentTransition(.numericText())
                    Text("المحسوسة " + Fmt.t(c.feels)).font(.system(size: 13)).foregroundStyle(Theme.heroText2)
                    if let y = yesterdayLine(f) {
                        Text(y).font(.system(size: 12)).foregroundStyle(Color(white: 0.85))
                            .padding(.horizontal, 10).padding(.vertical, 3).background(.white.opacity(0.1), in: Capsule())
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 6) {
                    WxGlyph(code: c.code, day: c.isDay, dusty: dusty, size: 74, onDark: true)
                    if let d = f.today {
                        Text("العظمى \(Fmt.t(d.tMax)) · الصغرى \(Fmt.t(d.tMin))").font(.system(size: 12)).foregroundStyle(Theme.heroText2)
                    }
                }
            }
            if let n = normalLine(f) {
                Text(n).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.gold)
            }
            let curve = todayCurve(f)
            Sparkline(values: curve.values, color: Color(red: 0.65, green: 0.63, blue: 1), fill: true, dot: curve.dot).frame(height: 54)
            Segmented(items: ["اليوم", "٤٨ ساعة", "١٠ أيام"], selection: $range, dark: true).frame(maxWidth: .infinity)
            heroActions(f)
        }
        .padding(18)
        .overlay(alignment: .topLeading) {
            // Context-aware live tactical pill when rain, dust, or warnings are active
            let hasWarn = !(store.extra.warnings ?? []).isEmpty
            if hasWarn || c.precip > 0.1 || dusty {
                HStack(spacing: 5) {
                    Circle()
                        .fill(hasWarn ? Theme.red : (c.precip > 0.1 ? Theme.cyan : Theme.amber))
                        .frame(width: 7, height: 7)
                    Text(hasWarn ? "تنبيه جوي نشط" : (c.precip > 0.1 ? "رصد هطول مباشر" : "أجواء مغبّرة"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(.white.opacity(0.14), in: Capsule())
                .padding(.top, 12)
                .padding(.leading, 18)
            }
        }
        .background {
            let hasWarn = !(store.extra.warnings ?? []).isEmpty
            ZStack {
                Theme.heroBackground(precip: c.precip, dusty: dusty, hasWarning: hasWarn)
                if store.settings.animatedSky {
                    SkyBackdrop(scene: MuznCore.skyScene(code: c.code, precip: c.precip, dusty: dusty), isDay: c.isDay)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .stroke(.white.opacity(0.14), lineWidth: 1)
            )
        }
    }

    private func shareText(_ f: Forecast) -> String {
        "\(store.selected.name): \(Fmt.t(f.current.temp)) \(Fmt.condition(f.current.code)). " + Read.now(f, dustLevel: store.extra.dust(at: Date()))
    }

    private func speechText(_ f: Forecast) -> String {
        let d = f.today
        return MuznCore.speech(place: store.selected.name, temp: f.current.temp, condition: Fmt.condition(f.current.code),
                               tMax: d?.tMax ?? f.current.temp, tMin: d?.tMin ?? f.current.temp,
                               nowSentence: Read.now(f, dustLevel: store.extra.dust(at: Date())),
                               warnings: (store.extra.warnings ?? []).map { "\($0.levelName) \($0.event)" })
    }

    private func shareCard(_ f: Forecast) {
        let d = f.today
        let card = ShareCardView(place: store.selected.name, temp: Fmt.t(f.current.temp), condition: Fmt.condition(f.current.code),
                                 range: d.map { "العظمى \(Fmt.t($0.tMax)) · الصغرى \(Fmt.t($0.tMin))" } ?? "",
                                 sentence: Read.now(f, dustLevel: store.extra.dust(at: Date())), code: f.current.code, isDay: f.current.isDay)
        Task { @MainActor in
            let r = ImageRenderer(content: card)
            r.scale = 3
            if let img = r.uiImage { shareImage = ShareImage(image: img) }
        }
    }

    @ViewBuilder private var lightningCard: some View {
        if let km = store.extra.lightningKm, km <= 100 { LightningCard(km: km, ageMin: store.extra.lightningAge) }
    }

    @ViewBuilder private var tideCard: some View {
        if let t = store.extra.tide { TideCard(tide: t) }
    }

    @ViewBuilder private var verifyCard: some View {
        if let v = store.extra.verify { InfoLineCard(icon: "checkmark.seal", title: "ما توقعناه أمس وما حدث", text: v) }
    }

    @ViewBuilder private var recordsCard: some View {
        if let r = store.extra.records { InfoLineCard(icon: "trophy", title: "أرقام قياسية لهذا اليوم", text: r) }
    }

    private var toolsRow: some View {
        ToolsRow(appointment: Appointments.load().first { $0.date > Date() }, verdict: nil, road: { showRoad = true }, appointments: { showAppts = true })
    }

    private func heroActions(_ f: Forecast) -> some View {
        HStack {
            heroAction("الرادار", "dot.radiowaves.left.and.right") { tab = 1 }
            heroAction("المطر", "cloud.rain") { tab = 2 }
            heroAction("النماذج", "chart.bar.xaxis") { showModels = true }
            heroAction("اقرأ لي", "speaker.wave.2") { Speech.toggle(speechText(f)) }
            Menu {
                ShareLink(item: shareText(f)) { Label("مشاركة نص", systemImage: "text.bubble") }
                Button { shareCard(f) } label: { Label("بطاقة صورة", systemImage: "photo") }
            } label: { actionLabel("مشاركة", "square.and.arrow.up") }
        }
    }

    private func heroAction(_ t: String, _ icon: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { actionLabel(t, icon) }.buttonStyle(.plain)
    }

    private func actionLabel(_ t: String, _ icon: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 18)).frame(width: 46, height: 46)
                .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            Text(t).font(.system(size: 11))
        }
        .foregroundStyle(Color(white: 0.9)).frame(maxWidth: .infinity)
    }

    // MARK: Rain

    private func rainCard(_ f: Forecast) -> some View {
        let sentence = Read.now(f, dustLevel: store.extra.dust(at: Date()))
        let spell = Read.spell(f)
        return Button { tab = 2 } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(spell == nil ? "الساعات الست القادمة" : "مطر قادم").font(.system(size: 12)).foregroundStyle(Theme.text2)
                        Text(sentence).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text).multilineTextAlignment(.leading)
                    }
                    Spacer()
                    if let s = spell { Chip(text: s.startMin <= 5 ? "الآن" : "يقترب") }
                }
                if let s = spell { Steps(done: s.startMin <= 5 ? 2 : 1, labels: stepLabels(s)) }
                if let sat = store.extra.satRain {
                    HStack(spacing: 6) {
                        Image(systemName: "dot.radiowaves.up.forward").font(.system(size: 11))
                        Text(sat ? "الأقمار الصناعية ترى مطراً فوقك الآن" : "الأقمار الصناعية لا ترى مطراً فوقك الآن").font(.system(size: 12))
                    }
                    .foregroundStyle(sat ? Theme.rainDeep : Theme.text2)
                }
            }
            .card()
        }
        .buttonStyle(.plain)
    }

    private func stepLabels(_ s: WxCore.RainSpell) -> [(String, String)] {
        let start = Date().addingTimeInterval(Double(s.startMin) * 60)
        let end = s.durationMin.map { start.addingTimeInterval(Double($0) * 60) }
        return [("الآن", s.startMin <= 5 ? "يمطر" : "جاف"),
                ("يبدأ", s.startMin <= 5 ? "بدأ" : "~ " + Fmt.clock(start)),
                ("يتوقف", end.map { "~ " + Fmt.clock($0) } ?? "بعد ٦ ساعات+")]
    }

    // MARK: Hours

    private func hourly(_ f: Forecast) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            CardTitle(title: "الساعات القادمة", trailing: "احتمال المطر")
            ScrollView(.horizontal) {
                HStack(spacing: 14) {
                    ForEach(Array(f.futureHours.prefix(24).enumerated()), id: \.element.id) { i, h in hourCell(h, first: i == 0) }
                }
            }
            .scrollIndicators(.hidden)
        }
        .card()
    }

    private func hourCell(_ h: Hour, first: Bool) -> some View {
        VStack(spacing: 6) {
            Text(first ? "الآن" : Fmt.hour(h.time)).font(.system(size: 12)).foregroundStyle(Theme.text2)
            WxGlyph(code: h.code, day: h.isDay, dusty: store.extra.dust(at: h.time) >= 2, size: 26)
            Text(Fmt.t(h.temp)).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.text)
            Capsule().fill(Theme.empty).frame(width: 6, height: 30)
                .overlay(alignment: .bottom) { Capsule().fill(Theme.rain).frame(width: 6, height: 30 * h.prob / 100) }
            Text("\(Int(h.prob))%").font(.system(size: 11)).foregroundStyle(h.prob >= 30 ? Theme.rainDeep : Theme.text2)
        }
        .frame(minWidth: 40)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Fmt.hour(h.time)): \(Fmt.t(h.temp))، \(Fmt.condition(h.code))، احتمال المطر \(Int(h.prob))٪")
    }

    // MARK: Tiles

    private func tiles(_ f: Forecast) -> some View {
        let c = f.current
        let next = Array(f.futureHours.prefix(12))
        let hi = MuznCore.heatIndex(temp: c.temp, rh: c.humidity)
        let p = store.selected
        let nowHour = f.hours.min { abs($0.time.timeIntervalSinceNow) < abs($1.time.timeIntervalSinceNow) }
        let ut = nowHour.flatMap { Fmt.utci($0, lat: p.lat, lon: p.lon) }
        let utSeries = next.map { Fmt.utci($0, lat: p.lat, lon: p.lon) ?? $0.feels }
        let dust = store.extra.dust(at: Date())
        let dustSeries = next.map { h in store.extra.dust.min { abs($0.time.timeIntervalSince(h.time)) < abs($1.time.timeIntervalSince(h.time)) }?.dust ?? 0 }
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            tile("الرياح", "\(Int(c.wind.rounded())) كم/س", "هبّات حتى \(Int(c.gust.rounded())) · \(Fmt.dir(c.windDir))", next.map(\.wind), Theme.accent)
            tile("الغبار", MuznCore.dustText(dust), dust >= 2 ? "انتبه على الطرق" : "توقع CAMS", dustSeries, Theme.dust)
            if let ut {
                tile("الإحساس الحراري", MuznCore.utciText(MuznCore.utciLevel(ut)), "UTCI \(Fmt.t(ut)) · مع الشمس والرياح", utSeries, Theme.orange)
            } else {
                tile("الإجهاد الحراري", MuznCore.heatText(MuznCore.heatLevel(hi)), "مؤشر الحرارة \(Fmt.t(hi))", next.map(\.feels), Theme.orange)
            }
            tile("الرطوبة", "\(Int(c.humidity))%", "نقطة الندى \(Fmt.t(c.dew))", next.map(\.humidity), Theme.cyan)
            if let ps = nowHour?.pressure {
                let t0 = Date().timeIntervalSince1970
                let d = MuznCore.pressureChange(times: f.hours.map { $0.time.timeIntervalSince1970 }, values: f.hours.map { $0.pressure }, from: t0, to: t0 + 3 * 3600)
                tile("الضغط الجوي", "\(Int(ps.rounded())) هـ.ب", d.map { MuznCore.pressureTrendText($0) } ?? "—", next.compactMap(\.pressure), Theme.accent)
            }
            tile("الأشعة فوق البنفسجية", uvText(c.uv), "المؤشر \(Int(c.uv.rounded()))", next.map(\.uv), Theme.amber)
            tile("الرؤية", visText(c.visibility), next.contains { ($0.visibility ?? 99_999) < 1000 } ? "ضباب محتمل" : "خلال ١٢ ساعة", next.map { ($0.visibility ?? 20_000) / 1000 }, Theme.text2)
        }
    }

    private func uvText(_ v: Double) -> String { v < 3 ? "منخفض" : v < 6 ? "متوسط" : v < 8 ? "مرتفع" : v < 11 ? "مرتفع جداً" : "شديد" }
    private func visText(_ m: Double?) -> String {
        guard let m else { return "—" }
        return m >= 10_000 ? "أكثر من ١٠ كم" : m >= 1000 ? "\(Int(m / 1000)) كم" : "\(Int(m)) م"
    }

    private func tile(_ k: String, _ v: String, _ d: String, _ series: [Double], _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(k).font(.system(size: 12)).foregroundStyle(Theme.text2)
            HStack(alignment: .bottom) {
                Text(v).font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                Sparkline(values: series, color: color).frame(width: 52, height: 22)
            }
            Text(d).font(.system(size: 11)).foregroundStyle(Theme.text2).lineLimit(1).minimumScaleFactor(0.8)
        }
        .card(padding: 12, radius: 20)
        .accessibilityElement(children: .combine)
    }

    // MARK: Best window

    private func outing(_ f: Forecast) -> [(hour: Hour, o: WxCore.OutingHour)] {
        let cal = Calendar.current, today = cal.startOfDay(for: Date())
        return f.hours.compactMap { h in
            guard h.time >= Date().addingTimeInterval(-1800) else { return nil }
            let day = cal.dateComponents([.day], from: today, to: cal.startOfDay(for: h.time)).day ?? 0
            guard day <= 1, cal.component(.hour, from: h.time) >= 6 else { return nil }
            return (h, WxCore.OutingHour(time: h.time.timeIntervalSince1970, day: day, feels: h.feels, wind: h.wind, gust: h.gust,
                                         prob: h.prob, precip: h.precip, lightning: h.lightning, dust: store.extra.dust(at: h.time)))
        }
    }

    @ViewBuilder private func bestWindow(_ f: Forecast) -> some View {
        let hs = outing(f)
        if let w = WxCore.bestWindow(hs.map(\.o)) {
            let label = WxCore.windowLabel(w.score, ar: true)
            let start = hs[w.start].hour.time, end = hs[w.end].hour.time.addingTimeInterval(3600)
            let reasons = WxCore.windowReasons(hs.map(\.o)[w.start...w.end], ar: true)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("أفضل وقت للخروج").font(.system(size: 12)).foregroundStyle(Theme.text2)
                        Text((Calendar.current.isDateInToday(start) ? "اليوم " : "غداً ") + Fmt.hour(start) + " – " + Fmt.hour(end))
                            .font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.text)
                    }
                    Spacer()
                    Chip(text: label.text, fg: label.level == 2 ? Theme.green : Theme.accentText, bg: label.level == 2 ? Theme.green.opacity(0.12) : Theme.accentSoft)
                }
                HStack(spacing: 8) {
                    ForEach(reasons.indices, id: \.self) { i in
                        VStack(spacing: 2) {
                            Text(reasons[i].title).font(.system(size: 10)).foregroundStyle(Theme.text2)
                            Text(reasons[i].value).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 6).background(Theme.card2, in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
            .card()
        }
    }

    // MARK: Station

    @ViewBuilder private func stationCard(_ f: Forecast) -> some View {
        if let o = store.extra.observation {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(title: "قراءة حقيقية من أقرب محطة", trailing: Fmt.ago(o.time))
                Text("\(o.name) · \(Int(o.km.rounded())) كم").font(.system(size: 12)).foregroundStyle(Theme.text2)
                HStack(spacing: 8) {
                    obsCell("الحرارة", o.temp.map(Fmt.t) ?? "—", sub: "النموذج " + Fmt.t(f.current.temp))
                    obsCell("الرياح", o.windKmh.map { "\(Int($0.rounded())) كم/س" } ?? "—", sub: o.windDir.map(Fmt.dir) ?? "متغيرة")
                    obsCell("الرؤية", o.visibility ?? "—", sub: o.weather ?? (o.dew.flatMap { d in o.temp.map { "رطوبة \(Int(MuznCore.humidity(temp: $0, dew: d)))%" } } ?? ""))
                }
            }
            .card()
        }
    }

    private func obsCell(_ k: String, _ v: String, sub: String) -> some View {
        VStack(spacing: 3) {
            Text(k).font(.system(size: 11)).foregroundStyle(Theme.text2)
            Text(v).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.7)
            Text(sub).font(.system(size: 10)).foregroundStyle(Theme.text2).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8).background(Theme.card2, in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: Odds

    @ViewBuilder private var oddsCard: some View {
        let odds = Array(store.extra.odds.filter { $0.date >= Calendar.current.startOfDay(for: Date()) }.prefix(7))
        if !odds.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(title: "الاحتمالات", trailing: "\(odds[0].members) سيناريو")
                Text("من ٨ مجموعات عالمية بالوزن نفسه (منها ECMWF وAIFS وGoogle وNOAA): فرصة المطر، ونطاق العظمى المرجّح.")
                    .font(.system(size: 11)).foregroundStyle(Theme.text2)
                ForEach(odds) { d in oddsRow(d) }
            }
            .card()
        }
    }

    private func oddsRow(_ d: OddsDay) -> some View {
        HStack(spacing: 10) {
            Text(Fmt.weekday(d.date)).font(.system(size: 13)).foregroundStyle(Theme.text).frame(width: 58, alignment: .leading)
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.empty)
                GeometryReader { g in Capsule().fill(Theme.rain).frame(width: max(4, g.size.width * d.rain)) }
            }
            .frame(height: 8).environment(\.layoutDirection, .leftToRight)
            Text("مطر \(MuznCore.percent(d.rain))%").font(.system(size: 12, weight: .medium)).foregroundStyle(d.rain >= 0.3 ? Theme.rainDeep : Theme.text2)
                .frame(width: 66, alignment: .leading)
            Text("\(Int(d.tLo.rounded()))–\(Int(d.tHi.rounded()))°").font(.system(size: 12)).foregroundStyle(Theme.text2).frame(width: 48)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Ten days

    private func days(_ f: Forecast) -> some View {
        let ds = Array(f.futureDays.prefix(10))
        let lo = ds.map(\.tMin).min() ?? 0, hi = ds.map(\.tMax).max() ?? 1
        return VStack(alignment: .leading, spacing: 4) {
            CardTitle(title: "١٠ أيام")
            ForEach(ds) { d in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(Fmt.weekday(d.date)).font(.system(size: 14)).foregroundStyle(Theme.text)
                        Text(Fmt.hijriShort(d.date)).font(.system(size: 10)).foregroundStyle(Theme.text2).lineLimit(1)
                    }
                    .frame(width: 80, alignment: .leading)
                    WxGlyph(code: d.code, size: 24)
                    Text(d.prob >= 20 ? "\(Int(d.prob))%" : "").font(.system(size: 11)).foregroundStyle(Theme.rainDeep).frame(width: 32)
                    Text(Fmt.t(d.tMin)).font(.system(size: 14)).foregroundStyle(Theme.text2).frame(width: 32)
                    RangeBar(lo: d.tMin, hi: d.tMax, minAll: lo, maxAll: hi)
                    Text(Fmt.t(d.tMax)).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.text).frame(width: 32)
                }
                .frame(height: 46)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(Fmt.weekday(d.date)) \(Fmt.hijriShort(d.date)): \(Fmt.condition(d.code))، العظمى \(Fmt.t(d.tMax))، الصغرى \(Fmt.t(d.tMin))")
            }
        }
        .card()
    }

    // MARK: Season, models, footer

    private var seasonCard: some View {
        let c = Calendar.current.dateComponents([.month, .day], from: Date())
        let s = MuznCore.season(month: c.month ?? 1, day: c.day ?? 1)
        return VStack(alignment: .leading, spacing: 6) {
            Text(Fmt.longDate(Date()) + " · " + Fmt.hijri(Date())).font(.system(size: 12)).foregroundStyle(Theme.text2)
            HStack {
                Text("نحن في " + s.season.name).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.text)
                Spacer()
                Chip(text: "اليوم \(s.dayIndex) من \(s.season.days)", fg: Theme.accentText, bg: Theme.accentSoft)
            }
            Text(s.season.note).font(.system(size: 13)).foregroundStyle(Theme.text2)
            Text("يبدأ \(s.next.name) بعد \(s.daysToNext) يوماً · تقويم شعبي تقريبي").font(.system(size: 11)).foregroundStyle(Theme.text2)
        }
        .card()
    }

    @ViewBuilder private var modelsCard: some View {
        let runs = (store.runs[store.selected.id] ?? []).filter(\.ok)
        if let a = MuznCore.agreement(runs.map(\.rain24)) {
            let agree = Int((a.share * Double(runs.count)).rounded())
            Button { showModels = true } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("ثقة التوقع").font(.system(size: 12)).foregroundStyle(Theme.text2)
                        Text(MuznCore.confidenceText(a.share)).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.text)
                        Text("\(agree) من \(runs.count) نماذج \(a.wet ? "تتوقع مطراً" : "لا تتوقع مطراً") خلال ٢٤ ساعة")
                            .font(.system(size: 12)).foregroundStyle(Theme.text2)
                    }
                    Spacer()
                    Image(systemName: "chevron.left").foregroundStyle(Theme.text2)
                }
                .card()
            }
            .buttonStyle(.plain)
        }
    }

    private func footer(_ f: Forecast) -> some View {
        VStack(spacing: 6) {
            Link("الإنذارات الرسمية: المركز الوطني للأرصاد", destination: URL(string: "https://www.ncm.gov.sa/")!)
                .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.accentText)
            Text("آخر تحديث \(Fmt.ago(f.fetchedAt)) · Open-Meteo · CAMS · EUMETSAT · NCM · aviationweather.gov · GDACS")
                .font(.system(size: 11)).foregroundStyle(Theme.text2)
        }
        .frame(maxWidth: .infinity).padding(.top, 4)
    }
}
