package app.muzn.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import app.muzn.core.MuznCore
import app.muzn.data.AirNow
import app.muzn.data.Extras
import app.muzn.data.Fmt
import app.muzn.data.Forecast
import app.muzn.data.SeaNow
import app.muzn.data.Store
import java.util.Locale
import kotlin.math.roundToInt

@Composable
private fun verdictColor(level: Int): Color = when (level) { 0 -> T.green; 1 -> Color(0xFFB7791F); else -> T.red }

/** 3.4: camping today, from the next 12 hours, official warnings, wadis and storms. */
@Composable
fun BarrCard(f: Forecast, e: Extras, unknown: Boolean) = Card {
    val next = f.futureHours.take(12)
    val v = MuznCore.barrVerdict(next.maxOfOrNull { it.prob } ?: 0.0, maxOf(f.current.gust, next.maxOfOrNull { it.gust } ?: 0.0),
        maxOf(f.current.temp, next.maxOfOrNull { it.temp } ?: 0.0), next.maxOfOrNull { e.dustAt(it.time) } ?: 0,
        e.liveWarnings.maxOfOrNull { it.level } ?: 0, e.wadis.maxOfOrNull { it.level } ?: 0, e.storms.any { it.minutes != null || it.km <= 50 })
    CardTitle("قرار البر اليوم", "١٢ ساعة")
    // 3.5: never "fine" before the dust and warnings have arrived.
    if (Store.loading && e.dust.isEmpty() && v.level == 0) {
        Txt("نجمع بيانات الغبار والإنذارات…", 15, T.text2)
        return@Card
    }
    Txt(v.title, 22, verdictColor(v.level), FontWeight.Bold)
    Txt(v.why, 13, T.text2)
    if (e.dust.isEmpty()) Txt("بيانات الغبار غير متاحة الآن.", 12, weight = FontWeight.Medium)
    if (unknown) Txt("لم نتمكن من التحقق من الإنذارات الرسمية الآن.", 12, weight = FontWeight.Medium)
    Txt("قرار إرشادي من الطقس، لا يغني عن إنذارات الأرصاد وحالة الأودية.", 11, T.text2)
}

/** Share of the models that agree on rain in the next 24 hours. */
@Composable
fun ConfidenceStrip() {
    val runs = Store.runs[Store.selected.id].orEmpty().filter { it.ok }
    val (share, wet) = MuznCore.agreement(runs.map { it.rain24 }) ?: return
    Card {
        CardTitle("شريط ثقة النماذج", MuznCore.confidenceText(share))
        Ltr {
            Box(Modifier.fillMaxWidth().height(10.dp).clip(CircleShape).background(T.empty)) {
                Box(Modifier.fillMaxWidth(share.toFloat().coerceIn(0f, 1f)).height(10.dp).clip(CircleShape).background(Brush.horizontalGradient(listOf(T.cyan, T.gold))))
            }
        }
        Txt("${(share * 100).roundToInt()}٪ اتفاق بين ${runs.size} نماذج على ${if (wet) "المطر" else "عدم المطر"} خلال ٢٤ ساعة", 12, T.text2)
    }
}

@Composable
fun AirCard(air: AirNow) = Card {
    CardTitle("جودة الهواء", "CAMS")
    Txt("${MuznCore.airLabel(air.aqi)} · المؤشر الأوروبي ${air.aqi.roundToInt()}", 17, weight = FontWeight.SemiBold)
    Txt(listOfNotNull(air.pm25?.let { "PM2.5 ${it.roundToInt()}" }, air.pm10?.let { "PM10 ${it.roundToInt()}" }, air.dust?.let { "الغبار ${it.roundToInt()} ميكروغرام" }).joinToString(" · "), 12, T.text2)
}

@Composable
fun YanbuSeaCard(sea: SeaNow, wind: Double?) = Card {
    CardTitle("بحر ينبع", "Open-Meteo Marine")
    Txt("البحر " + MuznCore.seaState(sea.wave), 17, weight = FontWeight.SemiBold)
    Txt(listOfNotNull(String.format(Locale.US, "الموج %.1f م", sea.wave), sea.water?.let { "الماء " + Fmt.t(it) }, wind?.let { "رياح البحر حتى ${it.roundToInt()} كم/س" }).joinToString(" · "), 12, T.text2)
}

@Composable
fun RoadYMCard(road: MuznCore.Verdict) = Card {
    CardTitle("طريق ينبع والمدينة", "الآن")
    Txt(road.title, 17, verdictColor(road.level), FontWeight.SemiBold)
    Txt(road.why, 12, T.text2)
    Txt("من طقس النقاط الثلاث فقط، لا يغني عن إنذارات الأرصاد وحالة الأودية.", 10, T.text2)
}
