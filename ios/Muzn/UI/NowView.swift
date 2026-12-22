import SwiftUI

/// "الآن": hero card, rain tracking, hours, details, best time out, nearest station, odds, ten days, season.
struct NowView: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var scheme
    @Binding var tab: Int
    var wide = false
    @State private var range = 0
    @State private var showSettings = UserDefaults.standard.bool(forKey: "startSettings")
    @State private var showModels = false
    @State private var showRoad = false
    @State private var showAppts = false
    @State private var shareImage: ShareImage?
    @State private var showMore = false

    /// Bundled approved-image background (ios/Muzn/Resources/muzn-night-bg.jpg).
    static func bgImage(_ name: String) -> UIImage? {
        for sub in [nil, "Resources"] as [String?] {
            if let url = Bundle.main.url(forResource: name, withExtension: "jpg", subdirectory: sub),
               let img = UIImage(contentsOfFile: url.path) { return img }
        }
        return nil
    }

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
        .background {
            // 2.7: the approved image itself as the page: rainy navy sky, crescent,
            // illuminated Madinah at the foot. Falls back to the living sky until
            // muzn-night-bg.jpg is uploaded to the repo.
            ZStack {
                if !store.usesPhoto(dark: scheme == .dark) {
                    SkyBackground(live: true)
                } else if let bg = Self.bgImage(scheme == .dark ? "muzn-night-bg" : "muzn-dawn-bg") {
                    Image(uiImage: bg).resizable().scaledToFill()
                    if scheme == .dark {
                        LinearGradient(colors: [.black.opacity(0.28), .clear, .black.opacity(0.18)],
                                       startPoint: .top, endPoint: .bottom)
                    } else {
                        LinearGradient(colors: [.white.opacity(0.32), .white.opacity(0.10), .white.opacity(0.22)],
                                       startPoint: .top, endPoint: .bottom)
                    }
                } else if let f = store.forecast {
                    Theme.skyGradient(code: f.current.code, isDay: f.current.isDay)
                    if store.settings.animatedSky {
                        SkyBackdrop(scene: MuznCore.skyScene(code: f.current.code, precip: f.current.precip,
                                                             dusty: store.extra.dust(at: Date()) >= 2),
                                    isDay: f.current.isDay)
                    }
                } else { Theme.bg }
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showSettings) { SettingsView().environmentObject(store) }
        .sheet(isPresented: $showModels) { ModelsView().environmentObject(store) }
        .sheet(isPresented: $showRoad) { RoadView().environmentObject(store) }
        .sheet(isPresented: $showAppts) { AppointmentsView().environmentObject(store) }
        .sheet(item: $shareImage) { ShareSheet(items: [$0.image]).ignoresSafeArea() }
        .sheet(isPresented: Binding(get: { !store.settings.onboarded && store.forecast != nil }, set: { if !$0 { store.settings.onboarded = true } })) {
            InterestsSheet().environmentObject(store)
        }
    }

    /// 3.3: what is happening now, for the smart order.
    private func context(_ f: Forecast) -> MuznCore.CardContext {
        let e = store.extra, now = Date()
        let next3 = f.hours.filter { $0.time >= now.addingTimeInterval(-1800) && $0.time <= now.addingTimeInterval(3 * 3600) }
        let next12 = f.hours.filter { $0.time >= now && $0.time <= now.addingTimeInterval(12 * 3600) }
        return MuznCore.CardContext(
            rainSoon: f.current.precip >= 0.1 || next3.contains { $0.precip >= 0.2 || $0.prob >= 60 },
            warnings: !e.liveWarnings.isEmpty || warningsUnknown,
            storm: !(e.storms ?? []).isEmpty,
            lightning: (e.lightningKm ?? .infinity) <= 50,
            heat: (next12.map(\.feels).max() ?? 0) >= 43,
            wadiRisk: (e.wadis ?? []).contains { $0.level >= 1 },
            cyclones: !(e.cyclones ?? []).isEmpty,
            badAir: (e.air?.aqi ?? 0) >= MuznCore.badAirIndex)
    }

    /// 3.4: the official feed could not be read, so "no warnings" is not known.
    private var warningsUnknown: Bool {
        store.extra.warningsFailed == true && MuznCore.inKingdom(store.selected.lat, store.selected.lon)
    }

    /// 3.4: cards with nothing to show are left out, so «المزيد» counts only real ones.
    private func hasData(_ k: String) -> Bool {
        let e = store.extra
        switch k {
        case "sea": return e.sea != nil
        case "tide": return e.tide != nil
        case "air": return e.air != nil
        case "yanbuSea": return e.yanbuSea != nil
        case "roadYM": return e.roadYM != nil
        case "station": return e.observation != nil
        case "wadis": return (e.wadis ?? []).contains { $0.level > 0 }
        case "weeks": return !(e.weeks ?? []).isEmpty
        case "odds": return !e.odds.isEmpty
        case "facts": return e.verify != nil || e.records != nil
        case "models", "confidence": return (store.runs[store.selected.id] ?? []).contains { $0.ok }
        default: return true
        }
    }

    private func arranged(_ f: Forecast) -> (main: [String], more: [String]) {
        let a = MuznCore.arrangeCards(order.filter(hasData), context(f), smart: store.settings.smartOrder)
        return store.settings.focusHome ? a : (a.main + a.more, [])
    }

    @ViewBuilder private func moreSection(_ more: [String], _ f: Forecast) -> some View {
        if !more.isEmpty {
            Button { withAnimation(.easeOut(duration: 0.2)) { showMore.toggle() } } label: {
                HStack {
                    Text(showMore ? "إخفاء البطاقات الإضافية" : "المزيد (\(more.count) بطاقة)").mFont(14, .semibold)
                    Spacer()
                    Image(systemName: showMore ? "chevron.up" : "chevron.down").mFont(12, .bold)
                }
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 18).frame(minHeight: 48)
                .darkCard(padding: 0)
            }
            .buttonStyle(.plain)
            if showMore { ForEach(more, id: \.self) { k in card(k, f) } }
        }
    }

    /// 1.4: cards in the order the user chose, minus the hidden ones.
    private var order: [String] { NowCards.visible(store.settings) }

    private func card(_ k: String, _ f: Forecast) -> AnyView {
        switch k {
        case "warnings": return AnyView(WarningsCard(warnings: store.extra.liveWarnings, unknown: warningsUnknown))
        case "hero": return AnyView(hero(f).contentShape(Rectangle()).simultaneousGesture(DragGesture(minimumDistance: 30, coordinateSpace: .global).onEnded { store.swipe($0) }))
        case "summary": return AnyView(highlightsCard(f))
        case "rainwind": return AnyView(RainWindCard(f: f))
        case "barr": return AnyView(barrCard(f))
        case "confidence": return AnyView(confidenceStrip)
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
        case "garden": return AnyView(GardenCard(f: f))
        case "solar": return AnyView(SolarCard(f: f))
        case "moon": return AnyView(MoonCard())
        case "air": return AnyView(store.extra.air.map { AirCard(air: $0) })
        case "yanbuSea": return AnyView(store.extra.yanbuSea.map { YanbuSeaCard(sea: $0, wind: store.extra.yanbuWind) })
        case "roadYM": return AnyView(store.extra.roadYM.map { RoadYMCard(road: $0) })
        default: return AnyView(EmptyView())
        }
    }

    private func narrowBody(_ f: Forecast) -> some View {
        VStack(spacing: 14) {
            header
            PlaceDots()
            offlineBadge(f)
            let a = arranged(f)
            ForEach(a.main, id: \.self) { k in card(k, f) }
            moreSection(a.more, f)
            footer(f)
        }
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 100)
    }

    private func wideBody(_ f: Forecast) -> some View {
        let a = arranged(f), o = a.main, half = (o.count + 1) / 2
        return VStack(spacing: 14) {
            header
            PlaceDots()
            offlineBadge(f)
            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 14) { ForEach(Array(o.prefix(half)), id: \.self) { k in card(k, f) } }
                VStack(spacing: 14) { ForEach(Array(o.dropFirst(half)), id: \.self) { k in card(k, f) } }
            }
            moreSection(a.more, f)
            footer(f)
        }
        .padding(20)
    }

    @ViewBuilder private func offlineBadge(_ f: Forecast) -> some View {
        if Zone.isAway {
            Text("الأوقات بتوقيت " + store.selected.name).mFont(12).foregroundStyle(Theme.text2)
                .padding(.horizontal, 12).padding(.vertical, 6).background(Theme.card2, in: Capsule())
        }
        if store.offline {
            Text("بلا اتصال · آخر تحديث " + Fmt.ago(f.fetchedAt)).mFont(12).foregroundStyle(Theme.text2)
                .padding(.horizontal, 12).padding(.vertical, 6).background(Theme.card2, in: Capsule())
        }
    }

    /// "اليوم في جملة" (or tomorrow late in the evening).
    @ViewBuilder private func daySummaryCard(_ f: Forecast) -> some View {
        let cal = Zone.cal, now = Date()
        let today = f.hours.filter { cal.isDateInToday($0.time) && $0.time >= now.addingTimeInterval(-3600) }
        let useToday = today.count >= 6
        let hs = useToday ? today : f.hours.filter { cal.isDateInTomorrow($0.time) }
        let text = MuznCore.daySummary(hs.map { MuznCore.SummaryHour(hour: cal.component(.hour, from: $0.time), temp: $0.temp, precip: $0.precip,
                                                                        prob: $0.prob, gust: $0.gust, code: $0.code) },
                                       dust: hs.map { store.extra.dust(at: $0.time) }.max() ?? 0)
        if let text { InfoLineCard(icon: "sun.max", title: useToday ? "اليوم في جملة" : "غداً في جملة", text: text) }
    }

    /// 3.3: «أبرز اليوم», three short lines instead of one sentence.
    @ViewBuilder private func highlightsCard(_ f: Forecast) -> some View {
        let cal = Zone.cal, now = Date()
        let today = f.hours.filter { cal.isDateInToday($0.time) && $0.time >= now.addingTimeInterval(-3600) }
        let useToday = today.count >= 6
        let hs = useToday ? today : f.hours.filter { cal.isDateInTomorrow($0.time) }
        let warn = store.extra.liveWarnings.first.map { "\($0.event) (\($0.levelName))" }
        let lines = MuznCore.highlights(hs.map { MuznCore.HighlightHour(hour: cal.component(.hour, from: $0.time), temp: $0.temp, precip: $0.precip,
                                                                       prob: $0.prob, gust: $0.gust, uv: $0.uv) },
                                        dust: hs.map { store.extra.dust(at: $0.time) }.max() ?? 0, warning: warn)
        if !lines.isEmpty {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "sparkles").mFont(20).foregroundStyle(Theme.gold).frame(width: 26)
                VStack(alignment: .leading, spacing: 6) {
                    Text(useToday ? "أبرز اليوم" : "أبرز الغد").mFont(12).foregroundStyle(.white.opacity(0.7))
                    ForEach(lines, id: \.self) { l in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Circle().fill(Theme.cyan).frame(width: 5, height: 5)
                            Text(l).mFont(14, .medium).foregroundStyle(.white).multilineTextAlignment(.leading)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .darkCard()
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Header

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        return h < 12 ? "صباح الخير" : "مساء الخير"
    }

    private var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: "cloud.rain.fill").mFont(26).foregroundStyle(Theme.text)
                    Text("مُزن").mFont(30, .bold).foregroundStyle(Theme.text)
                }
                Text("طقس " + store.selected.name).mFont(12).foregroundStyle(Theme.cyan)
            }
            Spacer()
            if store.loading { ProgressView().controlSize(.small) }
            Button { tab = 3 } label: { IconCircle(system: "mappin", label: "المدن") }.buttonStyle(.plain)
            Button { showSettings = true } label: { IconCircle(system: "gearshape", label: "الإعدادات") }.buttonStyle(.plain)
        }
    }

    // MARK: Hero

    private func todayCurve(_ f: Forecast) -> (values: [Double], dot: Int?) {
        let cal = Zone.cal, now = Date()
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

    /// 2.5 «سماء الليل الممطرة» (approved design): no hero card at all. A huge frameless
    /// temperature sits directly on the living rainy-night sky, one decision line under it,
    /// a rain-hours strip, then exactly two glass cards: wind and humidity.
    private func hero(_ f: Forecast) -> some View {
        let dusty: Bool = store.extra.dust(at: Date()) >= 2
        let hasWarn: Bool = !store.extra.liveWarnings.isEmpty
        return VStack(alignment: .leading, spacing: 14) {
            heroHeader(f, dusty: dusty)
            heroDecision(f)
            heroWarnPill(f, dusty: dusty, hasWarn: hasWarn)
            rainStrip(f)
            heroTiles(f)
            heroActions(f)
        }
        .padding(.horizontal, 6).padding(.top, 16).padding(.bottom, 4)
    }

    private func heroHeader(_ f: Forecast, dusty: Bool) -> some View {
        let c = f.current
        let dateText: String = (c.isDay ? "اليوم " : "الليلة ") + Fmt.longDate(Date())
        var rangeText: String = ""
        if let d = f.today { rangeText = "الصغرى " + Fmt.t(d.tMin) + "  |  الكبرى " + Fmt.t(d.tMax) }
        return VStack(spacing: 2) {
            HStack(spacing: 6) {
                Image(systemName: "mappin").mFont(22).foregroundStyle(Theme.text)
                Text(store.selected.name).mFont(34, .bold).foregroundStyle(Theme.text).lineLimit(1)
            }
            Text(dateText).mFont(15).foregroundStyle(Theme.cyan)
            Text(Fmt.t(c.temp)).font(.custom("IBMPlexSansArabic-Light", size: 132)).monospacedDigit().foregroundStyle(Theme.text)
                .contentTransition(.numericText()).shadow(color: .black.opacity(0.35), radius: 18, y: 6)
                .padding(.vertical, -18)
            HStack(spacing: 8) {
                WxGlyph(code: c.code, day: c.isDay, dusty: dusty, size: 34, onDark: true)
                Text(Fmt.condition(c.code)).mFont(26, .semibold).foregroundStyle(Theme.text)
            }
            Text(rangeText).mFont(15).foregroundStyle(Theme.cyan)
        }
        .frame(maxWidth: .infinity)
    }

    private func heroDecision(_ f: Forecast) -> some View {
        let line: String = "قرار اليوم: " + Read.now(f, dustLevel: store.extra.dust(at: Date()))
        return HStack(spacing: 10) {
            Image(systemName: "umbrella").mFont(18).foregroundStyle(Theme.gold)
                .frame(width: 40, height: 40).overlay(Circle().stroke(Theme.gold.opacity(0.7), lineWidth: 1))
            Text(line).mFont(15, .semibold).foregroundStyle(Theme.gold).lineLimit(2)
            Spacer(minLength: 0)
            Image(systemName: "chevron.left").mFont(13).foregroundStyle(Theme.gold)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .exactGlass(radius: 20, gold: true)
    }

    @ViewBuilder
    private func heroWarnPill(_ f: Forecast, dusty: Bool, hasWarn: Bool) -> some View {
        let precip: Double = f.current.precip
        if hasWarn || precip > 0.1 || dusty {
            let dotColor: Color = hasWarn ? Theme.red : (precip > 0.1 ? Theme.cyan : Theme.amber)
            let label: String = hasWarn ? "تنبيه جوي نشط" : (precip > 0.1 ? "هطول الآن" : "أجواء مغبّرة")
            HStack(spacing: 5) {
                Circle().fill(dotColor).frame(width: 7, height: 7)
                Text(label).mFont(12, .semibold).foregroundStyle(Theme.text)
            }
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(Theme.card2, in: Capsule())
        }
    }

    private func heroTiles(_ f: Forecast) -> some View {
        let c = f.current
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: "wind").mFont(18).foregroundStyle(Theme.text)
                        .frame(width: 44, height: 44).exactGlassCircle()
                    VStack(alignment: .leading, spacing: 0) {
                        Text("الرياح").mFont(16, .semibold).foregroundStyle(Theme.text)
                        Text(Fmt.dir(c.windDir)).mFont(12).foregroundStyle(Theme.cyan)
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(Int(c.wind.rounded()))").font(.custom("IBMPlexSansArabic-Light", size: 48)).foregroundStyle(Theme.text)
                    Text("كم/س").mFont(15).foregroundStyle(Theme.cyan)
                }
                Text("هبات حتى \(Int(c.gust.rounded())) كم/س").mFont(13).foregroundStyle(Theme.cyan)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(16)
            .exactGlass(radius: 24)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: "drop").mFont(18).foregroundStyle(Theme.text)
                        .frame(width: 44, height: 44).exactGlassCircle()
                    VStack(alignment: .leading, spacing: 0) {
                        Text("الرطوبة").mFont(16, .semibold).foregroundStyle(Theme.text)
                        Text("نسبة الهواء").mFont(12).foregroundStyle(Theme.cyan)
                    }
                }
                Text("\(Int(c.humidity))%").font(.custom("IBMPlexSansArabic-Light", size: 48)).foregroundStyle(Theme.text)
                Capsule().fill(Theme.line.opacity(0.55)).frame(height: 4)
                    .overlay(alignment: .leading) {
                        Capsule().fill(LinearGradient(colors: [Theme.cyan, Theme.gold], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(8, 120 * c.humidity / 100), height: 4)
                    }
                Text("نقطة الندى " + Fmt.t(c.dew)).mFont(13).foregroundStyle(Theme.text.opacity(0.85))
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(16)
            .exactGlass(radius: 24)
        }
    }

    /// أمطار الساعات القادمة: 7 columns, time, glyph, probability, temperature, progress line.
    private func rainStrip(_ f: Forecast) -> some View {
        let hours = Array(f.futureHours.prefix(7))
        return VStack(spacing: 10) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "drop.fill").mFont(14).foregroundStyle(Theme.cyan)
                    Text("أمطار الساعات القادمة").mFont(16, .semibold).foregroundStyle(Theme.text)
                }
                Spacer()
                Text("اليوم").mFont(13).foregroundStyle(Theme.cyan)
                Image(systemName: "chevron.left").mFont(11).foregroundStyle(Theme.cyan)
            }
            HStack(spacing: 4) {
                ForEach(Array(hours.enumerated()), id: \.element.id) { i, h in
                    VStack(spacing: 6) {
                        Text(i == 0 ? "الآن" : Fmt.hour(h.time)).mFont(13).foregroundStyle(i == 0 ? Theme.cyan : Theme.text.opacity(0.9))
                        WxGlyph(code: h.code, day: h.isDay, size: 30, onDark: true)
                        Text("\(Int(h.prob))%").mFont(14, .medium).foregroundStyle(Theme.cyan)
                        Text(Fmt.t(h.temp)).mFont(14).foregroundStyle(Theme.text)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            Capsule().fill(Theme.line.opacity(0.55)).frame(height: 3)
                .overlay(alignment: .leading) {
                    Capsule().fill(Theme.cyan).frame(width: 220, height: 3)
                }
        }
        .padding(16)
        .exactGlass(radius: 24)
    }

    private func glassTile(_ title: String, _ value: String, _ detail: String, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: icon).mFont(13).foregroundStyle(Theme.cyan)
                Text(title).mFont(13).foregroundStyle(Theme.text2)
            }
            Text(value).mFont(26, .bold).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.7)
            Text(detail).mFont(12).foregroundStyle(Theme.text2).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .exactGlass(radius: 24)
        .accessibilityElement(children: .combine)
    }

    private func shareText(_ f: Forecast) -> String {
        "\(store.selected.name): \(Fmt.t(f.current.temp)) \(Fmt.condition(f.current.code)). " + Read.now(f, dustLevel: store.extra.dust(at: Date()))
    }

    private func speechText(_ f: Forecast) -> String {
        let d = f.today
        return MuznCore.speech(place: store.selected.name, temp: f.current.temp, condition: Fmt.condition(f.current.code),
                               tMax: d?.tMax ?? f.current.temp, tMin: d?.tMin ?? f.current.temp,
                               nowSentence: Read.now(f, dustLevel: store.extra.dust(at: Date())),
                               warnings: store.extra.liveWarnings.map { "\($0.levelName) \($0.event)" })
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
            Image(systemName: icon).mFont(18).frame(width: 46, height: 46)
                .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            Text(t).mFont(11)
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
                        Text(spell == nil ? "الساعات الست القادمة" : "مطر قادم").mFont(12).foregroundStyle(Theme.text2)
                        Text(sentence).mFont(15, .semibold).foregroundStyle(Theme.text).multilineTextAlignment(.leading)
                    }
                    Spacer()
                    if let s = spell { Chip(text: s.startMin <= 5 ? "الآن" : "يقترب") }
                }
                if let s = spell { Steps(done: s.startMin <= 5 ? 2 : 1, labels: stepLabels(s)) }
                if let sat = store.extra.satRain {
                    HStack(spacing: 6) {
                        Image(systemName: "dot.radiowaves.up.forward").mFont(11)
                        Text(sat ? "الأقمار الصناعية ترى مطراً فوقك الآن" : "الأقمار الصناعية لا ترى مطراً فوقك الآن").mFont(12)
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
            Text(first ? "الآن" : Fmt.hour(h.time)).mFont(12).foregroundStyle(Theme.text2)
            WxGlyph(code: h.code, day: h.isDay, dusty: store.extra.dust(at: h.time) >= 2, size: 26)
            Text(Fmt.t(h.temp)).mFont(15, .medium).foregroundStyle(Theme.text)
            Capsule().fill(Theme.empty).frame(width: 6, height: 30)
                .overlay(alignment: .bottom) { Capsule().fill(Theme.rain).frame(width: 6, height: 30 * h.prob / 100) }
            Text("\(Int(h.prob))%").mFont(11).foregroundStyle(h.prob >= 30 ? Theme.rainDeep : Theme.text2)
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
            Text(k).mFont(12).foregroundStyle(Theme.text2)
            HStack(alignment: .bottom) {
                Text(v).mFont(18, .semibold).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                Sparkline(values: series, color: color).frame(width: 52, height: 22)
            }
            Text(d).mFont(11).foregroundStyle(Theme.text2).lineLimit(1).minimumScaleFactor(0.8)
        }
        .card(padding: 12, radius: 20)
        .accessibilityElement(children: .combine)
    }

    // MARK: Best window

    private func outing(_ f: Forecast) -> [(hour: Hour, o: WxCore.OutingHour)] {
        let cal = Zone.cal, today = cal.startOfDay(for: Date())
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
                        Text("أفضل وقت للخروج").mFont(12).foregroundStyle(Theme.text2)
                        Text((Zone.cal.isDateInToday(start) ? "اليوم " : "غداً ") + Fmt.hour(start) + " – " + Fmt.hour(end))
                            .mFont(17, .semibold).foregroundStyle(Theme.text)
                    }
                    Spacer()
                    Chip(text: label.text, fg: label.level == 2 ? Theme.green : Theme.accentText, bg: label.level == 2 ? Theme.green.opacity(0.12) : Theme.accentSoft)
                }
                HStack(spacing: 8) {
                    ForEach(reasons.indices, id: \.self) { i in
                        VStack(spacing: 2) {
                            Text(reasons[i].title).mFont(10).foregroundStyle(Theme.text2)
                            Text(reasons[i].value).mFont(12, .medium).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.7)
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
                Text("\(o.name) · \(Int(o.km.rounded())) كم").mFont(12).foregroundStyle(Theme.text2)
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
            Text(k).mFont(11).foregroundStyle(Theme.text2)
            Text(v).mFont(15, .semibold).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.7)
            Text(sub).mFont(10).foregroundStyle(Theme.text2).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8).background(Theme.card2, in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: Odds

    @ViewBuilder private var oddsCard: some View {
        let odds = Array(store.extra.odds.filter { $0.date >= Zone.cal.startOfDay(for: Date()) }.prefix(7))
        if !odds.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(title: "الاحتمالات", trailing: "\(odds[0].members) سيناريو")
                Text("من ٨ مجموعات عالمية بالوزن نفسه (منها ECMWF وAIFS وGoogle وNOAA): فرصة المطر، ونطاق العظمى المرجّح.")
                    .mFont(11).foregroundStyle(Theme.text2)
                ForEach(odds) { d in oddsRow(d) }
            }
            .card()
        }
    }

    private func oddsRow(_ d: OddsDay) -> some View {
        HStack(spacing: 10) {
            Text(Fmt.weekday(d.date)).mFont(13).foregroundStyle(Theme.text).frame(width: 58, alignment: .leading)
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.empty)
                GeometryReader { g in Capsule().fill(Theme.rain).frame(width: max(4, g.size.width * d.rain)) }
            }
            .frame(height: 8).environment(\.layoutDirection, .leftToRight)
            Text("مطر \(MuznCore.percent(d.rain))%").mFont(12, .medium).foregroundStyle(d.rain >= 0.3 ? Theme.rainDeep : Theme.text2)
                .frame(width: 66, alignment: .leading)
            Text("\(Int(d.tLo.rounded()))–\(Int(d.tHi.rounded()))°").mFont(12).foregroundStyle(Theme.text2).frame(width: 48)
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
                        Text(Fmt.weekday(d.date)).mFont(14).foregroundStyle(Theme.text)
                        Text(Fmt.hijriShort(d.date)).mFont(10).foregroundStyle(Theme.text2).lineLimit(1)
                    }
                    .frame(width: 80, alignment: .leading)
                    WxGlyph(code: d.code, size: 24)
                    Text(d.prob >= 20 ? "\(Int(d.prob))%" : "").mFont(11).foregroundStyle(Theme.rainDeep).frame(width: 32)
                    Text(Fmt.t(d.tMin)).mFont(14).foregroundStyle(Theme.text2).frame(width: 32)
                    RangeBar(lo: d.tMin, hi: d.tMax, minAll: lo, maxAll: hi)
                    Text(Fmt.t(d.tMax)).mFont(14, .medium).foregroundStyle(Theme.text).frame(width: 32)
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
        let c = Zone.cal.dateComponents([.month, .day], from: Date())
        let s = MuznCore.season(month: c.month ?? 1, day: c.day ?? 1)
        return VStack(alignment: .leading, spacing: 6) {
            Text(Fmt.longDate(Date()) + " · " + Fmt.hijri(Date())).mFont(12).foregroundStyle(Theme.text2)
            HStack {
                Text("نحن في " + s.season.name).mFont(17, .semibold).foregroundStyle(Theme.text)
                Spacer()
                Chip(text: "اليوم \(s.dayIndex) من \(s.season.days)", fg: Theme.accentText, bg: Theme.accentSoft)
            }
            Text(s.season.note).mFont(13).foregroundStyle(Theme.text2)
            Text("يبدأ \(s.next.name) بعد \(s.daysToNext) يوماً · تقويم شعبي تقريبي").mFont(11).foregroundStyle(Theme.text2)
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
                        Text("ثقة التوقع").mFont(12).foregroundStyle(Theme.text2)
                        Text(MuznCore.confidenceText(a.share)).mFont(17, .semibold).foregroundStyle(Theme.text)
                        Text("\(agree) من \(runs.count) نماذج \(a.wet ? "تتوقع مطراً" : "لا تتوقع مطراً") خلال ٢٤ ساعة")
                            .mFont(12).foregroundStyle(Theme.text2)
                    }
                    Spacer()
                    Image(systemName: "chevron.left").foregroundStyle(Theme.text2)
                }
                .card()
            }
            .buttonStyle(.plain)
        }
    }


    /// 3.0: «قرار البر اليوم» from wind, rain odds, heat and dust.
    private func barrCard(_ f: Forecast) -> some View {
        let next = Array(f.futureHours.prefix(12)), e = store.extra
        let v = MuznCore.barrVerdict(prob: next.map(\.prob).max() ?? 0, gust: max(f.current.gust, next.map(\.gust).max() ?? 0),
                                     temp: max(f.current.temp, next.map(\.temp).max() ?? 0), dust: next.map { e.dust(at: $0.time) }.max() ?? 0,
                                     warningLevel: e.liveWarnings.map(\.level).max() ?? 0, wadiLevel: (e.wadis ?? []).map(\.level).max() ?? 0,
                                     storm: (e.storms ?? []).contains { $0.minutes != nil || $0.km <= 50 })
        return VStack(alignment: .leading, spacing: 6) {
            CardTitle(title: "قرار البر اليوم", trailing: "١٢ ساعة")
            // 3.5: never "fine" before the dust and warnings have arrived.
            if store.loading && e.dust.isEmpty && v.level == 0 {
                Text("نجمع بيانات الغبار والإنذارات…").mFont(15).foregroundStyle(Theme.text2)
            } else {
                Text(v.title).mFont(22, .bold).foregroundStyle([Theme.green, Theme.gold, Theme.red][v.level])
                Text(v.why).mFont(13).foregroundStyle(Theme.text2)
                if e.dust.isEmpty { Text("بيانات الغبار غير متاحة الآن.").mFont(12, .medium).foregroundStyle(Theme.gold) }
            }
            if warningsUnknown { Text("لم نتمكن من التحقق من الإنذارات الرسمية الآن.").mFont(12, .medium).foregroundStyle(Theme.gold) }
            Text("قرار إرشادي من الطقس، لا يغني عن إنذارات الأرصاد وحالة الأودية.").mFont(11).foregroundStyle(Theme.text2)
        }.card()
    }

    /// 3.0: model-confidence strip (agreement share as a bar).
    @ViewBuilder private var confidenceStrip: some View {
        let runs = (store.runs[store.selected.id] ?? []).filter(\.ok)
        if let a = MuznCore.agreement(runs.map(\.rain24)) {
            VStack(alignment: .leading, spacing: 8) {
                CardTitle(title: "شريط ثقة النماذج", trailing: MuznCore.confidenceText(a.share))
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.text2.opacity(0.18))
                        Capsule().fill(LinearGradient(colors: [Theme.cyan, Theme.gold], startPoint: .leading, endPoint: .trailing))
                            .frame(width: g.size.width * CGFloat(min(1, max(0, a.share))))
                    }
                }.frame(height: 10).environment(\.layoutDirection, .leftToRight)
                Text("\(Int((a.share * 100).rounded()))٪ اتفاق بين \(runs.count) نماذج على \(a.wet ? "المطر" : "عدم المطر") خلال ٢٤ ساعة")
                    .mFont(12).foregroundStyle(Theme.text2)
            }.card()
        }
    }

    private func footer(_ f: Forecast) -> some View {
        VStack(spacing: 6) {
            Link("الإنذارات الرسمية: المركز الوطني للأرصاد", destination: URL(string: "https://www.ncm.gov.sa/")!)
                .mFont(13, .medium).foregroundStyle(Theme.accentText)
            Text("آخر تحديث \(Fmt.ago(f.fetchedAt)) · Open-Meteo · CAMS · EUMETSAT · NCM · aviationweather.gov · GDACS")
                .mFont(11).foregroundStyle(Theme.text2)
        }
        .frame(maxWidth: .infinity).padding(.top, 4)
    }
}
