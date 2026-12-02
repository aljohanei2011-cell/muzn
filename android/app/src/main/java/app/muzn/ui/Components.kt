package app.muzn.ui

import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.runtime.CompositionLocalProvider
import kotlin.math.max
import kotlin.math.min

@Composable
fun Txt(s: String, size: Int = 14, color: Color = T.text, weight: FontWeight = FontWeight.Normal, modifier: Modifier = Modifier, maxLines: Int = Int.MAX_VALUE) =
    Text(s, modifier, color = color, fontSize = size.sp, fontWeight = weight, maxLines = maxLines, overflow = TextOverflow.Ellipsis, lineHeight = (size * 1.45).sp)

@Composable
fun Card(modifier: Modifier = Modifier, padding: Dp = 14.dp, radius: Dp = 22.dp, color: Color = T.card, content: @Composable ColumnScope.() -> Unit) =
    Column(modifier.fillMaxWidth().clip(RoundedCornerShape(radius)).background(color).padding(padding), verticalArrangement = Arrangement.spacedBy(10.dp), content = content)

@Composable
fun CardTitle(title: String, trailing: String? = null) = Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
    Txt(title, 15, weight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
    if (trailing != null) Txt(trailing, 12, T.text2)
}

@Composable
fun Chip(text: String, fg: Color = T.rainDeep, bg: Color = T.rainSoft) =
    Txt(text, 12, fg, FontWeight.Medium, Modifier.clip(CircleShape).background(bg).padding(horizontal = 10.dp, vertical = 4.dp))

/** Pill-shaped segmented switch (light on cards, dark on the hero card). */
@Composable
fun Segmented(items: List<String>, selected: Int, dark: Boolean = false, onSelect: (Int) -> Unit) {
    Row(Modifier.clip(CircleShape).background(if (dark) Color.Transparent else T.card2).padding(3.dp), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        items.forEachIndexed { i, s ->
            val on = i == selected
            Txt(s, 12, if (on) (if (dark) Color(0xFF111318) else T.text) else (if (dark) T.heroText2 else T.text2), FontWeight.Medium,
                Modifier.clip(CircleShape).background(if (on) (if (dark) Color.White else T.card) else Color.Transparent)
                    .semantics { this.selected = on }.clickable(role = Role.Tab) { onSelect(i) }.padding(horizontal = 12.dp, vertical = 7.dp))
        }
    }
}

