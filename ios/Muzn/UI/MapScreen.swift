import SwiftUI
import MapKit

/// One map layer: model forecasts painted from a grid (with a 72-hour timeline), or observed imagery.
enum MapLayer: String, CaseIterable, Identifiable {
    case wind, forecast, pressure, clouds, temp, totals, storms, humidity, diff, radar, satRain, cells, satellite, lightning, dust, trueColor
    var id: String { rawValue }
    var name: String {
        switch self {
        case .wind: return "الرياح"
        case .forecast: return "المطر والسحب"
        case .pressure: return "الضغط"
        case .clouds: return "طبقات السحب"
        case .temp: return "الحرارة"
        case .totals: return "مجموع المطر"
        case .storms: return "العواصف"
        case .humidity: return "الرطوبة"
        case .diff: return "فرق النماذج"
        case .radar: return "الرادار"
        case .satRain: return "مطر الأقمار"
        case .cells: return "العواصف الآن"
        case .satellite: return "الأقمار"
        case .lightning: return "البرق"
        case .dust: return "الغبار"
        case .trueColor: return "صورة حقيقية"
        }
    }
    var isForecast: Bool { ![.radar, .satRain, .cells, .satellite, .lightning, .dust, .trueColor].contains(self) }
    /// Wind streamlines are on by default for these.
    var defaultWind: Bool { self == .wind || self == .pressure }
}

struct MapScreen: View {
    @EnvironmentObject var store: Store
    @State private var layer: MapLayer = .wind
    @State private var model: MapModel = .best
    @State private var grid: WeatherGrid?
    @State private var gridB: WeatherGrid?
    @State private var diffA: MapModel = .ecmwf
    @State private var diffB: MapModel = .gfs
    @State private var diffMetric = 0
    @State private var tappedWarnings: [Warning] = []
    @AppStorage("mapWarnings") private var showWarnings = true
    @State private var hour = 0
    @State private var frames: SatLayer?
    @State private var index = 0
    @State private var playing = false
    @State private var loading = false
    @State private var failed = false
    @State private var windOn = true
    @State private var region: MKCoordinateRegion?
    @State private var recenter = 0
    @State private var reading: (CLLocationCoordinate2D, GridReading)?
    @State private var loadTask: Task<Void, Never>?
    private let timer = Timer.publish(every: 0.8, on: .main, in: .common).autoconnect()

    @State private var cache = ImageCache()

    private var image: CGImage? {
        if layer.isForecast {
            guard let g = grid else { return nil }
            let h = min(hour, max(0, g.times.count - 1))
            let k = "\(overlayKey)-\(layer.rawValue)-\(h)"
            if let hit = cache.get(k) { return hit }
            let img = paint(g, h)
            if let img { cache.put(k, img) }
            return img
        }
        return (frames?.frames[safe: index] ?? frames?.frames.last)?.image
    }

    private func paint(_ g: WeatherGrid, _ h: Int) -> CGImage? {
            switch layer {
            case .wind: return GridPainter.windImage(g, hour: h)
            case .pressure: return GridPainter.pressureImage(g, hour: h)
            case .clouds: return GridPainter.cloudLevelsImage(g, hour: h)
            case .temp: return GridPainter.tempImage(g, hour: h)
            case .totals: return GridPainter.totalImage(g, hours: max(1, h))
            case .storms: return GridPainter.capeImage(g, hour: h)
            case .humidity: return GridPainter.humidityImage(g, hour: h)
            case .diff: return gridB.flatMap { GridPainter.diffImage(g, $0, hour: h, metric: diffMetric) }
            default: return GridPainter.image(g, hour: h, clouds: true, rain: true)
            }
    }

    private var overlayRect: MKMapRect? { layer.isForecast ? grid?.mapRect : frames?.rect }
    private var overlayKey: String {
        layer.isForecast ? "grid-\(grid?.minLat ?? 0)-\(grid?.minLon ?? 0)-\(layer == .diff ? "\(diffA.rawValue)\(diffB.rawValue)\(diffMetric)" : model.rawValue)-\(grid?.times.first?.timeIntervalSince1970 ?? 0)"
                         : "sat-\(frames?.loadedAt.timeIntervalSince1970 ?? 0)"
    }
    private var storms: [StormCell] {
        guard layer == .forecast || layer == .storms, let g = grid else { return [] }
        return g.stormCells(hour: min(hour, max(0, g.times.count - 1)))
    }

