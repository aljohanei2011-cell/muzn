package app.muzn.ui

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import app.muzn.core.MuznCore
import app.muzn.core.WxCore
import app.muzn.data.Extras
import app.muzn.data.Fmt
import app.muzn.data.Forecast
import app.muzn.data.Hour
import app.muzn.data.Read
import app.muzn.data.Store
import app.muzn.data.Time
import java.util.Calendar
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt

/** "الآن": hero card, rain tracking, hours, details, best time out, nearest station, odds, ten days, season, models. */
@Composable
fun NowScreen(wide: Boolean, onTab: (Int) -> Unit, onSettings: () -> Unit, onModels: () -> Unit, onRoad: () -> Unit, onAppointments: () -> Unit) {
    val f = Store.forecast
    val e = Store.extra
    Column(Modifier.fillMaxSize().skyPage().verticalScroll(rememberScrollState()).statusBarsPadding()
        .padding(horizontal = if (wide) 20.dp else 16.dp).padding(top = 8.dp, bottom = 110.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Header(onTab, onSettings)
        PlaceDots()
        when {
            f != null -> {
                // Muzn 1.4: cards in the order the user chose, minus the hidden ones.
                val cards = LinkedHashMap<String, @Composable () -> Unit>()
                cards["warnings"] = { WarningsCard(e.liveWarnings, warningsUnknown(e)) }
                cards["hero"] = { Box(Modifier.placeSwipe()) { Hero(f, onTab, onModels) } }
                cards["summary"] = { Highlights(f, e) }
                cards["rainwind"] = { RainWindCard(f) }
                cards["storm"] = { StormCard(e.storms) }
                cards["lightning"] = { LightningInfo(e) }
                cards["rain"] = { RainCard(f, onTab) }
                cards["tools"] = { ToolsRow(onRoad, onAppointments) }
                cards["hourly"] = { Hourly(f) }
                cards["tiles"] = { Tiles(f) }
                cards["wadis"] = { WadisCard(e.wadis) }
                cards["best"] = { BestWindow(f) }
                cards["station"] = { Station(f) }
                cards["cyclones"] = { CyclonesCard(e.cyclones) }
                cards["sea"] = { e.sea?.let { SeaCard(it) } }
                cards["tide"] = { e.tide?.let { TideCard(it) } }
                cards["odds"] = { Odds() }
                cards["days"] = { Days(f) }
                cards["weeks"] = { WeeksCard(e.weeks) }
                cards["season"] = { Season() }
                cards["facts"] = { Facts(e) }
                cards["models"] = { ModelsCard(onModels) }
                cards["prayer"] = { PrayerCard(f) }
                cards["activities"] = { ActivitiesCard(f, e) }
                cards["garden"] = { GardenCard(f) }
                cards["solar"] = { SolarCard(f) }
                cards["moon"] = { MoonCard(f) }
                cards["barr"] = { BarrCard(f, e, warningsUnknown(e)) }
                cards["confidence"] = { ConfidenceStrip() }
                cards["air"] = { e.air?.let { AirCard(it) } }
                cards["yanbuSea"] = { e.yanbuSea?.let { YanbuSeaCard(it, e.yanbuWind) } }
                cards["roadYM"] = { e.roadYM?.let { RoadYMCard(it) } }
                val visible = NowCards.visible(Store.settings).filter { it in cards && hasData(it, e) }
                val arranged = MuznCore.arrangeCards(visible, cardContext(f, e), Store.settings.smartOrder)
                val order = if (Store.settings.focusHome) arranged.first else arranged.first + arranged.second
                val more = if (Store.settings.focusHome) arranged.second else emptyList()
                var showMore by remember { mutableStateOf(false) }
                val moreBlock: @Composable () -> Unit = {
                    if (more.isNotEmpty()) {
                        Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).clip(RoundedCornerShape(22.dp)).background(T.card)
                            .clickable(role = Role.Button) { showMore = !showMore }.padding(horizontal = 18.dp), verticalAlignment = Alignment.CenterVertically) {
                            Txt(if (showMore) "إخفاء البطاقات الإضافية" else "المزيد (${more.size} بطاقة)", 14, weight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
                            Txt(if (showMore) "▲" else "▼", 12, T.text2)
                        }
                        if (showMore) more.forEach { k -> cards.getValue(k)() }
                    }
                }
                if (!Store.settings.onboarded) InterestsDialog()
                if (Time.isAway) Txt("الأوقات بتوقيت " + Store.selected.name, 12, T.text2,
                    modifier = Modifier.clip(CircleShape).background(T.card2).padding(horizontal = 12.dp, vertical = 6.dp))
                if (Store.offline) Txt("بلا اتصال · آخر تحديث " + Fmt.ago(f.fetchedAt), 12, T.text2,
                    modifier = Modifier.clip(CircleShape).background(T.card2).padding(horizontal = 12.dp, vertical = 6.dp))
                if (wide) Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    val half = (order.size + 1) / 2
                    listOf(order.take(half), order.drop(half)).forEachIndexed { i, col ->
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(14.dp)) {
                            col.forEach { k -> cards.getValue(k)() }
                        }
                    }
                }
                if (wide) { moreBlock(); Footer(f) } else {
                    order.forEach { k -> cards.getValue(k)() }
                    moreBlock()
                    Footer(f)
                }
            }
            Store.failed -> Txt("تعذّر جلب الطقس. تحقق من الاتصال ثم أعد المحاولة.", 15, T.text2, modifier = Modifier.padding(top = 120.dp).fillMaxWidth())
            else -> Box(Modifier.fillMaxWidth().padding(top = 200.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = T.accent) }
        }
    }
}

