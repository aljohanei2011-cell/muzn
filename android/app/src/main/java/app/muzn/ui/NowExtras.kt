package app.muzn.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import app.muzn.core.MuznCore
import app.muzn.data.Cyclone
import app.muzn.data.Fmt
import app.muzn.data.SeaNow
import app.muzn.data.StormNow
import app.muzn.data.WadiRisk
import app.muzn.data.Warning
import app.muzn.data.WeekOutlook
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.roundToInt

// Muzn 1.2 cards on the "الآن" screen.

fun warnColor(level: Int) = if (level >= 3) Color(0xFFE5484D) else if (level == 2) Color(0xFFF08A1F) else Color(0xFFE8B500)

/** 3.4: the feed could not be read: say so instead of looking like "no warnings". */
@Composable
private fun WarningsUnknown() {
    val ctx = androidx.compose.ui.platform.LocalContext.current
    Card(Modifier.clickable(role = Role.Button) {
        runCatching { ctx.startActivity(android.content.Intent(android.content.Intent.ACTION_VIEW, android.net.Uri.parse("https://www.ncm.gov.sa/"))) }
    }) {
        Txt("تعذّر التحقق من الإنذارات الرسمية", 14, weight = FontWeight.SemiBold)
        Txt("قد يوجد إنذار لم يصلنا. افتح موقع المركز الوطني للأرصاد.", 12, T.text2)
    }
}

@Composable
fun WarningsCard(warnings: List<Warning>, unknown: Boolean = false) {
    val w = warnings.firstOrNull() ?: run { if (unknown) WarningsUnknown(); return }
    var open by remember { mutableStateOf(false) }
    val c = warnColor(w.level)
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(20.dp)).background(c.copy(alpha = 0.14f)).border(1.dp, c.copy(alpha = 0.5f), RoundedCornerShape(20.dp))
        .clickable(role = Role.Button) { open = !open }.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Txt("⚠", 20, c)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Txt("إنذار ${w.levelName}: ${w.event}", 15, weight = FontWeight.SemiBold)
                Txt("حتى ${Fmt.weekday(w.expires)} ${Fmt.clock(w.expires)}" + (if (warnings.size > 1) " · و${warnings.size - 1} إنذار آخر" else ""), 12, T.text2)
            }
            Txt(if (open) "▴" else "▾", 14, T.text2)
        }
        if (open) {
            warnings.forEach { x ->
                Column(Modifier.padding(vertical = 4.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    Txt("${x.levelName} · ${x.event}", 13, warnColor(x.level), FontWeight.SemiBold)
                    if (x.detail.isNotEmpty()) Txt(x.detail, 12)
                    Txt(x.area, 11, T.text2)
                    Txt("من ${Fmt.weekday(x.onset)} ${Fmt.clock(x.onset)} إلى ${Fmt.weekday(x.expires)} ${Fmt.clock(x.expires)}", 11, T.text2)
                }
            }
            Txt("المصدر: المركز الوطني للأرصاد (CC BY 4.0)", 10, T.text2)
        }
    }
}

@Composable
private fun IconLine(icon: String, color: Color, title: String, sub: String) = Card {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Txt(icon, 22, color)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Txt(title, 15, weight = FontWeight.SemiBold)
            Txt(sub, 12, T.text2)
        }
    }
}

@Composable
fun StormCard(storms: List<StormNow>) {
    val s = storms.firstOrNull { it.minutes != null } ?: storms.firstOrNull { it.km <= 80 } ?: return
    val title = s.minutes?.let { m -> if (m <= 10) "عاصفة رعدية فوقك أو قريبة جداً" else "عاصفة رعدية تتجه نحوك · نحو $m دقيقة" } ?: "خلية رعدية قريبة منك"
    IconLine("⛈", Color(0xFFF08A1F), title, "على بعد ${s.km.roundToInt()} كم · تتحرك نحو ${Fmt.dir(s.dir)} ${s.speedKmh.roundToInt()} كم/س · رصد الأقمار الصناعية")
}


@Composable
fun CyclonesCard(cyclones: List<Cyclone>) {
    val c = cyclones.firstOrNull() ?: return
    IconLine("🌀", if (c.level == "أحمر") T.red else Color(0xFFF08A1F), "إعصار ${c.name} · على بعد ${c.km.roundToInt()} كم",
        listOf(c.severity, if (c.country.isEmpty()) "" else "قرب ${c.country}", "تنبيه ${c.level} · GDACS").filter { it.isNotEmpty() }.joinToString(" · "))
}

@Composable
fun WeeksCard(weeks: List<WeekOutlook>) {
    if (weeks.isEmpty()) return
    val f = SimpleDateFormat("d MMM", Fmt.ar)
    Card {
        CardTitle("الأسابيع القادمة", "ECMWF")
        weeks.take(5).forEach { w ->
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Txt("أسبوع " + f.format(Date(w.start)), 12, weight = FontWeight.SemiBold, modifier = Modifier.width(84.dp), maxLines = 1)
                Txt(MuznCore.weekSentence(w.tempAnomaly, w.rainAnomaly), 12, T.text2, modifier = Modifier.weight(1f))
            }
        }
        Txt("مقارنة بالمعتاد لهذه الأسابيع؛ اتجاه عام وليس توقعاً يومياً.", 10, T.text2)
    }
}

@Composable
fun SeaCard(sea: SeaNow) = IconLine("🌊", T.cyan, "البحر " + MuznCore.seaState(sea.wave),
    listOfNotNull(String.format(Locale.US, "الموج %.1f م", sea.wave), sea.period?.let { "كل ${it.roundToInt()} ث" }, sea.water?.let { "الماء " + Fmt.t(it) }).joinToString(" · "))

@Composable
fun WadisCard(wadis: List<WadiRisk>) {
    val risky = wadis.filter { it.level > 0 }
    if (risky.isEmpty()) return
    Card {
        CardTitle("خطر جريان الأودية", "٢٤ ساعة")
        risky.take(4).forEach { w ->
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Box(Modifier.size(10.dp).clip(CircleShape).background(warnColor(w.level)))
                Txt(w.name, 13, weight = FontWeight.Medium, modifier = Modifier.weight(1f), maxLines = 1)
                Txt(String.format(Locale.US, "%.0f مم · %.0f كم", w.rain24, w.km), 12, T.text2)
            }
        }
        Txt("لا تعبر الأودية أثناء الجريان، ولا تخيّم في بطونها.", 11, T.text2)
    }
}