    var body: some View {
        ZStack(alignment: .top) {
            WeatherMap(center: CLLocationCoordinate2D(latitude: store.selected.lat, longitude: store.selected.lon),
                       recenter: recenter, rect: overlayRect, key: overlayKey + "-\(layer.rawValue)", image: image,
                       windGrid: layer.isForecast && windOn ? grid : nil, windHour: hour, storms: storms, warnings: showWarnings ? store.allWarnings : [],
                       darkBase: [.forecast, .clouds, .satellite, .trueColor].contains(layer),
                       trueColorDay: layer == .trueColor ? GIBS.latestDay() : nil,
                       onRegion: { r in
                           region = r
                           if needsLoad(r) { scheduleLoad() }
                       },
                       onTap: { c in
                           tappedWarnings = showWarnings ? store.allWarnings.filter { $0.covers(lat: c.latitude, lon: c.longitude) } : []
                           guard layer.isForecast, layer != .diff, let g = grid, let r = g.reading(at: c, hour: min(hour, g.times.count - 1)) else { reading = nil; return }
                           reading = (c, r)
                       })
            .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 10) {
                chips
                HStack {
                    if layer == .diff { diffMenu } else if layer.isForecast { modelMenu }
                    Spacer()
                    if layer.isForecast {
                        roundButton(windOn ? "wind" : "wind.circle", label: windOn ? "إخفاء حركة الرياح" : "إظهار حركة الرياح", on: windOn) { windOn.toggle() }
                    }
                    roundButton("exclamationmark.triangle", label: showWarnings ? "إخفاء حدود الإنذارات" : "إظهار حدود الإنذارات", on: showWarnings) { showWarnings.toggle(); tappedWarnings = [] }
                    roundButton("megaphone.fill", label: "بلاغ ميداني", on: showReportSheet) { showReportSheet.toggle() }
                    roundButton("location", label: "مكاني", on: false) { recenter += 1 }
                }
                .padding(.horizontal, 16)
            }
            .padding(.top, 8)

            VStack { Spacer(); sheet }
        }
        .onReceive(timer) { _ in
            guard playing else { return }
            if layer.isForecast, let g = grid, g.times.count > 1 { hour = hour >= min(g.times.count - 1, 72) ? 0 : hour + (layer == .totals ? 3 : 1) }
            else if let f = frames, f.frames.count > 1 { index = index >= f.frames.count - 1 ? 0 : index + 1 }
        }
        .onChange(of: model) { _, _ in if layer != .diff { grid = nil; scheduleLoad(now: true) } }
        .onChange(of: diffA) { _, _ in if layer == .diff { grid = nil; gridB = nil; scheduleLoad(now: true) } }
        .onChange(of: diffB) { _, _ in if layer == .diff { grid = nil; gridB = nil; scheduleLoad(now: true) } }
        .onDisappear { playing = false }
        .sheet(isPresented: $showReportSheet) {
            NavigationStack {
                Form {
                    Section("نوع البلاغ الميداني") {
                        Picker("الحالة", selection: $reportKind) {
                            ForEach(FieldReport.Kind.allCases, id: \.self) { k in
                                Label(k.rawValue, systemImage: k.icon).tag(k)
                            }
                        }
                        .pickerStyle(.inline)
                        TextField("وصف مختصر (مثل: جريان متوسط لوادي حنيفة)", text: $reportNote)
                    }
                    Section {
                        Button("نشر البلاغ في موقعي الحالي") {
                            fieldStore.addReport(kind: reportKind, note: reportNote.isEmpty ? reportKind.rawValue : reportNote, lat: store.selected.lat, lon: store.selected.lon)
                            reportNote = ""
                            showReportSheet = false
                        }
                        .fontWeight(.semibold)
                    }
                    if !fieldStore.reports.isEmpty {
                        Section("البلاغات النشطة القريبة (آخر ساعتين)") {
                            ForEach(fieldStore.reports) { rep in
                                HStack {
                                    Image(systemName: rep.kind.icon).foregroundStyle(Theme.orange)
                                    VStack(alignment: .leading) {
                                        Text(rep.kind.rawValue).font(.system(size: 14, weight: .semibold))
                                        Text(rep.note + " · " + Fmt.ago(rep.createdAt)).font(.system(size: 11)).foregroundStyle(Theme.text2)
                                    }
                                    Spacer()
                                    Button("تأكيد (\(rep.confirmations))") { fieldStore.confirmReport(rep.id) }
                                        .buttonStyle(.bordered).controlSize(.small)
                                }
                            }
                        }
                    }
                }
                .navigationTitle("بلاغ ميداني")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { showReportSheet = false } } }
            }
            .presentationDetents([.medium, .large])
        }
    }

    // MARK: Controls

    private var chips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(MapLayer.allCases) { l in
                    Button { select(l) } label: {
                        Text(l.name).font(.system(size: 13, weight: .medium))
                            .padding(.horizontal, 14).frame(height: 36)
                            .foregroundStyle(layer == l ? .white : Theme.text)
                            .background(layer == l ? (l.isForecast ? Theme.accent : Theme.hero) : Theme.card, in: Capsule())
                            .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(layer == l ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
    }

    private var modelMenu: some View {
        Menu {
            Picker("النموذج", selection: $model) { ForEach(MapModel.allCases) { Text($0.name).tag($0) } }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "cpu").font(.system(size: 13))
                Text("النموذج: " + model.name).font(.system(size: 13, weight: .medium))
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
            }
            .padding(.horizontal, 12).frame(height: 36)
            .foregroundStyle(Theme.text).background(Theme.card, in: Capsule())
            .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
        }
    }

    /// Two models to compare on the map (the difference between them is painted).
    private var diffMenu: some View {
        HStack(spacing: 6) {
            diffPicker("أ", $diffA)
            Text("−").font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.text)
            diffPicker("ب", $diffB)
        }
        .padding(.horizontal, 10).frame(height: 36)
        .background(Theme.card, in: Capsule()).shadow(color: .black.opacity(0.08), radius: 4, y: 2)
    }

    private func diffPicker(_ label: String, _ sel: Binding<MapModel>) -> some View {
        Menu {
            Picker("النموذج", selection: sel) { ForEach(MapModel.allCases.filter { $0 != .best }) { Text($0.name).tag($0) } }
        } label: {
            Text(label + ": " + sel.wrappedValue.name).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.text)
        }
    }

    private func roundButton(_ icon: String, label: String, on: Bool, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            Image(systemName: icon).font(.system(size: 17, weight: .medium)).frame(width: 46, height: 46)
                .background(on ? Theme.accent : Theme.card, in: RoundedRectangle(cornerRadius: 16))
                .foregroundStyle(on ? .white : Theme.text)
                .shadow(color: .black.opacity(0.1), radius: 6, y: 3)
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }

    private func select(_ l: MapLayer) {
        let wasForecast = layer.isForecast
        if (l == .diff) != (layer == .diff) { grid = nil; gridB = nil }
        layer = l
        reading = nil
        tappedWarnings = []
        windOn = l == .diff ? false : l.isForecast ? (l.defaultWind || windOn && wasForecast) : false
        if l == .totals { hour = max(hour, 24) }
        if l.isForecast {
            if grid == nil { scheduleLoad(now: true) }
        } else {
            frames = nil
            scheduleLoad(now: true)
        }
    }

    // MARK: Bottom sheet

    private var sheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Capsule().fill(Theme.line).frame(width: 40, height: 4).frame(maxWidth: .infinity)
            if !tappedWarnings.isEmpty { warningCard }
            if let r = reading { readingCard(r.1) }
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                    Text(subtitle).font(.system(size: 12)).foregroundStyle(Theme.text2)
                }
                Spacer()
                if loading { ProgressView() }
                Button { playing.toggle() } label: {
                    Image(systemName: playing ? "pause.fill" : "play.fill").font(.system(size: 16)).frame(width: 46, height: 46)
                        .foregroundStyle(.white).background(Theme.hero, in: Circle())
                }
                .buttonStyle(.plain).disabled(!canPlay)
                .accessibilityLabel(playing ? "إيقاف" : "تشغيل")
            }
            if layer == .diff { Segmented(items: ["الحرارة", "المطر ٢٤ ساعة", "الرياح"], selection: $diffMetric) }
            slider
            legend
        }
        .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 92)
        .background(Theme.card, in: UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28))
        .shadow(color: .black.opacity(0.08), radius: 12, y: -4)
    }

    private var canPlay: Bool { layer.isForecast ? (grid?.times.count ?? 0) > 1 : (frames?.frames.count ?? 0) > 1 }

    @ViewBuilder private var slider: some View {
        if layer.isForecast, let g = grid, g.times.count > 1 {
            Slider(value: Binding(get: { Double(hour) }, set: {
                let next = Int($0.rounded())
                if next != hour { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                hour = next; playing = false; reading = nil
            }), in: 0...Double(min(72, g.times.count - 1)), step: 1)
                .tint(Theme.accent).environment(\.layoutDirection, .leftToRight)
        } else if let f = frames, f.frames.count > 1 {
            Slider(value: Binding(get: { Double(index) }, set: {
                let next = Int($0.rounded())
                if next != index { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                index = next; playing = false
            }), in: 0...Double(f.frames.count - 1), step: 1)
                .tint(Theme.accent).environment(\.layoutDirection, .leftToRight)
        }
    }

    private var title: String {
        switch layer {
        case .radar: return "الرادار · آخر ساعتين"
        case .satellite: return "السحب بالأشعة تحت الحمراء"
        case .satRain: return "المطر من الأقمار الصناعية (H63)"
        case .cells: return "خلايا العواصف الرعدية الآن (RDT)"
        case .lightning: return "البرق حسب عمره"
        case .dust: return "الغبار من القمر الصناعي"
        case .trueColor: return "صورة الأقمار بالألوان الحقيقية"
        case .totals: return "مجموع المطر من الآن · \(model.name)"
        case .diff: return "فرق النماذج · \(diffA.name) − \(diffB.name)"
        default: return layer.name + " · " + model.name
        }
    }

    private var subtitle: String {
        if failed { return "تعذّر جلب البيانات. حرّك الخريطة لإعادة المحاولة." }
        if layer == .trueColor { return "مرور ظهر \(GIBS.latestDay()) · NASA GIBS (VIIRS)" }
        if layer.isForecast {
            guard let g = grid, let t = g.times[safe: min(hour, g.times.count - 1)] else { return loading ? "جارٍ تحميل توقع النموذج…" : "" }
            let rel = hour == 0 ? "الآن" : "بعد \(hour) ساعة"
            return layer == .totals ? "حتى \(Fmt.weekday(t)) \(Fmt.hour(t)) (\(hour) ساعة)" : "\(rel) · \(Fmt.weekday(t)) \(Fmt.hour(t)) · المس أي نقطة"
        }
        guard let f = frames, let fr = f.frames[safe: index] ?? f.frames.last else { return loading ? "جارٍ التحميل…" : "لا توجد صور لهذه المنطقة الآن" }
        return Fmt.clock(fr.time) + " · " + (layer == .radar ? "RainViewer" : "EUMETSAT")
    }

    private func readingCard(_ r: GridReading) -> some View {
        HStack(spacing: 8) {
            cell("الحرارة", Fmt.t(r.temp))
            cell("الرياح", "\(Int(r.wind.rounded())) كم/س", Fmt.dir(r.windDir))
            cell("المطر", String(format: "%.1f مم", r.rain), "سحب \(Int(r.cloud))%")
            cell("الضغط", "\(Int(r.pressure.rounded()))", "هـ.ب")
            Button { reading = nil } label: { Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.text2) }
                .buttonStyle(.plain).accessibilityLabel("إغلاق")
        }
    }

    /// Text of the warnings covering the touched point.
    private var warningCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(tappedWarnings.prefix(3)) { w in
                VStack(alignment: .leading, spacing: 3) {
                    Text("إنذار \(w.levelName): \(w.event)").font(.system(size: 14, weight: .semibold)).foregroundStyle(w.color)
                    if !w.detail.isEmpty { Text(w.detail).font(.system(size: 12)).foregroundStyle(Theme.text).lineLimit(5) }
                    Text(w.area).font(.system(size: 11)).foregroundStyle(Theme.text2).lineLimit(2)
                    Text("من \(Fmt.weekday(w.onset)) \(Fmt.clock(w.onset)) إلى \(Fmt.weekday(w.expires)) \(Fmt.clock(w.expires)) · المركز الوطني للأرصاد")
                        .font(.system(size: 10)).foregroundStyle(Theme.text2)
                }
            }
            Button("إغلاق") { tappedWarnings = [] }.font(.system(size: 12)).foregroundStyle(Theme.accentText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12).background(Theme.card2, in: RoundedRectangle(cornerRadius: 14))
    }

    private func cell(_ k: String, _ v: String, _ sub: String = "") -> some View {
        VStack(spacing: 2) {
            Text(k).font(.system(size: 10)).foregroundStyle(Theme.text2)
            Text(v).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.7)
            if !sub.isEmpty { Text(sub).font(.system(size: 10)).foregroundStyle(Theme.text2).lineLimit(1) }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 6).background(Theme.card2, in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder private var legend: some View {
        switch layer {
        case .wind:
            gradient([0xAAC8FF, 0x6EBEEB, 0x50C896, 0xFAD73C, 0xFF8A1F, 0xE6283C], "هادئة ← ٦٠ كم/س")
        case .forecast:
            gradient([0x2F7BFF, 0x2ED47A, 0xFFC21A, 0xFF8A1F, 0xFF3B4E], "مطر خفيف ← غزير · الأبيض سحب · ⚡ عواصف")
        case .pressure:
            Text("خطوط تساوي الضغط كل ٢ هـ.ب · الأزرق منخفض · البرتقالي مرتفع").font(.system(size: 11)).foregroundStyle(Theme.text2)
        case .clouds:
            Text("أبيض: منخفضة · أزرق: متوسطة · بنفسجي: عالية").font(.system(size: 11)).foregroundStyle(Theme.text2)
        case .temp:
            gradient([0x786EDC, 0x3C6EFF, 0x28C8E6, 0x3CD278, 0xFADC3C, 0xFF9628, 0xF03C32, 0xAA145A], "−٥° ← ٤٤°")
        case .totals:
            gradient([0x8CC8FF, 0x2F7BFF, 0x2ED47A, 0xFFD628, 0xFF8A1F, 0xFF3B4E, 0xAA3CDC], "٠٫٥ ← ١٠٠ مم")
        case .storms:
            gradient([0xFFF078, 0xFFC828, 0xFF781E, 0xE6283C, 0xBE28C8], "CAPE: أين قد تتشكل العواصف")
        case .humidity:
            gradient([0xC8823C, 0xE6BE6E, 0xC8DCA0, 0x5AC8C8, 0x2878E6, 0x2832AA], "جاف ← رطب")
        case .diff:
            VStack(alignment: .leading, spacing: 4) {
                gradient([0x326EF0, 0xDDDDDD, 0xE6463C], "أزرق: \(diffA.name) أقل من \(diffB.name) ← أحمر: أعلى")
                Text("الشفاف: النموذجان متقاربان. الفرق الكامل: \(Int(GridPainter.diffScale(diffMetric))) " + ["°", "مم", "كم/س"][diffMetric] + " أو أكثر.")
                    .font(.system(size: 11)).foregroundStyle(Theme.text2)
            }
        case .radar:
            Text("تغطية الرادار جزئية فوق المملكة: المنطقة الفارغة لا تعني بالضرورة عدم وجود مطر.").font(.system(size: 11)).foregroundStyle(Theme.text2)
        case .lightning:
            HStack(spacing: 14) { dot(0xFFE27A, "أقل من ١٠ د"); dot(0xFF8A1F, "حتى ٣٠ د"); dot(0x8A6A52, "حتى ٩٠ د") }
        case .dust:
            Text("الوردي والأرجواني: غبار. الأزرق: سحب عالية باردة.").font(.system(size: 11)).foregroundStyle(Theme.text2)
        case .satellite:
            Text("الأبيض: سحب. الأبيض المزرق: قمم عواصف باردة.").font(.system(size: 11)).foregroundStyle(Theme.text2)
        case .trueColor:
            Text("صورة يومية من القمر NOAA-20 قرابة الظهر: السحب بيضاء والغبار بنيّ ضبابي. ليست حيّة.").font(.system(size: 11)).foregroundStyle(Theme.text2)
        case .satRain:
            Text("تقدير المطر من القمر الصناعي: يغطي ما لا يراه الرادار. أزرق خفيف ← أحمر غزير.").font(.system(size: 11)).foregroundStyle(Theme.text2)
        case .cells:
            Text("كل شكل خلية رعدية رصدها القمر الصناعي، والسهم اتجاه حركتها.").font(.system(size: 11)).foregroundStyle(Theme.text2)
        }
    }

    private func gradient(_ hexes: [UInt32], _ label: String) -> some View {
        HStack(spacing: 8) {
            LinearGradient(colors: hexes.map(Theme.fixed), startPoint: .leading, endPoint: .trailing)
                .frame(height: 8).clipShape(Capsule()).environment(\.layoutDirection, .leftToRight)
            Text(label).font(.system(size: 11)).foregroundStyle(Theme.text2).lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    private func dot(_ c: UInt32, _ t: String) -> some View {
        HStack(spacing: 4) { Circle().fill(Theme.fixed(c)).frame(width: 9, height: 9); Text(t).font(.system(size: 11)).foregroundStyle(Theme.text2) }
    }

    // MARK: Loading

    /// Reload when the view leaves the loaded area, or zooms in far enough that the image would look soft.
    private func needsLoad(_ r: MKCoordinateRegion) -> Bool {
        if layer == .trueColor { return false }
        if layer.isForecast {
            guard let g = grid else { return true }
            return !g.covers(r)
        }
        guard let f = frames else { return true }
        let tooSoft = f.rect.size.width > MKMapRect(region: r).size.width * 3
        return !f.covers(r) || tooSoft
    }

    private func scheduleLoad(now: Bool = false) {
        loadTask?.cancel()
        let l = layer, m = model
        loadTask = Task {
            if !now { try? await Task.sleep(nanoseconds: 700_000_000) }
            guard !Task.isCancelled else { return }
            let r = region ?? MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: store.selected.lat, longitude: store.selected.lon),
                                                 span: MKCoordinateSpan(latitudeDelta: 9, longitudeDelta: 9))
            loading = true; failed = false
            if l == .diff {
                let a = diffA, b = diffB
                async let ga = try? GridService.load(region: r, model: a)
                async let gb = try? GridService.load(region: r, model: b)
                let (x, y) = await (ga, gb)
                guard !Task.isCancelled, l == layer, a == diffA, b == diffB else { return }
                loading = false
                if let x, let y { grid = x; gridB = y; hour = min(hour, max(0, x.times.count - 1)) } else { failed = true }
                return
            }
            if l.isForecast {
                let g = try? await GridService.load(region: r, model: m)
                guard !Task.isCancelled, m == model else { return }
                loading = false
                if let g { grid = g; hour = min(hour, max(0, g.times.count - 1)) } else { failed = true }
                return
            }
            if l == .trueColor { loading = false; frames = nil; return }
            let got: SatLayer?
            switch l {
            case .radar: got = await RadarService.load(region: r)
            case .satellite: got = await SatelliteService.load(region: r, product: .clouds, frames: 8)
            case .lightning: got = await SatelliteService.load(region: r, product: .lightning, frames: 10)
            case .satRain: got = await SatelliteService.load(region: r, product: .rain, frames: 6)
            case .cells: got = await SatelliteService.load(region: r, product: .rdt, frames: 6)
            default: got = await SatelliteService.load(region: r, product: .dust, frames: 6)
            }
            guard !Task.isCancelled, l == layer else { return }
            loading = false
            frames = got
            failed = got == nil
            index = max(0, (got?.frames.count ?? 1) - 1)
        }
    }
}

