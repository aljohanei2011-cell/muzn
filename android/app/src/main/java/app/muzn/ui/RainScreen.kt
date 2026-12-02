package app.muzn.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import app.muzn.core.WxCore
import app.muzn.data.Fmt
import app.muzn.data.Forecast
import app.muzn.data.Read
import app.muzn.data.Store
import java.util.Locale
import kotlin.math.roundToInt

/** "المطر": the next six hours in 15-minute steps (or the next day's chances), the spell's path, and details. */
@Composable
fun RainScreen(onAlerts: () -> Unit) {
    val f = Store.forecast
    Column(Modifier.fillMaxSize().background(T.bg).verticalScroll(rememberScrollState()).statusBarsPadding().padding(horizontal = 16.dp).padding(top = 12.dp, bottom = 110.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Txt("تتبّع المطر", 26, weight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
            Txt(Store.selected.name, 13, T.text2, maxLines = 1)
        }
        if (f == null) return@Column
        Chart(f)
        Path(f)
        Details(f)
        PastRain()
        val on = Store.settings.alerts && Store.settings.rain
        Row(Modifier.fillMaxWidth().heightIn(min = 52.dp).clip(CircleShape).background(T.hero).clickable(role = Role.Button, onClick = onAlerts),
            horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically) {
            Icon(Ico.bell, null, Modifier.size(18.dp), tint = Color.White)
            Txt(if (on) "  تنبيه المطر مفعّل" else "  نبّهني عند اقتراب المطر", 15, Color.White, FontWeight.Medium)
        }
    }
}

@Composable
private fun Chart(f: Forecast) {
    var mode by remember { mutableIntStateOf(0) }
    val now = System.currentTimeMillis()
    val q = f.quarters.filter { it.time >= now - 450_000 }.take(24).map { it.time to it.precip * 4 }
        .ifEmpty { f.futureHours.take(6).map { it.time to it.precip } }
    val probs = f.futureHours.take(24)
    val values = if (mode == 0) q.map { it.second } else probs.map { it.prob }
    val peak = values.indices.maxByOrNull { values[it] }?.takeIf { values[it] > 0.05 }
    val total = q.sumOf { it.second / 4 }
    Card(padding = 16.dp) {
        Row(verticalAlignment = Alignment.Top) {
            Column(Modifier.weight(1f)) {
                Txt(if (mode == 0) "المطر في الساعات الست القادمة" else "احتمال المطر خلال ٢٤ ساعة", 12, T.text2)
                Txt(if (mode == 0) String.format(Locale.US, "%.1f مم", total) else "${(values.maxOrNull() ?: 0.0).roundToInt()}%", 28, weight = FontWeight.SemiBold)
                peak?.let { Txt((if (mode == 0) "أغزر لحظة " else "أعلى احتمال ") + Fmt.clock(if (mode == 0) q[it].first else probs[it].time), 12, T.rainDeep) }
            }
            Segmented(listOf("الكمية", "الاحتمال"), mode) { mode = it }
        }
        Ltr {
            Column {
                Bars(values, if (mode == 0) maxOf(4.0, values.maxOrNull() ?: 0.0) else 100.0, Modifier.fillMaxWidth().height(140.dp), peak)
                Row(Modifier.fillMaxWidth().padding(top = 6.dp)) {
                    Txt("الآن", 11, T.text2); Box(Modifier.weight(1f)); Txt(if (mode == 0) "+٣ س" else "+١٢ س", 11, T.text2); Box(Modifier.weight(1f)); Txt(if (mode == 0) "+٦ س" else "+٢٤ س", 11, T.text2)
                }
            }
        }
    }
}

private class Step(val title: String, val time: String, val detail: String, val done: Boolean)

@Composable
private fun Path(f: Forecast) {
    val s = Read.spell(f)
    val steps = if (s == null) {
        val wet = f.futureHours.firstOrNull { it.precip >= 0.2 && it.prob >= 30 }
        listOf(Step("لا مطر في الساعات الست القادمة", "الآن", "السماء " + Fmt.condition(f.current.code), true),
            Step(if (wet == null) "لا مطر متوقع في الأيام القادمة" else "أقرب فرصة مطر", wet?.let { Fmt.weekday(it.time) + " " + Fmt.hour(it.time) } ?: "—",
                wet?.let { "احتمال ${it.prob.roundToInt()}%" } ?: "", false))
    } else {
        val start = System.currentTimeMillis() + s.startMin * 60_000L
        val raining = s.startMin <= 5
        listOf(Step(if (raining) "يمطر الآن" else "جاف الآن", "الآن", Fmt.condition(f.current.code), true),
            Step(if (raining) "بدأ المطر" else "يبدأ المطر", if (raining) "بدأ" else "~ " + Fmt.clock(start),
                WxCore.rainKind(s.peakMMh, true) + String.format(Locale.US, "، حتى %.1f مم/س", s.peakMMh), raining),
            s.durationMin?.let { Step("يتوقف", "~ " + Fmt.clock(start + it * 60_000L), "بعد " + WxCore.span(it, true), false) }
                ?: Step("مستمر", "+٦ س", "يستمر بعد نهاية الساعات الست", false))
    }
    val darkC = T.hero; val emptyC = T.empty
    Card(padding = 16.dp) {
        CardTitle("مسار المطر")
        steps.forEachIndexed { i, st ->
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    Box(Modifier.size(22.dp).clip(CircleShape).background(if (st.done) darkC else emptyC), contentAlignment = Alignment.Center) {
                        if (st.done) Txt("✓", 11, Color.White, FontWeight.Bold)
                    }
                    if (i < steps.size - 1) Box(Modifier.width(2.dp).height(30.dp).background(if (st.done && steps[i + 1].done) darkC else emptyC))
                }
                Column(Modifier.weight(1f)) {
                    Row { Txt(st.title, 14, weight = FontWeight.SemiBold, modifier = Modifier.weight(1f)); Txt(st.time, 12, T.text2) }
                    Txt(st.detail, 12, T.text2)
                }
            }
        }
    }
}

