import SwiftUI
import Charts

/// "النماذج": the global models side by side, a blend weighted by who has been right here, confidence for ten days,
/// the ensemble's chances, and a ranking by temperature, rain and wind.
struct ModelsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var metric: ModelMetric = .rain
    @State private var rankMode = 0
    @State private var scores = ModelScores()
    @State private var revisions: (rain: [Double], tmax: [Double])?
    @State private var daily: ModelDaily?
    @State private var ens: [EnsDay] = []
    @State private var metas: [String: ModelMeta] = [:]
    @State private var open: String?
    @State private var loadingScores = true

    private var runs: [ModelRun] { (store.runs[store.selected.id] ?? []).filter(\.ok) }
    private var missing: [(id: String, name: String, org: String)] {
        ModelsService.catalog.filter { m in !runs.contains(where: { $0.id == m.id }) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    agreementCard
                    blendCard
                    chartCard
                    heatmapCard
                    confidenceCard
                    ensembleCard
                    revisionCard
                    rankCard
                    missingCard
                    Text("البيانات من Open-Meteo. الاحتمالات من ٨ مجموعات سيناريوهات. المطر متفرق ولا يصلح أن يُقاس بمحطة واحدة، فترتيبه تقريبي.")
                        .font(.system(size: 11)).foregroundStyle(Theme.text2)
                }
                .padding(16)
            }
            .background(Theme.bg)
            .navigationTitle("النماذج")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("تم") { dismiss() } } }
            .task(id: store.selected.id) {
                let p = store.selected
                let station = store.extra.observation?.id
                async let s = ModelsService.scores(lat: p.lat, lon: p.lon, station: station)
                async let r = ModelsService.revisions(lat: p.lat, lon: p.lon)
                async let d = ModelsService.daily(lat: p.lat, lon: p.lon)
                async let e = ModelsService.ensemble(lat: p.lat, lon: p.lon)
                revisions = await r
                daily = await d
                ens = await e
                scores = await s
                loadingScores = false
                for m in missing { if let x = await ModelsService.meta(modelID: m.id) { metas[m.id] = x } }
            }
        }
    }

    // MARK: Agreement and blend

    @ViewBuilder private var agreementCard: some View {
        if let a = MuznCore.agreement(runs.map(\.rain24)) {
            let wetCount = runs.filter { $0.rain24 >= 0.5 }.count
            let maxRain = runs.map(\.rain24).max() ?? 0
            let temps = runs.compactMap { $0.v("temp").prefix(24).compactMap { $0 }.max() }
            let spread = (temps.max() ?? 0) - (temps.min() ?? 0)
            let summary = MuznCore.consensusSummary(wetCount: wetCount, totalModels: runs.count, maxRainMm: maxRain, tempSpread: spread)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.cyan)
                        Text("خلاصة توافق النماذج").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.cyan)
                    }
                    Spacer()
                    Text("ثقة " + MuznCore.confidenceText(a.share))
                        .font(.system(size: 11, weight: .bold))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(.white.opacity(0.14), in: Capsule())
                        .foregroundStyle(.white)
                }
                Text(summary)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.15))
                        Capsule().fill(a.share >= 0.75 ? Theme.green : Theme.amber)
                            .frame(width: max(12, g.size.width * CGFloat(a.share)))
                    }
                }
                .frame(height: 6)
                .environment(\.layoutDirection, .leftToRight)
            }
            .padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.heroClear, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(.white.opacity(0.14), lineWidth: 1))
        } else {
            ProgressView().padding(40)
        }
    }

    private func errors(for m: ModelMetric) -> [String: Double] {
        switch m {
        case .rain: return scores.rain
        case .wind, .gust: return scores.wind
        default: return scores.temp
        }
    }

    private func weights(_ m: ModelMetric) -> [Double] {
        let e = errors(for: m)
        return MuznCore.modelWeights(runs.map { e[$0.id] })
    }

    private func blended(_ m: ModelMetric) -> [Double?] {
        MuznCore.blend(runs.map { $0.v(m.key) }, weights: weights(m))
    }

    @ViewBuilder private var blendCard: some View {
        let t = blended(.temp).prefix(24).compactMap { $0 }
        let r = blended(.rain).prefix(24).compactMap { $0 }
        let g = blended(.gust).prefix(24).compactMap { $0 }
        if let hi = t.max(), let lo = t.min() {
            VStack(alignment: .leading, spacing: 8) {
                CardTitle(title: "توقع مُزن المدمج", trailing: "٢٤ ساعة")
                HStack(spacing: 8) {
                    stat("العظمى", Fmt.t(hi))
                    stat("الصغرى", Fmt.t(lo))
                    stat("المطر", String(format: "%.1f مم", r.reduce(0, +)))
                    stat("أقوى هبّة", g.isEmpty ? "—" : "\(Int((g.max() ?? 0).rounded())) كم/س")
                }
                Text(scores.temp.isEmpty ? "أوزان متساوية لأن سجل الدقة غير متاح الآن."
                     : "كل نموذج يُحسب بوزن يتبع دقته في موقعك" + (bestName.map { "؛ الأدق الآن: " + $0 } ?? "") + ".")
                    .font(.system(size: 11)).foregroundStyle(Theme.text2)
            }
            .card(padding: 16)
        }
    }

    private var bestName: String? {
        let order = ranking(mode: 0)
        return order.first(where: { $0.key != nil })?.run.name
    }

    private func stat(_ k: String, _ v: String) -> some View {
        VStack(spacing: 2) {
            Text(v).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
            Text(k).font(.system(size: 10)).foregroundStyle(Theme.text2)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8).background(Theme.card2, in: RoundedRectangle(cornerRadius: 10))
    }

    // MARK: Chart

    private struct Band: Identifiable { let id: Date; let t: Date; let lo: Double; let mid: Double; let hi: Double; let ec: Double?; let blend: Double? }

    private var tint: Color {
        switch metric {
        case .rain: return Theme.rain
        case .temp: return Theme.amber
        case .wind, .gust: return Theme.cyan
        default: return Theme.accent
        }
    }

    /// Lowest, median and highest model, the blend, and ECMWF for each hour.
    private var band: [Band] {
        guard let first = runs.first else { return [] }
        let key = metric.key
        let ec = runs.first { $0.id == "ecmwf_ifs" }?.v(key)
        let bl = blended(metric)
        return first.times.indices.compactMap { i in
            let vals = runs.compactMap { $0.v(key)[safe: i] ?? nil }
            guard vals.count >= 3 else { return nil }
            return Band(id: first.times[i], t: first.times[i], lo: vals.min() ?? 0, mid: MuznCore.quantile(vals, 0.5), hi: vals.max() ?? 0,
                        ec: ec?[safe: i] ?? nil, blend: bl[safe: i] ?? nil)
        }
    }

    private var summary: String {
        let b = band
        guard !b.isEmpty else { return "" }
        switch metric {
        case .rain:
            let wetHours = b.filter { $0.mid >= 0.1 }.count
            let peak = b.max { $0.hi < $1.hi }
            if wetHours == 0, let p = peak, p.hi >= 0.2 {
                return "الوسيط جاف، لكن أحد النماذج يتوقع حتى \(String(format: "%.1f", p.hi)) مم/س \(Fmt.weekday(p.t)) \(Fmt.hour(p.t))."
            }
            if wetHours == 0 { return "كل النماذج تقريباً جافة خلال ٤٨ ساعة." }
            return "الوسيط يتوقع مطراً في \(wetHours) ساعة من ٤٨، وأعلاه \(String(format: "%.1f", b.map(\.mid).max() ?? 0)) مم/س."
        case .temp:
            let hiMid = b.map(\.mid).max() ?? 0, loMid = b.map(\.mid).min() ?? 0
            let spread = b.map { $0.hi - $0.lo }.max() ?? 0
            return "الحرارة بين \(Fmt.t(loMid)) و\(Fmt.t(hiMid)) حسب الوسيط، وأكبر خلاف بين النماذج \(Int(spread.rounded()))°."
        default:
            let hiMid = b.map(\.mid).max() ?? 0, loMid = b.map(\.mid).min() ?? 0
            let spread = b.map { $0.hi - $0.lo }.max() ?? 0
            return "\(metric.title) بين \(Int(loMid.rounded())) و\(Int(hiMid.rounded())) \(metric.unit) حسب الوسيط، وأكبر خلاف بين النماذج \(Int(spread.rounded()))."
        }
    }

    private var metricChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(ModelMetric.allCases, id: \.self) { m in
                    Button { withAnimation(.easeOut(duration: 0.2)) { metric = m } } label: {
                        Text(m.title).font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .foregroundStyle(metric == m ? Color.white : Theme.text2)
                            .background(metric == m ? Theme.accent : Theme.card2, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(metric == m ? .isSelected : [])
                }
            }
        }
    }

    private var chartCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardTitle(title: metric.title + " (" + metric.unit + ") · ٤٨ ساعة")
            metricChips
            Chart(band) { b in
                AreaMark(x: .value("الوقت", b.t), yStart: .value("الأدنى", b.lo), yEnd: .value("الأعلى", b.hi))
                    .foregroundStyle(tint.opacity(0.3))
                LineMark(x: .value("الوقت", b.t), y: .value("الوسيط", b.mid), series: .value("s", "الوسيط"))
                    .foregroundStyle(Theme.orange).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                if let e = b.ec {
                    LineMark(x: .value("الوقت", b.t), y: .value("ECMWF", e), series: .value("s", "ECMWF"))
                        .foregroundStyle(Theme.accent).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                }
                if let m = b.blend {
                    LineMark(x: .value("الوقت", b.t), y: .value("المدمج", m), series: .value("s", "المدمج"))
                        .foregroundStyle(Theme.green).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                }
            }
            .chartLegend(.hidden)
            .chartXAxis { AxisMarks(values: .stride(by: .hour, count: 12)) { _ in AxisGridLine(); AxisValueLabel(format: .dateTime.hour()) } }
            .frame(height: 190)
            .environment(\.layoutDirection, .leftToRight)
            HStack(spacing: 12) {
                key(tint.opacity(0.4), "نطاق النماذج")
                key(Theme.orange, "الوسيط")
                key(Theme.green, "المدمج")
                key(Theme.accent, "ECMWF")
            }
            Text(summary).font(.system(size: 13)).foregroundStyle(Theme.text)
        }
        .card(padding: 16)
    }

    private func key(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 4) { RoundedRectangle(cornerRadius: 2).fill(c).frame(width: 14, height: 6); Text(t).font(.system(size: 11)).foregroundStyle(Theme.text2) }
    }


    // MARK: Visual Heatmap Matrix (Muzn 2.2)
    @ViewBuilder private var heatmapCard: some View {
        let topModels = Array(runs.prefix(5))
        if let first = topModels.first, first.times.count >= 12 {
            let stepIndices = stride(from: 0, to: min(24, first.times.count), by: 3).map { $0 }
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(title: "مقارنة حرارية سريعة", trailing: "كل ٣ ساعات")
                VStack(spacing: 6) {
                    HStack(spacing: 4) {
                        Text("النموذج").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.text2).frame(width: 68, alignment: .leading)
                        ForEach(stepIndices, id: \.self) { idx in
                            Text(Fmt.hour(first.times[idx])).font(.system(size: 9)).foregroundStyle(Theme.text2).frame(maxWidth: .infinity)
                        }
                    }
                    ForEach(topModels) { m in
                        HStack(spacing: 4) {
                            Text(m.name.components(separatedBy: " ").first ?? m.name)
                                .font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.text).lineLimit(1)
                                .frame(width: 68, alignment: .leading)
                            ForEach(stepIndices, id: \.self) { idx in
                                let val = m.v(metric.key)[safe: idx] ?? nil
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(heatColor(val))
                                    .frame(height: 24)
                                    .overlay {
                                        if let val {
                                            Text(metric == .temp ? "\(Int(val.rounded()))°" : (val >= 0.1 ? String(format: "%.1f", val) : "·"))
                                                .font(.system(size: 9, weight: .semibold).monospacedDigit())
                                                .foregroundStyle(val > 0.2 || metric == .temp ? .white : Theme.text2)
                                        }
                                    }
                            }
                        }
                    }
                }
            }
            .card(padding: 16)
        }
    }

    private func heatColor(_ v: Double?) -> Color {
        guard let v else { return Theme.card2 }
        switch metric {
        case .rain:
            if v < 0.1 { return Theme.card2 }
            if v < 1.0 { return Theme.rain.opacity(0.6) }
            if v < 4.0 { return Theme.accent.opacity(0.8) }
            return Theme.red
        case .temp:
            if v < 15 { return Color.blue.opacity(0.75) }
            if v < 25 { return Theme.green.opacity(0.8) }
            if v < 35 { return Theme.amber.opacity(0.85) }
            return Theme.red.opacity(0.85)
        default:
            return v > 35 ? Theme.orange.opacity(0.8) : (v > 20 ? Theme.cyan.opacity(0.65) : Theme.card2)
        }
    }

    // MARK: Ten days

    private struct DayRow: Identifiable { let date: Date; let c: MuznCore.DayConfidence?; var id: Date { date } }

    private var confidenceRows: [DayRow] {
        guard let d = daily else { return [] }
        let rain = ModelsService.catalog.map { d.rain[$0.id] ?? [] }
        let tmax = ModelsService.catalog.map { d.tmax[$0.id] ?? [] }
        return d.dates.indices.map { DayRow(date: d.dates[$0], c: MuznCore.dayConfidence(rain: rain, tMax: tmax, day: $0)) }
    }

    @ViewBuilder private var confidenceCard: some View {
        let rows = confidenceRows
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                CardTitle(title: "الثقة لكل يوم", trailing: "١٠ أيام")
                ForEach(rows) { row in
                    HStack(spacing: 8) {
                        Text(Fmt.weekday(row.date)).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.text).frame(width: 64, alignment: .leading)
                        if let c = row.c {
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Theme.card2)
                                    Capsule().fill(c.share >= 0.85 ? Theme.green : c.share >= 0.7 ? Theme.amber : Theme.red)
                                        .frame(width: g.size.width * CGFloat(max(0.08, (c.share - 0.5) * 2)))
                                }
                            }
                            .frame(height: 6)
                            Image(systemName: c.wet ? "cloud.rain.fill" : "sun.max.fill").font(.system(size: 11))
                                .foregroundStyle(c.wet ? Theme.rainDeep : Theme.amber).frame(width: 16)
                            Text("\(Int(c.tMaxLo.rounded()))–\(Int(c.tMaxHi.rounded()))°").font(.system(size: 11)).foregroundStyle(Theme.text2)
                                .frame(width: 52, alignment: .trailing)
                        } else {
                            Text("لا تكفي النماذج").font(.system(size: 11)).foregroundStyle(Theme.text2)
                            Spacer()
                        }
                    }
                    .frame(height: 24)
                }
                Text("الشريط يطول كلما اتفقت النماذج على المطر أو الجفاف. بعد نحو ٥ أيام تقصر بعض النماذج فيقل عددها.")
                    .font(.system(size: 10)).foregroundStyle(Theme.text2)
            }
            .card(padding: 16)
        }
    }

    // MARK: Ensemble

    @ViewBuilder private var ensembleCard: some View {
        let wet = ens.filter { $0.p2 >= 0.05 || $0.rainHi >= 1 }
        if !ens.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                CardTitle(title: "احتمالات المطر", trailing: "\(ens[0].members) سيناريو")
                if wet.isEmpty {
                    Text("لا مطر مؤثر في أي من السيناريوهات الـ \(ens[0].members) خلال ١٠ أيام.").font(.system(size: 13)).foregroundStyle(Theme.text)
                }
                ForEach(wet.prefix(6)) { d in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Fmt.weekday(d.date) + " " + Fmt.dayMonth(d.date)).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.text)
                        HStack(spacing: 6) {
                            chip("٢ مم", d.p2); chip("٥ مم", d.p5); chip("١٠ مم", d.p10)
                        }
                        Text(String(format: "الأفضل %.1f مم · المعتاد %.1f · الأسوأ %.1f مم", d.rainLo, d.rainMid, d.rainHi))
                            .font(.system(size: 11)).foregroundStyle(Theme.text2)
                    }
                    .padding(.vertical, 2)
                }
                Text("من ٨ مجموعات (ECMWF وAIFS وGoogle WeatherNext 2 وGEFS وAIGEFS وICON وGEM والبريطاني)، ولكل مجموعة الوزن نفسه في النسب. الأسوأ والأفضل: أعلى وأدنى ١٠٪ من السيناريوهات.")
                    .font(.system(size: 10)).foregroundStyle(Theme.text2)
            }
            .card(padding: 16)
        }
    }

    private func chip(_ t: String, _ p: Double) -> some View {
        Chip(text: "≥ \(t) · \(Int((p * 100).rounded()))٪", fg: p >= 0.3 ? Theme.rainDeep : Theme.text2, bg: p >= 0.3 ? Theme.rainSoft : Theme.card2)
    }

    // MARK: Why it changed

    @ViewBuilder private var revisionCard: some View {
        if let r = revisions {
            VStack(alignment: .leading, spacing: 8) {
                CardTitle(title: "لماذا تغيّر التوقع؟")
                Text(WxCore.revisionSentence(rain: r.rain, tmax: r.tmax, ar: true)).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.text)
                HStack(spacing: 6) {
                    ForEach(0..<4, id: \.self) { i in
                        VStack(spacing: 2) {
                            Text(["قبل ٣ أيام", "قبل يومين", "أمس", "اليوم"][i]).font(.system(size: 10)).foregroundStyle(Theme.text2)
                            Text(String(format: "%.1f مم", r.rain[i])).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.rainDeep)
                            Text(Fmt.t(r.tmax[i])).font(.system(size: 12)).foregroundStyle(Theme.text)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 6).background(Theme.card2, in: RoundedRectangle(cornerRadius: 10))
                    }
                }
                Text("توقع الـ ٢٤ ساعة القادمة كما صدر في كل يوم (ECMWF المدمج).").font(.system(size: 11)).foregroundStyle(Theme.text2)
            }
            .card(padding: 16)
        }
    }

    // MARK: Ranking

    private struct RankItem: Identifiable { let run: ModelRun; let key: Double?; var id: String { run.id } }

    private func ranking(mode: Int) -> [RankItem] {
        let t = runs.map { scores.temp[$0.id] }, r = runs.map { scores.rain[$0.id] }, w = runs.map { scores.wind[$0.id] }
        let keys: [Double?]
        switch mode {
        case 1: keys = t
        case 2: keys = r
        case 3: keys = w
        default: keys = runs.isEmpty ? [] : MuznCore.meanRank([t, r, w])
        }
        func k(_ i: Int) -> Double { (keys[safe: i] ?? nil) ?? Double.infinity }
        let order = runs.indices.sorted { (k($0), $0) < (k($1), $1) }
        return order.map { RankItem(run: runs[$0], key: keys[safe: $0] ?? nil) }
    }

    private func keyText(_ k: Double) -> String {
        switch rankMode {
        case 1: return String(format: "±%.1f°", k)
        case 2: return String(format: "±%.2f مم", k)
        case 3: return String(format: "±%.1f كم/س", k)
        default: return String(format: "ترتيب %.1f", k)
        }
    }

    private var rankCard: some View {
        let order = ranking(mode: rankMode)
        return VStack(alignment: .leading, spacing: 8) {
            CardTitle(title: "ترتيب النماذج في موقعك", trailing: "آخر شهر")
            Segmented(items: ["الأفضل لك", "الحرارة", "المطر", "الرياح"], selection: $rankMode)
            Text(rankMode == 2 ? "متوسط خطأ المطر كل ساعة مقارنة بـ ERA5. المطر متفرق فلا يصلح قياسه بنقطة واحدة."
                 : "متوسط خطأ توقع اليوم التالي مقارنة بقياس \(scores.tempSource == "METAR" ? "محطة المطار (METAR)" : "ERA5").")
                .font(.system(size: 11)).foregroundStyle(Theme.text2)
            if loadingScores { ProgressView().frame(maxWidth: .infinity) }
            ForEach(Array(order.enumerated()), id: \.element.id) { i, item in
                modelRow(item.run, rank: item.key == nil ? nil : i + 1, key: item.key)
            }
        }
        .card(padding: 16)
    }

    private func modelRow(_ r: ModelRun, rank: Int?, key: Double?) -> some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.easeOut(duration: 0.2)) { open = open == r.id ? nil : r.id }
                if metas[r.id] == nil { Task { if let m = await ModelsService.meta(modelID: r.id) { metas[r.id] = m } } }
            } label: {
                HStack {
                    if let n = rank {
                        Text("\(n)").font(.system(size: 11, weight: .bold)).foregroundStyle(n == 1 ? Color.white : Theme.text2)
                            .frame(width: 22, height: 22).background(n == 1 ? Theme.accent : Theme.card2, in: Circle())
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(r.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text)
                        Text(r.org).font(.system(size: 11)).foregroundStyle(Theme.text2)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 1) {
                        if let k = key { Text(keyText(k)).font(.system(size: 13, weight: .semibold)).foregroundStyle(rank == 1 ? Theme.green : Theme.text) }
                        Text(String(format: "%.1f مم", r.rain24) + (r.start.map { " · يبدأ " + Fmt.weekday($0) + " " + Fmt.hour($0) } ?? " · جاف"))
                            .font(.system(size: 11)).foregroundStyle(Theme.text2)
                    }
                }
                .frame(height: 50)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open == r.id { info(r.id) }
            Divider().overlay(Theme.card2)
        }
    }

    @ViewBuilder private func info(_ id: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if let f = ModelsService.facts[id] { Text("الدقة المكانية: " + f.res).font(.system(size: 12)).foregroundStyle(Theme.text) }
            if let m = metas[id] {
                if let n = m.perDay { Text("يُحدَّث \(n) مرات يومياً").font(.system(size: 12)).foregroundStyle(Theme.text) }
                if let d = m.lastRun { Text("آخر تشغيل: " + Fmt.agoLong(d)).font(.system(size: 12)).foregroundStyle(stale(d) ? Theme.red : Theme.text) }
            } else {
                Text("جارٍ جلب آخر تشغيل…").font(.system(size: 12)).foregroundStyle(Theme.text2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10).background(Theme.card2, in: RoundedRectangle(cornerRadius: 10)).padding(.bottom, 8)
    }

    private func stale(_ d: Date) -> Bool { Date().timeIntervalSince(d) > 3 * 86_400 }

    @ViewBuilder private var missingCard: some View {
        if !missing.isEmpty && !runs.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                CardTitle(title: "نماذج بلا بيانات")
                ForEach(Array(missing.enumerated()), id: \.offset) { _, m in
                    HStack {
                        Text(m.name).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.text)
                        Spacer()
                        Text(deadText(m.id)).font(.system(size: 11)).foregroundStyle(Theme.text2)
                    }
                }
                Text("هذه النماذج لا تعيد قيماً لموقعك عند Open-Meteo، فلا تدخل في المقارنة ولا في المدمج.").font(.system(size: 10)).foregroundStyle(Theme.text2)
            }
            .card(padding: 16)
        }
    }

    private func deadText(_ id: String) -> String {
        if let d = metas[id]?.lastRun, stale(d) { return "متوقف منذ " + Fmt.agoLong(d) }
        return "لا تعيد بيانات الآن"
    }
}