extension MKMapRect {
    init(region r: MKCoordinateRegion) {
        let a = MKMapPoint(CLLocationCoordinate2D(latitude: r.center.latitude + r.span.latitudeDelta / 2, longitude: r.center.longitude - r.span.longitudeDelta / 2))
        let b = MKMapPoint(CLLocationCoordinate2D(latitude: r.center.latitude - r.span.latitudeDelta / 2, longitude: r.center.longitude + r.span.longitudeDelta / 2))
        self.init(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
    }
}

/// Painted forecast images, newest 80 kept (so playing the timeline does not repaint).
final class ImageCache {
    private var items: [String: CGImage] = [:]
    private var order: [String] = []
    func get(_ k: String) -> CGImage? { items[k] }
    func put(_ k: String, _ v: CGImage) {
        if items[k] == nil { order.append(k) }
        items[k] = v
        while order.count > 80 { items[order.removeFirst()] = nil }
    }
}

/// One image covering a lat/lon box; the renderer crossfades between images.
final class FrameOverlay: NSObject, MKOverlay {
    let boundingMapRect: MKMapRect
    let coordinate: CLLocationCoordinate2D
    init(rect: MKMapRect) { boundingMapRect = rect; coordinate = rect.origin.coordinate }
}

final class FrameRenderer: MKOverlayRenderer {
    var image: CGImage?
    var previous: CGImage?
    var mix: CGFloat = 1

    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in ctx: CGContext) {
        let r = rect(for: overlay.boundingMapRect)
        ctx.saveGState()
        ctx.translateBy(x: r.minX, y: r.maxY)
        ctx.scaleBy(x: 1, y: -1)
        let box = CGRect(origin: .zero, size: r.size)
        ctx.interpolationQuality = .high
        if let p = previous, mix < 1 { ctx.setAlpha(1 - mix); ctx.draw(p, in: box) }
        if let i = image { ctx.setAlpha(mix); ctx.draw(i, in: box) }
        ctx.restoreGState()
    }
}