@Composable
private fun Details(f: Forecast) {
    val next6 = f.futureHours.take(6)
    val lightning = next6.maxOfOrNull { it.lightning } ?: 0
    val gust = next6.maxOfOrNull { it.gust } ?: f.current.gust
    val hail = next6.any { it.code == 96 || it.code == 99 }
    val now = System.currentTimeMillis()
    val past = f.hours.filter { it.time <= now && it.time > now - 86_400_000 }.sumOf { it.precip }
    val rows = listOf(
        Triple("احتمال البرق", listOf("لا يوجد", "منخفض", "متوسط", "مرتفع")[lightning], if (lightning >= 2) T.orange else T.text),
        Triple("أقوى هبّة", "${gust.roundToInt()} كم/س", if (gust >= 50) T.orange else T.text),
        Triple("البَرَد", if (hail) "محتمل" else "غير متوقع", if (hail) T.orange else T.green),
        Triple("كم نزل آخر ٢٤ ساعة", String.format(Locale.US, "%.1f مم (تقدير النموذج)", past), T.text),
    )
    Card(padding = 16.dp) {
        rows.forEachIndexed { i, (k, v, c) ->
            Row(Modifier.fillMaxWidth().height(34.dp), verticalAlignment = Alignment.CenterVertically) {
                Txt(k, 13, T.text2, modifier = Modifier.weight(1f)); Txt(v, 13, c, FontWeight.SemiBold)
            }
            if (i < rows.size - 1) HorizontalDivider(color = T.card2)
        }
    }
}

@Composable
private fun PastRain() {
    val d = Store.extra.pastDay ?: return; val w = Store.extra.pastWeek ?: return
    Card {
        CardTitle("كم نزل من المطر", "تقدير النموذج")
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Cell("آخر ٢٤ ساعة", if (d < 0.1) "لا شيء" else String.format(Locale.US, "%.1f مم", d), "")
            Cell("آخر ٧ أيام", if (w < 0.1) "لا شيء" else String.format(Locale.US, "%.1f مم", w), "")
        }
        Txt("تقدير من تحليل النموذج لموقعك، وليس قياس محطة.", 11, T.text2)
    }
}