/** Small line chart without axes (always drawn left to right). */
@Composable
fun Sparkline(values: List<Double>, color: Color, modifier: Modifier, fill: Boolean = false, dot: Int? = null) {
    Canvas(modifier.clearAndSetSemantics { }) {
        if (values.size < 2) return@Canvas
        val lo = values.min(); val hi = values.max(); val span = max(hi - lo, 0.001)
        val pts = values.mapIndexed { i, v -> Offset(size.width * i / (values.size - 1), 4f + (size.height - 8f) * (1 - ((v - lo) / span)).toFloat()) }
        val p = Path().apply { moveTo(pts[0].x, pts[0].y); pts.drop(1).forEach { lineTo(it.x, it.y) } }
        if (fill) {
            val f = Path().apply { addPath(p); lineTo(pts.last().x, size.height); lineTo(pts[0].x, size.height); close() }
            drawPath(f, Brush.verticalGradient(listOf(color.copy(alpha = 0.35f), color.copy(alpha = 0f))))
        }
        drawPath(p, color, style = Stroke(2.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
        dot?.let { d -> pts.getOrNull(d)?.let { drawCircle(Color.White, 4.dp.toPx(), it) } }
    }
}

/** Vertical bars (rain per step), left to right; the highlighted bar is dark. */
@Composable
fun Bars(values: List<Double>, maxValue: Double, modifier: Modifier, highlight: Int? = null) {
    val wet = T.rain; val dry = T.empty; val dark = T.hero
    Canvas(modifier.clearAndSetSemantics { }) {
        if (values.isEmpty()) return@Canvas
        val gap = 3.dp.toPx(); val w = (size.width - gap * (values.size - 1)) / values.size
        values.forEachIndexed { i, v ->
            val h = max(3.dp.toPx(), size.height * min(1.0, v / max(maxValue, 0.001)).toFloat())
            drawRoundRect(if (i == highlight) dark else if (v > 0.02) wet else dry, Offset(i * (w + gap), size.height - h), Size(w, h), CornerRadius(3.dp.toPx()))
        }
    }
}

/** Low–high range on a shared scale. */
@Composable
fun RangeBar(lo: Double, hi: Double, minAll: Double, maxAll: Double, modifier: Modifier) {
    val track = T.card2
    Canvas(modifier.height(6.dp).clearAndSetSemantics { }) {
        val span = max(maxAll - minAll, 1.0)
        drawRoundRect(track, cornerRadius = CornerRadius(size.height / 2))
        val a = ((lo - minAll) / span).toFloat(); val b = ((hi - minAll) / span).toFloat()
        drawRoundRect(Brush.horizontalGradient(listOf(Color(0xFF7CC9E8), Color(0xFFF5B53D))), Offset(size.width * a, 0f),
            Size(max(6f, size.width * (b - a)), size.height), CornerRadius(size.height / 2))
    }
}

/** Forces left-to-right inside (charts and sliders read with time going right). */
@Composable
fun Ltr(content: @Composable () -> Unit) = CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr, content = content)

@Composable
fun IconCircle(icon: ImageVector, label: String, onClick: () -> Unit) =
    Box(Modifier.size(44.dp).clip(CircleShape).background(T.card).border(1.dp, T.line, CircleShape)
        .clickable(role = Role.Button, onClickLabel = label, onClick = onClick).semantics { contentDescription = label }, contentAlignment = Alignment.Center) {
        Icon(icon, null, Modifier.size(20.dp), tint = T.text)
    }

/** Rain progress: three steps joined by a line. */
@Composable
fun Steps(done: Int, labels: List<Pair<String, String>>) {
    val darkC = T.hero; val emptyC = T.empty; val soft = T.rainSoft
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            for (i in 0 until 3) {
                Box(Modifier.size(16.dp).then(if (i == done - 1) Modifier.border(4.dp, soft, CircleShape) else Modifier).clip(CircleShape).background(if (i < done) darkC else emptyC))
                if (i < 2) Box(Modifier.weight(1f).height(3.dp).background(if (i < done - 1) darkC else emptyC))
            }
        }
        Row(Modifier.fillMaxWidth()) {
            labels.forEachIndexed { i, (k, v) ->
                Column(Modifier.weight(1f), horizontalAlignment = when (i) { 0 -> Alignment.Start; 1 -> Alignment.CenterHorizontally; else -> Alignment.End }) {
                    Txt(k, 11, T.text2); Txt(v, 12, weight = FontWeight.Medium)
                }
            }
        }
    }
}

/** Floating bottom bar: the active tab is an accent pill with its name. */
@Composable
fun TabBar(tab: Int, onTab: (Int) -> Unit, modifier: Modifier = Modifier) {
    val items = listOf("الآن" to Ico.sun, "الخريطة" to Ico.map, "المطر" to Ico.rain, "مدني" to Ico.pin)
    Row(modifier.shadow(12.dp, CircleShape).clip(CircleShape).background(T.card).padding(6.dp).animateContentSize(), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        items.forEachIndexed { i, (name, icon) ->
            val on = i == tab
            Row(Modifier.heightIn(min = 46.dp).widthIn(min = 46.dp).clip(CircleShape).background(if (on) T.accent else Color.Transparent)
                .semantics { selected = on; contentDescription = name }.clickable(role = Role.Tab) { onTab(i) }
                .padding(horizontal = if (on) 16.dp else 12.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.Center) {
                Icon(icon, null, Modifier.size(20.dp), tint = if (on) Color.White else T.text2)
                if (on) { Spacer(Modifier.width(6.dp)); Txt(name, 13, Color.White, FontWeight.SemiBold) }
            }
        }
    }
}

@Composable
fun RowScope.Cell(k: String, v: String, sub: String) = Column(Modifier.weight(1f).clip(RoundedCornerShape(12.dp)).background(T.card2).padding(vertical = 8.dp, horizontal = 4.dp),
    horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(2.dp)) {
    Txt(k, 11, T.text2, maxLines = 1); Txt(v, 15, weight = FontWeight.SemiBold, maxLines = 1); if (sub.isNotEmpty()) Txt(sub, 10, T.text2, maxLines = 1)
}