final class WarningPolygon: MKPolygon { var level = 1 }

/// The outer outline of neighbouring areas that share one warning (shared borders are removed).
final class WarningOutline: MKMultiPolyline { var level = 1 }

final class StormAnnotation: NSObject, MKAnnotation {
    let coordinate: CLLocationCoordinate2D
    let title: String?
    let level: Int
    init(_ c: StormCell) {
        coordinate = c.coordinate
        level = c.level
        let toward = Fmt.dir((c.fromDeg + 180).truncatingRemainder(dividingBy: 360))
        title = (c.level >= 3 ? "عاصفة قوية" : "عاصفة رعدية") + (c.speed >= 5 ? " · تتحرك \(toward == "شمالية" ? "شمالاً" : "نحو \(toward)") \(Int(c.speed.rounded())) كم/س" : "")
    }
}

struct WeatherMap: UIViewRepresentable {
    let center: CLLocationCoordinate2D
    let recenter: Int
    let rect: MKMapRect?
    let key: String
    let image: CGImage?
    let windGrid: WeatherGrid?
    let windHour: Int
    let storms: [StormCell]
    var warnings: [Warning] = []
    /// White clouds need a dark base map to be seen.
    var darkBase = false
    /// 1.4: NASA GIBS true-colour picture of this day (yyyy-MM-dd), or none.
    var trueColorDay: String? = nil
    let onRegion: (MKCoordinateRegion) -> Void
    let onTap: (CLLocationCoordinate2D) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> MKMapView {
        let m = MKMapView()
        m.delegate = context.coordinator
        m.preferredConfiguration = MKStandardMapConfiguration(emphasisStyle: .muted)
        m.pointOfInterestFilter = .excludingAll
        m.showsUserLocation = true
        m.isRotateEnabled = false
        m.setRegion(MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: 9, longitudeDelta: 9)), animated: false)
        let wind = WindFlowView(frame: m.bounds)
        wind.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        wind.map = m
        m.addSubview(wind)
        context.coordinator.wind = wind
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:)))
        m.addGestureRecognizer(tap)
        return m
    }

    func updateUIView(_ m: MKMapView, context: Context) {
        let c = context.coordinator
        c.parent = self
        let style: UIUserInterfaceStyle = darkBase ? .dark : .unspecified
        if m.overrideUserInterfaceStyle != style { m.overrideUserInterfaceStyle = style }
        if c.lastRecenter != recenter || c.lastCenter.map({ abs($0.latitude - center.latitude) + abs($0.longitude - center.longitude) > 0.01 }) ?? false {
            c.lastRecenter = recenter; c.lastCenter = center
            m.setRegion(MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: 9, longitudeDelta: 9)), animated: true)
        }
        if c.lastCenter == nil { c.lastCenter = center }

        // Image overlay
        if let rect, image != nil {
            if c.stamp != key {
                if let o = c.overlay { m.removeOverlay(o) }
                let o = FrameOverlay(rect: rect)
                c.overlay = o; c.renderer = nil; c.stamp = key; c.shownImage = nil
                m.addOverlay(o, level: .aboveRoads)
            }
            if c.shownImage !== image {
                c.show(image, fade: c.shownImage != nil)
                c.shownImage = image
            }
        } else if let o = c.overlay {
            m.removeOverlay(o); c.overlay = nil; c.renderer = nil; c.stamp = nil; c.shownImage = nil
        }

        // True-colour satellite picture (NASA GIBS)
        if c.tilesDay != trueColorDay {
            if let t = c.tiles { m.removeOverlay(t); c.tiles = nil }
            if let d = trueColorDay {
                let t = MKTileOverlay(urlTemplate: GIBS.template(day: d))
                t.maximumZ = 9; t.canReplaceMapContent = false
                c.tiles = t
                m.addOverlay(t, level: .aboveRoads)
            }
            c.tilesDay = trueColorDay
        }

        // Wind
        if let g = windGrid {
            c.wind?.setField(g, hour: min(windHour, max(0, g.wind.count - 1)))
            c.wind?.isHidden = false
            c.wind?.setRunning(true)
        } else {
            c.wind?.setRunning(false)
            c.wind?.isHidden = true
        }

        // Official warning areas
        let wk = warnings.map(\.id).joined(separator: ",")
        if wk != c.warnKey {
            c.warnKey = wk
            m.removeOverlays(m.overlays.filter { $0 is WarningPolygon || $0 is WarningOutline })
            // Same event and level: one outline around all the neighbouring areas.
            var groups: [String: (level: Int, polys: [[(lat: Double, lon: Double)]])] = [:]
            for w in warnings {
                for p in w.polygons where p.count >= 6 {
                    let pts = stride(from: 0, to: p.count - 1, by: 2).map { CLLocationCoordinate2D(latitude: p[$0], longitude: p[$0 + 1]) }
                    let poly = WarningPolygon(coordinates: pts, count: pts.count)
                    poly.level = w.level
                    poly.title = "إنذار \(w.levelName): \(w.event)"
                    m.addOverlay(poly, level: .aboveLabels)
                    let k = "\(w.level)|\(w.event)"
                    groups[k, default: (w.level, [])].polys.append(stride(from: 0, to: p.count - 1, by: 2).map { (lat: p[$0], lon: p[$0 + 1]) })
                }
            }
            for (_, g) in groups {
                let lines = MuznCore.boundaryEdges(g.polys).compactMap { e -> MKPolyline? in
                    guard e.count == 2 else { return nil }
                    var cs = e.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
                    return MKPolyline(coordinates: &cs, count: 2)
                }
                guard !lines.isEmpty else { continue }
                let o = WarningOutline(lines)
                o.level = g.level
                m.addOverlay(o, level: .aboveLabels)
            }
        }

        // Storm cells
        let sk = storms.map { "\($0.coordinate.latitude),\($0.coordinate.longitude),\($0.level)" }.joined(separator: ";")
        if sk != c.stormKey {
            c.stormKey = sk
            m.removeAnnotations(m.annotations.filter { $0 is StormAnnotation })
            m.addAnnotations(storms.map(StormAnnotation.init))
        }
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var parent: WeatherMap
        var overlay: FrameOverlay?
        var renderer: FrameRenderer?
        var pending: CGImage?
        var stamp: String?
        var shownImage: CGImage?
        var stormKey = ""
        var warnKey = ""
        var tiles: MKTileOverlay?
        var tilesDay: String?
        var lastRecenter = 0
        var lastCenter: CLLocationCoordinate2D?
        weak var wind: WindFlowView?
        private var fade: Timer?

        init(_ p: WeatherMap) { parent = p }

        func show(_ img: CGImage?, fade animated: Bool) {
            pending = img
            guard let r = renderer else { return }
            fade?.invalidate()
            r.previous = animated ? r.image : nil
            r.image = img
            r.mix = animated ? 0 : 1
            r.setNeedsDisplay()
            guard animated else { return }
            fade = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { [weak r] t in
                guard let r else { t.invalidate(); return }
                r.mix = min(1, r.mix + 0.2)
                r.setNeedsDisplay()
                if r.mix >= 1 { r.previous = nil; t.invalidate() }
            }
        }

        @objc func tapped(_ g: UITapGestureRecognizer) {
            guard let m = g.view as? MKMapView else { return }
            parent.onTap(m.convert(g.location(in: m), toCoordinateFrom: m))
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let t = overlay as? MKTileOverlay { return MKTileOverlayRenderer(tileOverlay: t) }
            if let w = overlay as? WarningPolygon {
                let r = MKPolygonRenderer(polygon: w)
                let c = UIColor(hex: w.level >= 3 ? 0xE5484D : w.level == 2 ? 0xF08A1F : 0xE8B500)
                r.strokeColor = nil; r.fillColor = c.withAlphaComponent(0.14); r.lineWidth = 0
                return r
            }
            if let o = overlay as? WarningOutline {
                let r = MKMultiPolylineRenderer(multiPolyline: o)
                r.strokeColor = UIColor(hex: o.level >= 3 ? 0xE5484D : o.level == 2 ? 0xF08A1F : 0xE8B500)
                r.lineWidth = 2; r.lineCap = .round; r.lineJoin = .round
                return r
            }
            guard let o = overlay as? FrameOverlay else { return MKOverlayRenderer(overlay: overlay) }
            let r = FrameRenderer(overlay: o)
            r.image = pending
            renderer = r
            return r
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard let s = annotation as? StormAnnotation else { return nil }
            let v = mapView.dequeueReusableAnnotationView(withIdentifier: "storm") as? MKMarkerAnnotationView
                ?? MKMarkerAnnotationView(annotation: s, reuseIdentifier: "storm")
            v.annotation = s
            v.glyphImage = UIImage(systemName: "cloud.bolt.fill")
            v.markerTintColor = s.level >= 3 ? UIColor(hex: 0xE5484D) : UIColor(hex: 0xF08A1F)
            v.canShowCallout = true
            v.displayPriority = .required
            return v
        }

        func mapView(_ mapView: MKMapView, regionWillChangeAnimated animated: Bool) { wind?.reset() }

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            wind?.reset()
            parent.onRegion(mapView.region)
        }
    }
}

/// NASA GIBS true-colour tiles (VIIRS on NOAA-20), no key needed (Muzn 1.4).
enum GIBS {
    static func template(day: String) -> String {
        "https://gibs.earthdata.nasa.gov/wmts/epsg3857/best/VIIRS_NOAA20_CorrectedReflectance_TrueColor/default/\(day)/GoogleMapsCompatible_Level9/{z}/{y}/{x}.jpg"
    }

    /// The midday pass over Arabia is ready by about 14:00 UTC; before that, yesterday's picture.
    static func latestDay(_ now: Date = Date()) -> String {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let d = cal.component(.hour, from: now) < 14 ? cal.date(byAdding: .day, value: -1, to: now)! : now
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 2026, c.month ?? 1, c.day ?? 1)
    }
}