@Composable
private fun Header(onTab: (Int) -> Unit, onSettings: () -> Unit) = Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
    Box(Modifier.size(44.dp).clip(CircleShape).background(T.accent), contentAlignment = Alignment.Center) { Icon(Ico.cloud, null, Modifier.size(22.dp), tint = Color.White) }
    Column(Modifier.weight(1f).clickable(role = Role.Button) { onTab(3) }) {
        Txt(if (app.muzn.data.DevTime.hourOf(System.currentTimeMillis()) < 12) "صباح الخير" else "مساء الخير", 12, T.text2)
        Txt((if (Store.selected.isGps) "◉ " else "") + Store.selected.name, 16, weight = FontWeight.SemiBold, maxLines = 1)
    }
    if (Store.loading) CircularProgressIndicator(Modifier.size(18.dp), color = T.accent, strokeWidth = 2.dp)
    IconCircle(Ico.gear, "الإعدادات", onSettings)
}

@Composable
private fun Hero(f: Forecast, onTab: (Int) -> Unit, onModels: () -> Unit) {
    var range by remember { mutableIntStateOf(0) }
    var shareMenu by remember { mutableStateOf(false) }
    val c = f.current; val ctx = LocalContext.current
    val dusty = Store.extra.dustAt(System.currentTimeMillis()) >= 2
    val target = c.time - 86_400_000
    val y = f.hours.minByOrNull { abs(it.time - target) }?.takeIf { abs(it.time - target) < 3_600_000 }
    val normal = f.today?.let { d -> Store.extra.normalFor(d.date)?.takeIf { !it.tMax.isNaN() }?.let { "العظمى " + MuznCore.normalSentence(d.tMax, it.tMax) } }
    val curve: Pair<List<Double>, Int?> = when (range) {
        1 -> f.futureHours.take(48).map { it.temp } to 0
        2 -> f.futureDays.take(10).map { it.tMax } to 0
        else -> f.hours.filter { Time.sameDay(it.time, System.currentTimeMillis()) }.let { hs -> hs.map { it.temp } to hs.indexOfFirst { it.time > System.currentTimeMillis() - 1_800_000 }.takeIf { it >= 0 } }
    }
    val hasWarn = Store.extra.liveWarnings.isNotEmpty()
    val heroBg = T.skyBrush(c.code, c.isDay, dusty, hasWarn)
    val scene = MuznCore.skyScene(c.code, c.precip, dusty)
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(32.dp)).background(heroBg)
        .border(1.dp, Color.White.copy(alpha = 0.14f), RoundedCornerShape(32.dp))
        .sky(scene, c.isDay, Store.settings.animatedSky).padding(18.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)) {
        if (hasWarn || c.precip > 0.1 || dusty) {
            Row(Modifier.clip(CircleShape).background(Color.White.copy(alpha = 0.14f)).padding(horizontal = 10.dp, vertical = 4.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Box(Modifier.size(7.dp).clip(CircleShape).background(if (hasWarn) T.red else if (c.precip > 0.1) T.cyan else T.amber))
                Txt(if (hasWarn) "تنبيه جوي نشط" else if (c.precip > 0.1) "هطول الآن" else "أجواء مغبّرة", 11, Color.White, FontWeight.SemiBold)
            }
        }
        Row(verticalAlignment = Alignment.Top) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Txt("الآن · " + Fmt.condition(c.code), 12, T.heroText2)
                Txt(Fmt.t(c.temp), 104, Color.White, FontWeight.Bold)
                Txt("المحسوسة " + Fmt.t(c.feels), 13, T.heroText2)
                y?.let { Txt(MuznCore.yesterdaySentence(c.temp, it.temp), 12, Color(0xFFD9DCE5), modifier = Modifier.clip(CircleShape).background(Color.White.copy(alpha = 0.1f)).padding(horizontal = 10.dp, vertical = 3.dp)) }
            }
            Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                WxGlyph(c.code, c.isDay, 88.dp, dusty, onDark = true)
                f.today?.let { Txt("العظمى ${Fmt.t(it.tMax)} · الصغرى ${Fmt.t(it.tMin)}", 12, T.heroText2) }
            }
        }
        normal?.let { Txt(it, 13, T.gold, FontWeight.Medium) }
        Ltr { Sparkline(curve.first, T.rain, Modifier.fillMaxWidth().height(54.dp), fill = true, dot = curve.second) }
        Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) { Segmented(listOf("اليوم", "٤٨ ساعة", "١٠ أيام"), range, dark = true) { range = it } }
        Row(Modifier.fillMaxWidth()) {
            HeroAction("الرادار", Ico.radar, Modifier.weight(1f)) { onTab(1) }
            HeroAction("المطر", Ico.rain, Modifier.weight(1f)) { onTab(2) }
            HeroAction("النماذج", Ico.chart, Modifier.weight(1f), onModels)
            HeroAction(if (Speech.speaking) "إيقاف" else "اقرأ لي", Ico.speaker, Modifier.weight(1f)) {
                val tod = f.today
                Speech.toggle(ctx, MuznCore.speech(Store.selected.name, c.temp, Fmt.condition(c.code), tod?.tMax ?: c.temp, tod?.tMin ?: c.temp,
                    Read.now(f, Store.extra.dustAt(System.currentTimeMillis())), Store.extra.liveWarnings.map { it.event }))
            }
            Box(Modifier.weight(1f)) {
                HeroAction("مشاركة", Ico.share, Modifier.fillMaxWidth()) { shareMenu = true }
                DropdownMenu(expanded = shareMenu, onDismissRequest = { shareMenu = false }) {
                    DropdownMenuItem(text = { Txt("مشاركة كنص", 14) }, leadingIcon = { Icon(Ico.text, null, Modifier.size(18.dp), tint = T.text2) }, onClick = {
                        shareMenu = false
                        val text = "${Store.selected.name}: ${Fmt.t(c.temp)} ${Fmt.condition(c.code)}. " + Read.now(f, Store.extra.dustAt(System.currentTimeMillis()))
                        ctx.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text), null))
                    })
                    DropdownMenuItem(text = { Txt("مشاركة كصورة", 14) }, leadingIcon = { Icon(Ico.image, null, Modifier.size(18.dp), tint = T.text2) }, onClick = {
                        shareMenu = false
                        val bmp = ShareCard.make(Store.selected.name, Fmt.t(c.temp), Fmt.condition(c.code),
                            f.today?.let { "العظمى ${Fmt.t(it.tMax)} · الصغرى ${Fmt.t(it.tMin)}" } ?: "", Read.now(f, Store.extra.dustAt(System.currentTimeMillis())))
                        ShareCard.share(ctx, bmp)
                    })
                }
            }
        }
    }
}

