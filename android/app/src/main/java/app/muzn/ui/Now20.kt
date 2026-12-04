package app.muzn.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import app.muzn.core.Muzn20
import app.muzn.data.Api
import app.muzn.data.Extras
import app.muzn.data.Fmt
import app.muzn.data.Forecast
import app.muzn.data.Place
import app.muzn.data.Store
import app.muzn.data.Time
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.util.Calendar
import java.util.TimeZone
import kotlin.math.roundToInt

/** Muzn 2.0 cards: prayer times, activities, garden, solar, moon. */
object Day20 {
    /** Today's prayer times as epoch millis (Umm al-Qura; Isha +120 min in Ramadan). */
    fun prayers(p: Place, now: Long = System.currentTimeMillis()): List<Long> {
        val c = Time.cal(now)
        val ramadan = runCatching {
            android.icu.util.IslamicCalendar().apply {
                calculationType = android.icu.util.IslamicCalendar.CalculationType.ISLAMIC_UMALQURA; timeInMillis = now
            }.get(android.icu.util.Calendar.MONTH) == 8
        }.getOrDefault(false)
        val tz = TimeZone.getDefault().getOffset(now) / 3_600_000.0
        val start = Time.startOfDay(now)
        return Muzn20.prayerTimes(c.get(Calendar.YEAR), c.get(Calendar.MONTH) + 1, c.get(Calendar.DAY_OF_MONTH), p.lat, p.lon, tz, ramadan)
            .map { start + it * 60_000L }
    }

    fun moonNow(now: Long = System.currentTimeMillis()) = Muzn20.moon(now / 86_400_000.0 + 2440587.5)

    fun actHours(f: Forecast, e: Extras): List<Muzn20.ActHour> = f.futureHours.take(48).map {
        Muzn20.ActHour(Time.hourOf(it.time), it.temp, it.humidity, it.precip, it.prob, it.wind, it.gust, it.code, e.dustAt(it.time), it.isDay)
    }

}

@Composable
fun PrayerCard(f: Forecast) = Card {
    val p = Store.selected
    val now = System.currentTimeMillis()
    val times = Day20.prayers(p, now)
    val next = times.indexOfFirst { it > now }.takeIf { it >= 0 }
    CardTitle("مواقيت الصلاة", next?.let { "${Muzn20.prayerNames[it]} بعد ${app.muzn.core.WxCore.span(((times[it] - now) / 60_000).toInt(), true)}" })
    times.forEachIndexed { i, t ->
        val h = f.hours.minByOrNull { kotlin.math.abs(it.time - t) }
        val isNext = i == next
        Row(Modifier.fillMaxWidth().heightIn(min = 36.dp).clip(RoundedCornerShape(10.dp))
            .background(if (isNext) T.accentSoft else androidx.compose.ui.graphics.Color.Transparent).padding(horizontal = 8.dp)
            .semantics(mergeDescendants = true) { contentDescription = "${Muzn20.prayerNames[i]} ${Fmt.clock(t)}" + (h?.let { "، ${Fmt.t(it.temp)}" } ?: "") },
            verticalAlignment = Alignment.CenterVertically) {
            Txt(Muzn20.prayerNames[i], 14, if (isNext) T.accentText else T.text, if (isNext) FontWeight.SemiBold else FontWeight.Normal, Modifier.weight(1f))
            if (h != null) {
                WxGlyph(h.code, h.isDay, 18.dp)
                Txt(" " + Fmt.t(h.temp), 13, T.text2, modifier = Modifier.padding(end = 12.dp))
            }
            Txt(Fmt.clock(t), 14, if (isNext) T.accentText else T.text, FontWeight.Medium)
        }
    }
    Txt("تقويم أم القرى، محسوبة على جهازك لموقع ${p.name}.", 11, T.text2)
}

@Composable
fun ActivitiesCard(f: Forecast, e: Extras) {
    val acts = Muzn20.activities(Day20.actHours(f, e), Day20.moonNow().second)
    if (acts.isEmpty()) return
    Card {
        val c = f.current
        val w = Muzn20.wbgt(c.temp, c.humidity); val wl = Muzn20.wbgtLevel(w)
        CardTitle("الأنشطة", "الإجهاد الحراري ${w.roundToInt()}° · ${Muzn20.wbgtNames[wl]}")
        acts.forEach { a ->
            Row(Modifier.fillMaxWidth().heightIn(min = 44.dp).semantics(mergeDescendants = true) {
                contentDescription = "${a.name}: ${Muzn20.levelNames[a.level]}، ${a.reason}"
            }, verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(10.dp).clip(CircleShape).background(levelColor(3 - a.level)))
                Column(Modifier.weight(1f).padding(start = 10.dp)) {
                    Txt(a.name, 14, weight = FontWeight.Medium)
                    Txt(a.reason, 12, T.text2)
                }
                Txt(Muzn20.levelNames[a.level], 13, levelColor(3 - a.level), FontWeight.SemiBold)
            }
        }
        Txt("الإجهاد الحراري (WBGT) تقدير في الظل من الحرارة والرطوبة، وهو أدق من «المحسوسة» للرياضة والعمل في الخارج.", 11, T.text2)
    }
}

private val gardenCache = mutableStateMapOf<String, Pair<Long, Pair<Double, Double?>>>()

