package app.muzn.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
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
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.muzn.data.Api
import app.muzn.data.Fmt
import app.muzn.data.Place
import app.muzn.data.Store
import kotlinx.coroutines.delay
import kotlin.math.abs
import kotlin.math.roundToInt

/** "مدني": saved places with their temperature now and the next day's curve; search to add more. */
@Composable
fun CitiesScreen(onOpen: () -> Unit, onSettings: () -> Unit, onLocate: () -> Unit) {
    var query by remember { mutableStateOf("") }
    var results by remember { mutableStateOf(emptyList<Place>()) }
    var filter by remember { mutableIntStateOf(0) }
    LaunchedEffect(Unit) {
        // Again if the service was busy.
        repeat(4) { Store.refreshBriefs(); delay(15_000); if (Store.briefs.isNotEmpty()) return@LaunchedEffect }
    }
    LaunchedEffect(query) { delay(350); results = Api.search(query) }
    val all = Store.allPlaces
    val shown = when (if (all.size >= 4) filter else 0) {
        1 -> all.filter { Store.briefs[it.id]?.rainSoon == true }
        2 -> all.sortedByDescending { Store.briefs[it.id]?.temp ?: -99.0 }
        3 -> all.sortedBy { Store.briefs[it.id]?.temp ?: 99.0 }
        else -> all
    }
    LazyColumn(Modifier.fillMaxSize().skyPage().statusBarsPadding(), contentPadding = androidx.compose.foundation.layout.PaddingValues(16.dp, 12.dp, 16.dp, 110.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)) {
        item {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Txt("مدني", 28, weight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
                IconCircle(Ico.locate, if (Store.gps == null) "استخدم موقعي الحالي" else "تحديث موقعي", onLocate)
                Box(Modifier.width(10.dp))
                IconCircle(Ico.gear, "الإعدادات", onSettings)
            }
        }
        item {
            Row(Modifier.fillMaxWidth().heightIn(min = 46.dp).clip(CircleShape).background(T.card).padding(horizontal = 14.dp), verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Icon(Ico.search, null, Modifier.size(18.dp), tint = T.text2)
                Box(Modifier.weight(1f)) {
                    if (query.isEmpty()) Txt("ابحث عن مدينة أو حي", 14, T.text2)
                    BasicTextField(query, { query = it }, Modifier.fillMaxWidth().semantics { contentDescription = "ابحث عن مدينة أو حي" }, singleLine = true,
                        textStyle = TextStyle(color = T.text, fontSize = 14.sp), cursorBrush = SolidColor(T.accent))
                }
                if (query.isNotEmpty()) Icon(Ico.close, "مسح", Modifier.clip(CircleShape).clickable(role = Role.Button) { query = "" }.padding(15.dp).size(18.dp), tint = T.text2)
            }
        }
        if (query.isNotEmpty()) {
            items(results, key = { "r" + it.id }) { p ->
                Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(T.card).clickable(role = Role.Button) { Store.add(p); query = ""; onOpen() }
                    .padding(14.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Icon(Ico.plus, null, Modifier.size(18.dp), tint = T.accent); Txt(p.name, 14, modifier = Modifier.weight(1f))
                }
            }
        } else {
            if (all.size >= 4) item { Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) { Segmented(listOf("الكل", "فيها مطر", "الأحرّ", "الأبرد"), filter) { filter = it } } }
            items(shown, key = { it.id }) { p -> CityRow(p, onOpen) }
            if (shown.isEmpty()) item { Txt("لا مطر متوقع في مدنك خلال ٦ ساعات.", 14, T.text2) }
        }
    }
}

@Composable
private fun CityRow(p: Place, onOpen: () -> Unit) {
    val b = Store.briefs[p.id]
    val sel = p.id == Store.selected.id
    val now = System.currentTimeMillis()
    val warned = Store.allWarnings.any { it.expires > now && it.covers(p.lat, p.lon) }
    val shape = RoundedCornerShape(20.dp)
    Row(Modifier.fillMaxWidth().clip(shape).background(T.card).then(if (sel) Modifier.border(1.5.dp, T.cyan, shape) else Modifier)
        .clickable(role = Role.Button) { Store.select(p); onOpen() }.padding(12.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Box(Modifier.size(42.dp).clip(CircleShape).background(T.card2), contentAlignment = Alignment.Center) { WxGlyph(b?.code ?: 3, b?.isDay ?: true, 30.dp) }
        Column(Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                Txt((if (p.isGps) "◉ " else "") + p.name, 15, weight = FontWeight.SemiBold, maxLines = 1, modifier = Modifier.weight(1f, fill = false))
                if (sel) Icon(Ico.check, "المختارة", Modifier.size(15.dp), tint = T.accentText)
                if (warned) Icon(Ico.warn, "عليها إنذار رسمي", Modifier.size(16.dp), tint = T.orange)
            }
            Txt(if (b == null) "…" else (if (b.rainSoon) "مطر خلال ٦ ساعات · " else "") + "العظمى ${Fmt.t(b.tMax)} · الصغرى ${Fmt.t(b.tMin)}", 12, if (b?.rainSoon == true) T.rainDeep else T.text2, maxLines = 1)
        }
        if (b != null && b.next.size > 2) Ltr { Sparkline(b.next, T.cyan, Modifier.width(52.dp).height(22.dp)) }
        Column(horizontalAlignment = Alignment.End) {
            Txt(b?.let { Fmt.t(it.temp) } ?: "—", 18, weight = FontWeight.SemiBold)
            b?.yMax?.let { y ->
                val d = b.tMax - y; val n = abs(d).roundToInt()
                Txt(if (n == 0) "كأمس" else if (d > 0) "↑ $n° عن أمس" else "↓ $n° عن أمس", 11, if (d >= 0) T.orange else T.rainDeep)
            }
        }
        if (!p.isGps && Store.places.size > 1) Icon(Ico.trash, "حذف ${p.name}", Modifier.clip(CircleShape).clickable(role = Role.Button) { Store.remove(p) }.padding(15.dp).size(18.dp), tint = T.text2)
    }
}