@Composable
private fun HeroAction(label: String, icon: ImageVector, modifier: Modifier, onClick: () -> Unit) =
    Column(modifier.clickable(role = Role.Button, onClick = onClick), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Box(Modifier.size(46.dp).clip(RoundedCornerShape(16.dp)).background(Color.White.copy(alpha = 0.1f)), contentAlignment = Alignment.Center) {
            Icon(icon, null, Modifier.size(20.dp), tint = Color(0xFFE6E8EE))
        }
        Txt(label, 11, Color(0xFFE6E8EE))
    }

@Composable
private fun LightningInfo(e: Extras) { e.lightningKm?.let { LightningCard(it, e.lightningAge) } }

/** "اليوم في جملة" (or tomorrow late in the evening). */
@Composable
private fun DaySummary(f: Forecast, e: Extras) {
    val now = System.currentTimeMillis()
    fun hours(day: Int) = f.hours.filter { Time.dayDiff(it.time) == day && (day > 0 || it.time >= now - 3_600_000) }
    val today = hours(0)
    val (title, hs) = if (today.size >= 6) "اليوم في جملة" to today else "غداً في جملة" to hours(1)
    val text = MuznCore.daySummary(hs.map { MuznCore.SummaryHour(Time.hourOf(it.time), it.temp, it.precip, it.prob, it.gust, it.code) },
        hs.maxOfOrNull { e.dustAt(it.time) } ?: 0) ?: return
    InfoLineCard(Ico.sun, title, text)
}

