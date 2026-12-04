package app.muzn.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import app.muzn.core.MuznCore
import app.muzn.core.WxCore
import app.muzn.data.Api
import app.muzn.data.EnsDay
import app.muzn.data.Fmt
import app.muzn.data.ModelDaily
import app.muzn.data.ModelMetric
import app.muzn.data.ModelRun
import app.muzn.data.ModelScores
import app.muzn.data.ModelsApi
import app.muzn.data.Store
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import java.util.Locale
import kotlin.math.roundToInt

private class BandPt(val lo: Double, val mid: Double, val hi: Double, val ec: Double?, val blend: Double?)
private class RankItem(val run: ModelRun, val key: Double?)

/** "النماذج": the global models side by side, a blend weighted by who has been right here, confidence for ten days,
 *  the ensemble's chances, and a ranking by temperature, rain and wind. */
@Composable
fun ModelsScreen(onClose: () -> Unit) {
    BackHandler(onBack = onClose)
    val place = Store.selected
    val runs = (Store.runs[place.id] ?: emptyList()).filter { it.ok }
    val missing = app.muzn.data.Api.catalog.filter { m -> runs.none { it.id == m.first } }
    var metric by remember { mutableIntStateOf(0) }
    var rankMode by remember { mutableIntStateOf(0) }
    var scores by remember { mutableStateOf(ModelScores()) }
    var loadingScores by remember { mutableStateOf(true) }
    var revisions by remember { mutableStateOf<Pair<List<Double>, List<Double>>?>(null) }
    var daily by remember { mutableStateOf<ModelDaily?>(null) }
    var ens by remember { mutableStateOf<List<EnsDay>>(emptyList()) }
    val metas = remember { mutableStateMapOf<String, app.muzn.data.ModelMeta>() }
    var open by remember { mutableStateOf<String?>(null) }
    val station = Store.extra.observation?.id

    LaunchedEffect(place.id) {
        loadingScores = true
        coroutineScope {
            val s = async { ModelsApi.scores(place.lat, place.lon, station) }
            val r = async { Api.revisions(place.lat, place.lon) }
            val d = async { ModelsApi.daily(place.lat, place.lon) }
            val e = async { ModelsApi.ensemble(place.lat, place.lon) }
            revisions = r.await(); daily = d.await(); ens = e.await(); scores = s.await(); loadingScores = false
        }
    }
    LaunchedEffect(place.id, missing.size) { for (m in missing) if (metas[m.first] == null) ModelsApi.meta(m.first)?.let { metas[m.first] = it } }

    fun errors(key: String): Map<String, Double> = when (key) { "precip" -> scores.rain; "wind", "gust" -> scores.wind; else -> scores.temp }
    fun blended(key: String): List<Double?> = MuznCore.blend(runs.map { it.v(key) }, MuznCore.modelWeights(runs.map { errors(key)[it.id] }))

    fun ranking(mode: Int): List<RankItem> {
        val t = runs.map { scores.temp[it.id] }; val r = runs.map { scores.rain[it.id] }; val w = runs.map { scores.wind[it.id] }
        val keys: List<Double?> = when (mode) { 1 -> t; 2 -> r; 3 -> w; else -> if (runs.isEmpty()) emptyList() else MuznCore.meanRank(listOf(t, r, w)) }
        val order = runs.indices.sortedWith(compareBy<Int>({ keys.getOrNull(it) ?: Double.POSITIVE_INFINITY }, { it }))
        return order.map { RankItem(runs[it], keys.getOrNull(it)) }
    }

    Column(Modifier.fillMaxSize().background(T.bg).verticalScroll(rememberScrollState()).statusBarsPadding().padding(16.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Txt("النماذج", 26, weight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
            IconCircle(Ico.close, "إغلاق", onClose)
        }

        // Agreement & AI Consensus Summary (Muzn 2.2)
        MuznCore.agreement(runs.map { it.rain24 })?.let { (share, _) ->
            val wetCount = runs.count { it.rain24 >= 0.5 }
            val maxRain = runs.maxOfOrNull { it.rain24 } ?: 0.0
            val temps = runs.mapNotNull { it.v("temp").take(24).filterNotNull().maxOrNull() }
            val spread = if (temps.isNotEmpty()) temps.max() - temps.min() else 0.0
            val summary = MuznCore.consensusSummary(wetCount, runs.size, maxRain, spread)
            Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(24.dp)).background(T.heroClear).padding(18.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Txt("✦ خلاصة توافق النماذج", 12, T.cyan, FontWeight.SemiBold, Modifier.weight(1f))
                    Txt("ثقة " + MuznCore.confidenceText(share), 11, Color.White, FontWeight.Bold,
                        Modifier.clip(CircleShape).background(Color.White.copy(alpha = 0.14f)).padding(horizontal = 10.dp, vertical = 4.dp))
                }
                Txt(summary, 15, Color.White, FontWeight.Medium)
                Ltr {
                    Box(Modifier.fillMaxWidth().height(6.dp).clip(CircleShape).background(Color.White.copy(alpha = 0.15f))) {
                        Box(Modifier.fillMaxWidth(share.toFloat().coerceIn(0.08f, 1f)).height(6.dp).clip(CircleShape)
                            .background(if (share >= 0.75) T.green else T.amber))
                    }
                }
            }
        } ?: Box(Modifier.fillMaxWidth().padding(40.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = T.accent) }

        // Blend
        if (runs.isNotEmpty()) {
            val t = blended("temp").take(24).filterNotNull(); val r = blended("precip").take(24).filterNotNull(); val g = blended("gust").take(24).filterNotNull()
            if (t.isNotEmpty()) Card(padding = 16.dp) {
                CardTitle("توقع مُزن المدمج", "٢٤ ساعة")
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Cell("العظمى", Fmt.t(t.max()), ""); Cell("الصغرى", Fmt.t(t.min()), "")
                    Cell("المطر", String.format(Locale.US, "%.1f مم", r.sum()), ""); Cell("أقوى هبّة", if (g.isEmpty()) "—" else "${g.max().roundToInt()} كم/س", "")
                }
                val best = ranking(0).firstOrNull { it.key != null }?.run?.name
                Txt(if (scores.temp.isEmpty()) "أوزان متساوية لأن سجل الدقة غير متاح الآن." else "كل نموذج يُحسب بوزن يتبع دقته في موقعك" + (best?.let { "؛ الأدق الآن: $it" } ?: "") + ".", 11, T.text2)
            }
        }

        // Chart
        if (runs.isNotEmpty()) Card(padding = 16.dp) {
            val m = ModelMetric.all[metric]
            CardTitle(m.title + " (" + m.unit + ") · ٤٨ ساعة")
            Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                ModelMetric.all.forEachIndexed { i, x ->
                    val on = i == metric
                    Txt(x.title, 12, if (on) Color.White else T.text2, FontWeight.Medium,
                        Modifier.clip(CircleShape).background(if (on) T.accent else T.card2).semantics { selected = on }.clickable(role = Role.Tab) { metric = i }.padding(horizontal = 12.dp, vertical = 7.dp))
                }
            }
            val ec = runs.firstOrNull { it.id == "ecmwf_ifs" }?.v(m.key)
            val bl = blended(m.key)
            val n = runs.first().times.size
            val band = (0 until n).map { i ->
                val vals = runs.mapNotNull { it.v(m.key).getOrNull(i) }
                if (vals.size < 3) null else BandPt(vals.min(), MuznCore.quantile(vals, 0.5), vals.max(), ec?.getOrNull(i), bl.getOrNull(i))
            }
            val pts = band.filterNotNull()
            val tint = when (m.key) { "precip" -> Color(0x557CC9E8); "temp" -> Color(0x55F5B53D); "wind", "gust" -> Color(0x554FB3DC); else -> Color(0x555146E5) }
            val midC = T.orange; val blendC = T.green; val ecC = Color(0xFF5146E5)
            Ltr {
                Canvas(Modifier.fillMaxWidth().height(190.dp).clearAndSetSemantics { }) {
                    if (pts.size < 2) return@Canvas
                    val all = pts.flatMap { listOfNotNull(it.lo, it.hi, it.ec, it.blend) }
                    val minV = all.min(); val maxV = all.max()
                    val span = maxOf(maxV - minV, if (m.key == "temp") 2.0 else if (m.key == "precip") 0.5 else 2.0)
                    fun x(i: Int) = size.width * i / (pts.size - 1)
                    fun y(v: Double) = 6f + (size.height - 12f) * (1 - ((v - minV) / span)).toFloat()
                    val area = Path().apply {
                        moveTo(x(0), y(pts[0].hi)); for (i in 1 until pts.size) lineTo(x(i), y(pts[i].hi))
                        for (i in pts.size - 1 downTo 0) lineTo(x(i), y(pts[i].lo)); close()
                    }
                    drawPath(area, tint)
                    fun line(sel: (BandPt) -> Double?, c: Color, w: Float, dash: Boolean) {
                        val p = Path(); var started = false
                        for (i in pts.indices) { val v = sel(pts[i]) ?: continue; if (!started) { p.moveTo(x(i), y(v)); started = true } else p.lineTo(x(i), y(v)) }
                        if (started) drawPath(p, c, style = Stroke(w, cap = StrokeCap.Round, pathEffect = if (dash) PathEffect.dashPathEffect(floatArrayOf(12f, 8f)) else null))
                    }
                    line({ it.mid }, midC, 2.dp.toPx(), false)
                    line({ it.blend }, blendC, 2.5.dp.toPx(), false)
                    line({ it.ec }, ecC, 1.5.dp.toPx(), true)
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                listOf(tint to "نطاق النماذج", midC to "الوسيط", blendC to "المدمج", ecC to "ECMWF").forEach { (c, t) ->
                    Row(verticalAlignment = Alignment.CenterVertically) { Box(Modifier.size(14.dp, 6.dp).clip(RoundedCornerShape(2.dp)).background(c)); Txt(" $t", 11, T.text2) }
                }
            }
            if (pts.isNotEmpty()) {
                val hiMid = pts.maxOf { it.mid }; val loMid = pts.minOf { it.mid }; val spread = pts.maxOf { it.hi - it.lo }
                Txt(when (m.key) {
                    "precip" -> {
                        val wetHours = pts.count { it.mid >= 0.1 }
                        val peakI = band.indices.filter { band[it] != null }.maxByOrNull { band[it]!!.hi }
                        val peak = peakI?.let { band[it]!!.hi }
                        when {
                            wetHours == 0 && peakI != null && peak != null && peak >= 0.2 ->
                                "الوسيط جاف، لكن أحد النماذج يتوقع حتى ${String.format(Locale.US, "%.1f", peak)} مم/س ${Fmt.weekday(runs[0].times[peakI])} ${Fmt.hour(runs[0].times[peakI])}."
                            wetHours == 0 -> "كل النماذج تقريباً جافة خلال ٤٨ ساعة."
                            else -> "الوسيط يتوقع مطراً في $wetHours ساعة من ٤٨، وأعلاه ${String.format(Locale.US, "%.1f", hiMid)} مم/س."
                        }
                    }
                    "temp" -> "الحرارة بين ${Fmt.t(loMid)} و${Fmt.t(hiMid)} حسب الوسيط، وأكبر خلاف بين النماذج ${spread.roundToInt()}°."
                    else -> "${m.title} بين ${loMid.roundToInt()} و${hiMid.roundToInt()} ${m.unit} حسب الوسيط، وأكبر خلاف بين النماذج ${spread.roundToInt()}."
                }, 13)
            }
        }


        // Visual Heatmap Matrix (Muzn 2.2)
        val topModels = runs.take(5)
        if (topModels.isNotEmpty() && topModels.first().times.size >= 12) {
            val m = ModelMetric.all[metric]
            val firstTimes = topModels.first().times
            val steps = (0 until minOf(24, firstTimes.size) step 3).toList()
            Card(padding = 16.dp) {
                CardTitle("مقارنة حرارية سريعة", "كل ٣ ساعات")
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    Txt("النموذج", 10, T.text2, FontWeight.SemiBold, Modifier.width(64.dp))
                    steps.forEach { idx ->
                        Box(Modifier.weight(1f), contentAlignment = Alignment.Center) {
                            Txt(Fmt.hour(firstTimes[idx]), 9, T.text2, maxLines = 1)
                        }
                    }
                }
                topModels.forEach { run ->
                    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                        Txt(run.name.substringBefore(" "), 11, T.text, FontWeight.Medium, Modifier.width(64.dp), maxLines = 1)
                        steps.forEach { idx ->
                            val v = run.v(m.key).getOrNull(idx)
                            val bg = when {
                                v == null -> T.card2
                                m.key == "precip" -> when {
                                    v < 0.1 -> T.card2
                                    v < 1.0 -> T.rain.copy(alpha = 0.6f)
                                    v < 4.0 -> T.accent.copy(alpha = 0.8f)
                                    else -> T.red
                                }
                                m.key == "temp" -> when {
                                    v < 15 -> Color(0xFF3B82F6).copy(alpha = 0.8f)
                                    v < 25 -> T.green.copy(alpha = 0.8f)
                                    v < 35 -> T.amber.copy(alpha = 0.85f)
                                    else -> T.red.copy(alpha = 0.85f)
                                }
                                else -> if (v > 35) T.orange.copy(alpha = 0.8f) else if (v > 20) T.cyan.copy(alpha = 0.65f) else T.card2
                            }
                            Box(Modifier.weight(1f).height(24.dp).clip(RoundedCornerShape(6.dp)).background(bg), contentAlignment = Alignment.Center) {
                                if (v != null) {
                                    val lbl = if (m.key == "temp") "${v.roundToInt()}°" else if (v >= 0.1) String.format(Locale.US, "%.1f", v) else "·"
                                    Txt(lbl, 9, if (v > 0.2 || m.key == "temp") Color.White else T.text2, FontWeight.SemiBold, maxLines = 1)
                                }
                            }
                        }
                    }
                }
            }
        }

        // Ten days
        daily?.let { d ->
            val rain = Api.catalog.map { d.rain[it.first] ?: emptyList() }; val tmax = Api.catalog.map { d.tmax[it.first] ?: emptyList() }
            if (d.dates.isNotEmpty()) Card(padding = 16.dp) {
                CardTitle("الثقة لكل يوم", "١٠ أيام")
                d.dates.forEachIndexed { i, date ->
                    val c = MuznCore.dayConfidence(rain, tmax, i)
                    Row(Modifier.fillMaxWidth().height(26.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Txt(Fmt.weekday(date), 12, weight = FontWeight.Medium, modifier = Modifier.width(62.dp), maxLines = 1)
                        if (c != null) {
                            val color = if (c.share >= 0.85) T.green else if (c.share >= 0.7) T.amber else T.red
                            val track = T.card2
                            Ltr {
                                Canvas(Modifier.weight(1f).height(6.dp).clearAndSetSemantics { }) {
                                    drawRoundRect(track, cornerRadius = androidx.compose.ui.geometry.CornerRadius(size.height / 2))
                                    drawRoundRect(color, size = androidx.compose.ui.geometry.Size(size.width * maxOf(0.08, (c.share - 0.5) * 2).toFloat(), size.height),
                                        cornerRadius = androidx.compose.ui.geometry.CornerRadius(size.height / 2))
                                }
                            }
                            Txt(if (c.wet) "🌧" else "☀", 12, modifier = Modifier.width(18.dp))
                            Txt("${c.tMaxLo.roundToInt()}–${c.tMaxHi.roundToInt()}°", 11, T.text2, modifier = Modifier.width(52.dp))
                        } else {
                            Txt("لا تكفي النماذج", 11, T.text2, modifier = Modifier.weight(1f))
                        }
                    }
                }
                Txt("الشريط يطول كلما اتفقت النماذج على المطر أو الجفاف. بعد نحو ٥ أيام تقصر بعض النماذج فيقل عددها.", 10, T.text2)
            }
        }

        // Ensemble
        if (ens.isNotEmpty()) {
            val wet = ens.filter { it.p2 >= 0.05 || it.rainHi >= 1 }
            Card(padding = 16.dp) {
                CardTitle("احتمالات المطر", "${ens.first().members} سيناريو")
                if (wet.isEmpty()) Txt("لا مطر مؤثر في أي من السيناريوهات الـ ${ens.first().members} خلال ١٠ أيام.", 13)
                wet.take(6).forEach { d ->
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Txt(Fmt.weekday(d.date) + " " + Fmt.dayMonth(d.date), 12, weight = FontWeight.SemiBold)
                        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            listOf("٢ مم" to d.p2, "٥ مم" to d.p5, "١٠ مم" to d.p10).forEach { (t, p) ->
                                Chip("≥ $t · ${(p * 100).roundToInt()}٪", if (p >= 0.3) T.rainDeep else T.text2, if (p >= 0.3) T.rainSoft else T.card2)
                            }
                        }
                        Txt(String.format(Locale.US, "الأفضل %.1f مم · المعتاد %.1f · الأسوأ %.1f مم", d.rainLo, d.rainMid, d.rainHi), 11, T.text2)
                    }
                }
                Txt("من ٨ مجموعات (ECMWF وAIFS وGoogle WeatherNext 2 وGEFS وAIGEFS وICON وGEM والبريطاني)، ولكل مجموعة الوزن نفسه في النسب. الأسوأ والأفضل: أعلى وأدنى ١٠٪ من السيناريوهات.", 10, T.text2)
            }
        }

        // Why it changed
        revisions?.let { (rain, tmax) ->
            Card(padding = 16.dp) {
                CardTitle("لماذا تغيّر التوقع؟")
                Txt(WxCore.revisionSentence(rain, tmax, true), 14, weight = FontWeight.Medium)
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    listOf("قبل ٣ أيام", "قبل يومين", "أمس", "اليوم").forEachIndexed { i, k -> Cell(k, String.format(Locale.US, "%.1f مم", rain[i]), Fmt.t(tmax[i])) }
                }
                Txt("توقع الـ ٢٤ ساعة القادمة كما صدر في كل يوم.", 11, T.text2)
            }
        }

        // Ranking
        if (runs.isNotEmpty()) Card(padding = 16.dp) {
            CardTitle("ترتيب النماذج في موقعك", "آخر شهر")
            Segmented(listOf("الأفضل لك", "الحرارة", "المطر", "الرياح"), rankMode) { rankMode = it }
            Txt(if (rankMode == 2) "متوسط خطأ المطر كل ساعة مقارنة بـ ERA5. المطر متفرق فلا يصلح قياسه بنقطة واحدة."
            else "متوسط خطأ توقع اليوم التالي مقارنة بقياس " + (if (scores.tempSource == "METAR") "محطة المطار (METAR)" else "ERA5") + ".", 11, T.text2)
            if (loadingScores) Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) { CircularProgressIndicator(Modifier.size(22.dp), color = T.accent) }
            ranking(rankMode).forEachIndexed { i, item ->
                val r = item.run; val rank = if (item.key == null) null else i + 1
                Column {
                    Row(Modifier.fillMaxWidth().height(50.dp).clickable(role = Role.Button) { open = if (open == r.id) null else r.id }, verticalAlignment = Alignment.CenterVertically) {
                        rank?.let { n ->
                            Box(Modifier.size(22.dp).clip(CircleShape).background(if (n == 1) T.accent else T.card2), contentAlignment = Alignment.Center) {
                                Txt("$n", 11, if (n == 1) Color.White else T.text2, FontWeight.Bold)
                            }
                            Box(Modifier.width(8.dp))
                        }
                        Column(Modifier.weight(1f)) { Txt(r.name, 14, weight = FontWeight.SemiBold); Txt(r.org, 11, T.text2) }
                        Column(horizontalAlignment = Alignment.End) {
                            item.key?.let { k ->
                                Txt(when (rankMode) { 1 -> String.format(Locale.US, "±%.1f°", k); 2 -> String.format(Locale.US, "±%.2f مم", k)
                                    3 -> String.format(Locale.US, "±%.1f كم/س", k); else -> String.format(Locale.US, "ترتيب %.1f", k) }, 13, if (rank == 1) T.green else T.text, FontWeight.SemiBold)
                            }
                            Txt(String.format(Locale.US, "%.1f مم", r.rain24) + (r.start?.let { " · يبدأ " + Fmt.weekday(it) + " " + Fmt.hour(it) } ?: " · جاف"), 11, T.text2)
                        }
                    }
                    if (open == r.id) {
                        LaunchedEffect(r.id) { if (metas[r.id] == null) ModelsApi.meta(r.id)?.let { metas[r.id] = it } }
                        Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).background(T.card2).padding(10.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                            ModelsApi.facts[r.id]?.let { Txt("الدقة المكانية: " + it.first, 12) }
                            val meta = metas[r.id]
                            if (meta != null) {
                                meta.perDay?.let { Txt("يُحدَّث $it مرات يومياً", 12) }
                                meta.lastRun?.let { Txt("آخر تشغيل: " + Fmt.agoLong(it), 12, if (System.currentTimeMillis() - it > 3 * 86_400_000L) T.red else T.text) }
                            } else Txt("جارٍ جلب آخر تشغيل…", 12, T.text2)
                        }
                    }
                    HorizontalDivider(color = T.card2, modifier = Modifier.padding(top = 4.dp))
                }
            }
        }

        // Missing models
        if (missing.isNotEmpty() && runs.isNotEmpty()) Card(padding = 16.dp) {
            CardTitle("نماذج بلا بيانات")
            missing.forEach { m ->
                Row(Modifier.fillMaxWidth()) {
                    Txt(m.second, 13, weight = FontWeight.Medium, modifier = Modifier.weight(1f))
                    val last = metas[m.first]?.lastRun
                    Txt(if (last != null && System.currentTimeMillis() - last > 3 * 86_400_000L) "متوقف منذ " + Fmt.agoLong(last) else "لا تعيد بيانات الآن", 11, T.text2)
                }
            }
            Txt("هذه النماذج لا تعيد قيماً لموقعك عند Open-Meteo، فلا تدخل في المقارنة ولا في المدمج.", 10, T.text2)
        }
        Txt("البيانات من Open-Meteo. الاحتمالات من ٨ مجموعات سيناريوهات. المطر متفرق ولا يصلح أن يُقاس بمحطة واحدة، فترتيبه تقريبي.", 11, T.text2, modifier = Modifier.padding(bottom = 30.dp))
    }
}
