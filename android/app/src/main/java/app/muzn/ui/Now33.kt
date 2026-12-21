package app.muzn.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import app.muzn.core.MuznCore
import app.muzn.data.Forecast
import app.muzn.data.Store
import app.muzn.data.Time
import java.util.Locale
import kotlin.math.max
import kotlin.math.roundToInt

/** 3.3: rain bars and wind/gust lines for the next 24 hours. */
@Composable
fun RainWindCard(f: Forecast) = Card {
    val now = System.currentTimeMillis()
    val hs = f.hours.filter { it.time >= now - 1_800_000 }.take(24)
    if (hs.size < 2) return@Card
    CardTitle("المطر والرياح", "٢٤ ساعة")
    val total = hs.sumOf { it.precip }
    if (hs.any { it.precip >= 0.1 }) {
        Txt("المطر (مم)", 11, T.text2)
        val top = max(1.0, hs.maxOf { it.precip })
        Ltr {
            Canvas(Modifier.fillMaxWidth().height(80.dp).semantics { contentDescription = "المطر خلال ٢٤ ساعة، المجموع ${String.format(Locale.US, "%.1f", total)} مم" }) {
                val w = size.width / hs.size
                hs.forEachIndexed { i, h ->
                    val bh = (h.precip / top * size.height).toFloat()
                    if (bh > 0f) drawRoundRect(T.cyan, Offset(i * w + w * 0.15f, size.height - bh), Size(w * 0.7f, bh), CornerRadius(3f, 3f))
                }
            }
        }
        Ltr { HourLabels(hs.map { it.time }) }
    } else Txt("لا مطر متوقع خلال ٢٤ ساعة.", 13, T.text2)
    Row(Modifier.fillMaxWidth().padding(top = 6.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Legend(T.gold, "الرياح"); Legend(T.red, "الهبات")
        Box(Modifier.weight(1f)); Txt("كم/س", 11, T.text2)
    }
    val top = max(20.0, hs.maxOf { it.gust })
    Ltr {
        Canvas(Modifier.fillMaxWidth().height(80.dp).semantics {
            contentDescription = "الرياح حتى ${hs.maxOf { it.wind }.roundToInt()} والهبات حتى ${hs.maxOf { it.gust }.roundToInt()} كم/س"
        }) {
            fun line(v: List<Double>) = Path().apply {
                v.forEachIndexed { i, x ->
                    val px = i * size.width / (v.size - 1); val py = size.height - (x / top * size.height).toFloat()
                    if (i == 0) moveTo(px, py) else lineTo(px, py)
                }
            }
            drawPath(line(hs.map { it.wind }), T.gold, style = Stroke(width = 2.dp.toPx()))
            drawPath(line(hs.map { it.gust }), T.red, style = Stroke(width = 1.5.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(10f, 8f))))
        }
    }
    Ltr { HourLabels(hs.map { it.time }) }
}

@Composable
private fun HourLabels(times: List<Long>) = Row(Modifier.fillMaxWidth()) {
    times.forEachIndexed { i, t ->
        Box(Modifier.weight(1f), contentAlignment = Alignment.Center) { if (i % 6 == 0) Txt("${Time.hourOf(t)}", 10, T.text2, maxLines = 1) }
    }
}

@Composable
private fun Legend(c: Color, t: String) = Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
    Box(Modifier.width(14.dp).height(3.dp).clip(CircleShape).background(c)); Txt(t, 11, T.text2)
}

/** 3.3: first-run interests; the cards of the ones left off are hidden (all can be shown again in Settings). */
@Composable
fun InterestsDialog() {
    var picked by remember { mutableStateOf(MuznCore.interestCards.map { it.key }.toSet()) }
    fun finish(apply: Boolean) {
        val cur = Store.settings
        Store.updateSettings(cur.copy(onboarded = true, hiddenCards = if (apply) cur.hiddenCards + MuznCore.hiddenForInterests(picked) else cur.hiddenCards))
    }
    Dialog(onDismissRequest = {}, properties = DialogProperties(dismissOnBackPress = false, dismissOnClickOutside = false)) {
        Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(26.dp)).background(T.card).padding(20.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Txt("أهلاً بك في مُزن", 18, weight = FontWeight.SemiBold)
            Txt("ماذا يهمك؟ نعرض في «الآن» بطاقات ما تختاره فقط. الأساسيات تظهر دائماً، وتقدر تغيّر هذا لاحقاً من الإعدادات.", 13, T.text2)
            MuznCore.interestCards.forEach { i ->
                Row(Modifier.fillMaxWidth().heightIn(min = 48.dp), verticalAlignment = Alignment.CenterVertically) {
                    Txt(i.name, 15, modifier = Modifier.weight(1f))
                    Switch(i.key in picked, { on -> picked = if (on) picked + i.key else picked - i.key },
                        colors = SwitchDefaults.colors(checkedTrackColor = T.accent, checkedThumbColor = Color.White))
                }
            }
            Row(Modifier.fillMaxWidth().padding(top = 8.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Txt("تخطي", 15, T.accentText, FontWeight.SemiBold, Modifier.weight(1f).heightIn(min = 48.dp).clip(CircleShape)
                    .clickable(role = Role.Button) { finish(false) }.padding(vertical = 13.dp))
                Txt("ابدأ", 15, Color.White, FontWeight.SemiBold, Modifier.weight(1f).heightIn(min = 48.dp).clip(CircleShape).background(T.accent)
                    .clickable(role = Role.Button) { finish(true) }.padding(vertical = 13.dp))
            }
        }
    }
}