/** 3.4: the official feed could not be read, so "no warnings" is not known. */
private fun warningsUnknown(e: Extras) = e.warningsFailed && MuznCore.inKingdom(Store.selected.lat, Store.selected.lon)

/** 3.4: cards with nothing to show are left out, so «المزيد» counts only real ones. */
private fun hasData(k: String, e: Extras) = when (k) {
    "sea" -> e.sea != null; "tide" -> e.tide != null; "air" -> e.air != null
    "yanbuSea" -> e.yanbuSea != null; "roadYM" -> e.roadYM != null; "station" -> e.observation != null
    "wadis" -> e.wadis.any { it.level > 0 }; "weeks" -> e.weeks.isNotEmpty(); "odds" -> e.odds.isNotEmpty()
    "facts" -> e.verify != null || e.records != null
    "models", "confidence" -> Store.runs[Store.selected.id].orEmpty().any { it.ok }
    else -> true
}

/** 3.3: what is happening now, for the smart order. */
private fun cardContext(f: Forecast, e: Extras): MuznCore.CardContext {
    val now = System.currentTimeMillis()
    val next3 = f.hours.filter { it.time >= now - 1_800_000 && it.time <= now + 3 * 3_600_000 }
    val next12 = f.hours.filter { it.time >= now && it.time <= now + 12 * 3_600_000 }
    return MuznCore.CardContext(
        rainSoon = f.current.precip >= 0.1 || next3.any { it.precip >= 0.2 || it.prob >= 60 },
        warnings = e.liveWarnings.isNotEmpty() || warningsUnknown(e), storm = e.storms.isNotEmpty(),
        lightning = (e.lightningKm ?: Double.MAX_VALUE) <= 50,
        heat = (next12.maxOfOrNull { it.feels } ?: 0.0) >= 43,
        wadiRisk = e.wadis.any { it.level >= 1 }, cyclones = e.cyclones.isNotEmpty(),
        badAir = (e.air?.aqi ?: 0.0) >= MuznCore.badAirIndex)
}