/** Today's evaporation (mm) and topsoil moisture, fetched once an hour per place (a failure hides the card). */
private suspend fun gardenData(p: Place): Pair<Double, Double?>? = withContext(Dispatchers.IO) {
    runCatching {
        val q = Api.ll(p.lat, p.lon); q["hourly"] = "et0_fao_evapotranspiration,soil_moisture_0_to_1cm"; q["forecast_days"] = "1"
        val h = JSONObject(Api.text(Api.url("https://api.open-meteo.com/v1/forecast", q))).getJSONObject("hourly")
        val et0 = h.getJSONArray("et0_fao_evapotranspiration").let { a -> (0 until a.length()).sumOf { a.optDouble(it, 0.0).takeIf { v -> !v.isNaN() } ?: 0.0 } }
        val soil = h.getJSONArray("soil_moisture_0_to_1cm").let { a ->
            val i = Time.hourOf(System.currentTimeMillis()).coerceAtMost(a.length() - 1); a.optDouble(i).takeIf { !it.isNaN() }
        }
        et0 to soil
    }.getOrNull()
}

@Composable
fun GardenCard(f: Forecast) {
    val p = Store.selected
    val cached = gardenCache[p.id]
    LaunchedEffect(p.id) {
        if (cached == null || System.currentTimeMillis() - cached.first > 3_600_000) gardenData(p)?.let { gardenCache[p.id] = System.currentTimeMillis() to it }
    }
    val (et0, soil) = gardenCache[p.id]?.second ?: return
    val rain48 = f.futureHours.take(48).sumOf { it.precip }
    InfoLineCard(Ico.rain, "الحديقة", Muzn20.garden(rain48, et0, soil) + (soil?.let { " · رطوبة التربة ${(it * 100).roundToInt()}٪" } ?: ""))
}

@Composable
fun SolarCard(f: Forecast) {
    val kwp = Store.settings.solarKWp
    if (kwp <= 0) return
    Card {
        CardTitle("الطاقة الشمسية", "نظام $kwp ك.و")
        val days = (0..2).map { d -> f.hours.filter { Time.dayDiff(it.time) == d }.mapNotNull { it.sw } }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            listOf("اليوم", "غداً", "بعد غد").forEachIndexed { i, label ->
                if (days[i].isNotEmpty()) Cell(label, String.format(java.util.Locale.US, "%.1f", Muzn20.solarKWh(days[i], kwp)), "ك.و.س")
            }
        }
        Txt("تقدير من الإشعاع المتوقع بكفاءة ٨٠٪. الغبار على الألواح يقلل الإنتاج.", 11, T.text2)
    }
}

@Composable
fun MoonCard(f: Forecast) = Card {
    val (phase, lit) = Day20.moonNow()
    val p = Store.selected
    val t = Day20.prayers(p)
    CardTitle("القمر والشمس", Muzn20.moonName(phase))
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Cell("الإضاءة", "${(lit * 100).roundToInt()}٪", Muzn20.moonName(phase))
        Cell("الشروق", Fmt.clock(t[1]), "")
        Cell("الغروب", Fmt.clock(t[4]), "")
        Cell("طول النهار", app.muzn.core.WxCore.span(((t[4] - t[1]) / 60_000).toInt(), true), "")
    }
}


@Composable
fun CampAndHealthCard(f: Forecast) {
    val prefs = androidx.compose.runtime.remember { Store.sharedPrefs() }
    androidx.compose.runtime.LaunchedEffect(Store.selected.id, Store.extra.pastDay) {
        app.muzn.data.FieldAndLogStore.init(prefs)
        Store.extra.pastDay?.takeIf { it >= 0.5 }?.let {
            app.muzn.data.FieldAndLogStore.recordRain(prefs, Store.selected.id, Store.selected.name, it)
        }
    }
    val dustLvl = Store.extra.dustAt(System.currentTimeMillis())
    val allergy = app.muzn.core.MuznCore.allergyAdvisory(dustLvl * 28.0, dustLvl * 85.0, dustLvl)
    val nightHours = f.futureHours.take(18).filter { !it.isDay }
    val dawnMin = nightHours.minOfOrNull { it.temp } ?: f.current.temp
    val nightWindDir = nightHours.firstOrNull()?.let { Fmt.dir(it.windDir) } ?: Fmt.dir(f.current.windDir)
    val dewNote = app.muzn.core.MuznCore.dewCondensationAlert(dawnMin, f.current.dew)
    val logs = app.muzn.data.FieldAndLogStore.rainLogs

    Card {
        CardTitle("مرصد البر والصحة", "تحديث حي")
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Cell("صغرى الفجر", Fmt.t(dawnMin), "المخيم")
            Cell("رياح الليل", nightWindDir, "اتجاه الرواق")
            Cell("أيام ممطرة", "${maxOf(1, logs.size)}", String.format(java.util.Locale.US, "%.0f مم مسجلة", logs.sumOf { it.mm }))
        }
        Txt(dewNote, 12, T.cyan, FontWeight.Medium)
        androidx.compose.material3.HorizontalDivider(color = T.card2)
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            val dotColor = listOf(T.green, T.amber, T.orange, T.red)[allergy.first.coerceIn(0, 3)]
            Box(Modifier.size(10.dp).clip(CircleShape).background(dotColor))
            Column(Modifier.weight(1f)) {
                Txt(allergy.second, 13, weight = FontWeight.SemiBold)
                Txt(allergy.third, 11, T.text2)
            }
        }
    }
}