/** 3.3: «أبرز اليوم», three short lines instead of one sentence. */
@Composable
private fun Highlights(f: Forecast, e: Extras) {
    val now = System.currentTimeMillis()
    fun hours(day: Int) = f.hours.filter { Time.dayDiff(it.time) == day && (day > 0 || it.time >= now - 3_600_000) }
    val today = hours(0)
    val (title, hs) = if (today.size >= 6) "أبرز اليوم" to today else "أبرز الغد" to hours(1)
    val warn = e.liveWarnings.firstOrNull()?.event
    val lines = MuznCore.highlights(hs.map { MuznCore.HighlightHour(Time.hourOf(it.time), it.temp, it.precip, it.prob, it.gust, it.uv) },
        hs.maxOfOrNull { e.dustAt(it.time) } ?: 0, warn)
    if (lines.isEmpty()) return
    Card(Modifier.semantics(mergeDescendants = true) {}) {
        Txt(title, 12, T.text2)
        lines.forEach { l ->
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Box(Modifier.size(5.dp).clip(CircleShape).background(T.cyan))
                Txt(l, 14, weight = FontWeight.Medium)
            }
        }
    }
}

@Composable
private fun Facts(e: Extras) {
    e.verify?.let { InfoLineCard(Ico.chart, "دقة توقعنا", it) }
    e.records?.let { InfoLineCard(Ico.calendar, "في مثل هذا اليوم", it) }
}

@Composable
private fun RainCard(f: Forecast, onTab: (Int) -> Unit) {
    val spell = Read.spell(f)
    Card(Modifier.clickable(role = Role.Button) { onTab(2) }) {
        Row(verticalAlignment = Alignment.Top) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Txt(if (spell == null) "الساعات الست القادمة" else "مطر قادم", 12, T.text2)
                Txt(Read.now(f, Store.extra.dustAt(System.currentTimeMillis())), 15, weight = FontWeight.SemiBold)
            }
            spell?.let { Chip(if (it.startMin <= 5) "الآن" else "يقترب") }
        }
        spell?.let { s ->
            val start = System.currentTimeMillis() + s.startMin * 60_000L
            val end = s.durationMin?.let { start + it * 60_000L }
            Steps(if (s.startMin <= 5) 2 else 1, listOf("الآن" to (if (s.startMin <= 5) "يمطر" else "جاف"),
                "يبدأ" to (if (s.startMin <= 5) "بدأ" else "~ " + Fmt.clock(start)), "يتوقف" to (end?.let { "~ " + Fmt.clock(it) } ?: "بعد ٦ ساعات+")))
        }
        Store.extra.satRain?.let { sat ->
            Txt(if (sat) "الأقمار الصناعية ترى مطراً فوقك الآن" else "الأقمار الصناعية لا ترى مطراً فوقك الآن", 12, if (sat) T.rainDeep else T.text2)
        }
    }
}

@Composable
private fun Hourly(f: Forecast) = Card {
    CardTitle("الساعات القادمة", "احتمال المطر")
    Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
        f.futureHours.take(24).forEachIndexed { i, h -> HourCell(h, i == 0) }
    }
}

@Composable
private fun HourCell(h: Hour, first: Boolean) {
    val track = T.empty; val fill = T.rain
    Column(Modifier.width(40.dp).semantics(mergeDescendants = true) { contentDescription = "${Fmt.hour(h.time)}: ${Fmt.t(h.temp)}، ${Fmt.condition(h.code)}، احتمال المطر ${h.prob.roundToInt()}٪" },
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Txt(if (first) "الآن" else Fmt.hour(h.time), 12, T.text2, maxLines = 1)
        WxGlyph(h.code, h.isDay, 26.dp, Store.extra.dustAt(h.time) >= 2)
        Txt(Fmt.t(h.temp), 15, weight = FontWeight.Medium)
        androidx.compose.foundation.Canvas(Modifier.width(6.dp).height(30.dp).clearAndSetSemantics { }) {
            drawRoundRect(track, cornerRadius = androidx.compose.ui.geometry.CornerRadius(3.dp.toPx()))
            val hh = size.height * (h.prob / 100).toFloat()
            drawRoundRect(fill, androidx.compose.ui.geometry.Offset(0f, size.height - hh), androidx.compose.ui.geometry.Size(size.width, hh), androidx.compose.ui.geometry.CornerRadius(3.dp.toPx()))
        }
        Txt("${h.prob.roundToInt()}%", 11, if (h.prob >= 30) T.rainDeep else T.text2)
    }
}

@Composable
private fun Tiles(f: Forecast) {
    val c = f.current; val next = f.futureHours.take(12)
    val hi = MuznCore.heatIndex(c.temp, c.humidity)
    val p = Store.selected
    val ut = f.hours.minByOrNull { abs(it.time - System.currentTimeMillis()) }?.let { app.muzn.data.Api12.utci(it, p.lat, p.lon) }
    val dust = Store.extra.dustAt(System.currentTimeMillis())
    val dustSeries = next.map { h -> Store.extra.dust.minByOrNull { abs(it.time - h.time) }?.dust ?: 0.0 }
    val uv = c.uv
    val uvText = if (uv < 3) "منخفض" else if (uv < 6) "متوسط" else if (uv < 8) "مرتفع" else if (uv < 11) "مرتفع جداً" else "شديد"
    val vis = c.visibility?.let { if (it >= 10_000) "أكثر من ١٠ كم" else if (it >= 1000) "${(it / 1000).toInt()} كم" else "${it.toInt()} م" } ?: "—"
    val nowSec = System.currentTimeMillis() / 1000.0
    val withP = f.futureHours.filter { it.pressure != null }
    val pNow = withP.minByOrNull { abs(it.time / 1000.0 - nowSec) }?.pressure
    val pDelta = MuznCore.pressureChange(withP.map { it.time / 1000.0 }, withP.map { it.pressure }, nowSec, nowSec + 3 * 3600)
    val tiles = listOfNotNull(
        Tile("الرياح", "${c.wind.roundToInt()} كم/س", "هبّات حتى ${c.gust.roundToInt()} · ${Fmt.dir(c.windDir)}", next.map { it.wind }, T.accent),
        Tile("الغبار", MuznCore.dustText(dust), if (dust >= 2) "انتبه على الطرق" else "توقع CAMS", dustSeries, T.dust),
        if (ut != null) Tile("الإحساس الحراري", MuznCore.utciText(MuznCore.utciLevel(ut)), "UTCI ${Fmt.t(ut)} · مع الشمس والرياح",
            next.map { app.muzn.data.Api12.utci(it, p.lat, p.lon) ?: it.feels }, T.orange)
        else Tile("الإجهاد الحراري", MuznCore.heatText(MuznCore.heatLevel(hi)), "مؤشر الحرارة ${Fmt.t(hi)}", next.map { it.feels }, T.orange),
        Tile("الرطوبة", "${c.humidity.roundToInt()}%", "نقطة الندى ${Fmt.t(c.dew)}", next.map { it.humidity }, T.cyan),
        Tile("الأشعة فوق البنفسجية", uvText, "المؤشر ${uv.roundToInt()}", next.map { it.uv }, T.amber),
        Tile("الرؤية", vis, if (next.any { (it.visibility ?: 99_999.0) < 1000 }) "ضباب محتمل" else "خلال ١٢ ساعة", next.map { (it.visibility ?: 20_000.0) / 1000 }, T.text2),
        pNow?.let { Tile("الضغط", "${it.roundToInt()} هـ.ب", pDelta?.let { d -> MuznCore.pressureTrendText(d) + " · " + String.format(Locale.US, "%+.1f خلال ٣ ساعات", d) } ?: "—",
            withP.take(12).map { h -> h.pressure ?: it }, T.accent) },
    )
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        tiles.chunked(2).forEach { row ->
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) { row.forEach { t -> TileView(t, Modifier.weight(1f)) }; if (row.size == 1) Box(Modifier.weight(1f)) }
        }
    }
}

private class Tile(val k: String, val v: String, val d: String, val series: List<Double>, val color: Color)

@Composable
private fun TileView(t: Tile, modifier: Modifier) = Column(modifier.clip(RoundedCornerShape(20.dp)).background(T.card).padding(12.dp)
    .semantics(mergeDescendants = true) { }, verticalArrangement = Arrangement.spacedBy(4.dp)) {
    Txt(t.k, 12, T.text2, maxLines = 1)
    Row(verticalAlignment = Alignment.Bottom) {
        Txt(t.v, 18, weight = FontWeight.SemiBold, modifier = Modifier.weight(1f), maxLines = 1)
        Ltr { Sparkline(t.series, t.color, Modifier.width(52.dp).height(22.dp)) }
    }
    Txt(t.d, 11, T.text2, maxLines = 1)
}

@Composable
private fun BestWindow(f: Forecast) {
    val now = System.currentTimeMillis()
    val hs = f.hours.filter { it.time >= now - 1_800_000 && Time.dayDiff(it.time) <= 1 && Time.hourOf(it.time) >= 6 }
    val oh = hs.map { WxCore.OutingHour(it.time, Time.dayDiff(it.time), it.feels, it.wind, it.gust, it.prob, it.precip, it.lightning, Store.extra.dustAt(it.time)) }
    val w = WxCore.bestWindow(oh) ?: return
    val (label, level) = WxCore.windowLabel(w.score, true)
    val start = hs[w.start].time; val end = hs[w.end].time + 3_600_000
    val reasons = WxCore.windowReasons(oh.subList(w.start, w.end + 1), true)
    Card {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Txt("أفضل وقت للخروج", 12, T.text2)
                Txt((if (Time.dayDiff(start) == 0) "اليوم " else "غداً ") + Fmt.hour(start) + " – " + Fmt.hour(end), 17, weight = FontWeight.SemiBold)
            }
            Chip(label, if (level == 2) T.green else T.accentText, if (level == 2) T.green.copy(alpha = 0.12f) else T.accentSoft)
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) { reasons.forEach { (k, v) -> Cell(k, v, "") } }
    }
}

@Composable
private fun Station(f: Forecast) {
    val o = Store.extra.observation ?: return
    Card {
        CardTitle("قراءة حقيقية من أقرب محطة", Fmt.ago(o.time))
        Txt("${o.name} · ${o.km.roundToInt()} كم", 12, T.text2)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Cell("الحرارة", o.temp?.let { Fmt.t(it) } ?: "—", "النموذج " + Fmt.t(f.current.temp))
            Cell("الرياح", o.windKmh?.let { "${it.roundToInt()} كم/س" } ?: "—", o.windDir?.let { Fmt.dir(it) } ?: "متغيرة")
            Cell("الرؤية", o.visibility ?: "—", o.weather ?: (if (o.temp != null && o.dew != null) "رطوبة ${MuznCore.humidity(o.temp, o.dew).roundToInt()}%" else ""))
        }
    }
}

@Composable
private fun Odds() {
    val odds = Store.extra.odds.filter { it.date >= Time.startOfDay(System.currentTimeMillis()) }.take(7)
    if (odds.isEmpty()) return
    val track = T.empty; val fill = T.rain
    Card {
        CardTitle("الاحتمالات", "${odds[0].members} سيناريو")
        Txt("من ٨ مجموعات عالمية بالوزن نفسه (منها ECMWF وAIFS وGoogle وNOAA): فرصة المطر، ونطاق العظمى المرجّح.", 11, T.text2)
        odds.forEach { d ->
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.semantics(mergeDescendants = true) { }) {
                Txt(Fmt.weekday(d.date), 13, modifier = Modifier.width(58.dp))
                Ltr {
                    androidx.compose.foundation.Canvas(Modifier.weight(1f).height(8.dp).clearAndSetSemantics { }) {
                        drawRoundRect(track, cornerRadius = androidx.compose.ui.geometry.CornerRadius(4.dp.toPx()))
                        drawRoundRect(fill, size = androidx.compose.ui.geometry.Size(maxOf(4.dp.toPx(), size.width * d.rain.toFloat()), size.height), cornerRadius = androidx.compose.ui.geometry.CornerRadius(4.dp.toPx()))
                    }
                }
                Txt("مطر ${MuznCore.percent(d.rain)}%", 12, if (d.rain >= 0.3) T.rainDeep else T.text2, FontWeight.Medium, Modifier.width(66.dp))
                Txt("${d.tLo.roundToInt()}–${d.tHi.roundToInt()}°", 12, T.text2, modifier = Modifier.width(48.dp))
            }
        }
    }
}

@Composable
private fun Days(f: Forecast) {
    val ds = f.futureDays.take(10)
    val lo = ds.minOfOrNull { it.tMin } ?: 0.0; val hi = ds.maxOfOrNull { it.tMax } ?: 1.0
    Card {
        CardTitle("١٠ أيام")
        ds.forEach { d ->
            Row(Modifier.height(46.dp).semantics(mergeDescendants = true) { contentDescription = "${Fmt.weekday(d.date)} ${Fmt.hijriShort(d.date)}: ${Fmt.condition(d.code)}، العظمى ${Fmt.t(d.tMax)}، الصغرى ${Fmt.t(d.tMin)}" },
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Column(Modifier.width(80.dp)) {
                    Txt(Fmt.weekday(d.date), 14, maxLines = 1)
                    Txt(Fmt.hijriShort(d.date), 10, T.text2, maxLines = 1)
                }
                WxGlyph(d.code, true, 24.dp)
                Txt(if (d.prob >= 20) "${d.prob.roundToInt()}%" else "", 11, T.rainDeep, modifier = Modifier.width(32.dp))
                Txt(Fmt.t(d.tMin), 14, T.text2, modifier = Modifier.width(32.dp))
                Ltr { RangeBar(d.tMin, d.tMax, lo, hi, Modifier.weight(1f)) }
                Txt(Fmt.t(d.tMax), 14, weight = FontWeight.Medium, modifier = Modifier.width(32.dp))
            }
        }
    }
}

@Composable
private fun Season() {
    val c = Time.cal(System.currentTimeMillis())
    val s = MuznCore.season(c.get(Calendar.MONTH) + 1, c.get(Calendar.DAY_OF_MONTH))
    Card {
        val now = System.currentTimeMillis()
        Txt(listOf(Fmt.longDate(now), Fmt.hijri(now)).filter { it.isNotEmpty() }.joinToString(" · "), 12, T.text2)
        Row(verticalAlignment = Alignment.CenterVertically) {
            Txt("نحن في " + s.season.name, 17, weight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
            Chip("اليوم ${s.dayIndex} من ${s.season.days}", T.accentText, T.accentSoft)
        }
        Txt(s.season.note, 13, T.text2)
        Txt("يبدأ ${s.next.name} بعد ${s.daysToNext} يوماً · تقويم شعبي تقريبي", 11, T.text2)
    }
}

@Composable
private fun ModelsCard(onModels: () -> Unit) {
    val runs = (Store.runs[Store.selected.id] ?: emptyList()).filter { it.ok }
    val (share, wet) = MuznCore.agreement(runs.map { it.rain24 }) ?: return
    val agree = (share * runs.size).roundToInt()
    Card(Modifier.clickable(role = Role.Button, onClick = onModels)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Txt("ثقة التوقع", 12, T.text2)
                Txt(MuznCore.confidenceText(share), 17, weight = FontWeight.SemiBold)
                Txt("$agree من ${runs.size} نماذج ${if (wet) "تتوقع مطراً" else "لا تتوقع مطراً"} خلال ٢٤ ساعة", 12, T.text2)
            }
            Icon(Ico.chevron, null, Modifier.size(18.dp), tint = T.text2)
        }
    }
}

@Composable
private fun Footer(f: Forecast) {
    val ctx = LocalContext.current
    Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Txt("الإنذارات الرسمية: المركز الوطني للأرصاد", 13, T.accentText, FontWeight.Medium,
            Modifier.clickable(role = Role.Button) { runCatching { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://www.ncm.gov.sa/"))) } }.padding(6.dp))
        Txt("آخر تحديث ${Fmt.ago(f.fetchedAt)} · Open-Meteo · CAMS · EUMETSAT · NCM · aviationweather.gov · GDACS", 11, T.text2)
        Spacer(Modifier.height(4.dp))
    }
}

