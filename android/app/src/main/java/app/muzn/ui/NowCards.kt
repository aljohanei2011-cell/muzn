package app.muzn.ui

import androidx.compose.ui.zIndex
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.runtime.setValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.key
import androidx.compose.runtime.getValue
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.foundation.background
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import app.muzn.data.Settings
import app.muzn.data.Store

/** The cards of «الآن», their names, default order, and the user's order and hidden set (Muzn 1.4). */
object NowCards {
    val all = listOf(
        "warnings" to "الإنذارات الرسمية", "hero" to "البطاقة الرئيسية", "summary" to "أبرز اليوم", "barr" to "قرار البر اليوم", "confidence" to "شريط ثقة النماذج", "prayer" to "مواقيت الصلاة",
        "storm" to "عاصفة تتجه نحوك",
        "lightning" to "البرق القريب", "rain" to "تتبّع المطر", "tools" to "طقس الطريق وموعدي", "hourly" to "الساعات", "rainwind" to "المطر والرياح", "tiles" to "التفاصيل",
        "wadis" to "الأودية", "activities" to "الأنشطة", "best" to "أفضل وقت للخروج", "garden" to "الحديقة", "solar" to "الطاقة الشمسية", "station" to "أقرب محطة رصد", "cyclones" to "الأعاصير",
        "sea" to "البحر", "tide" to "المد والجزر", "odds" to "الاحتمالات", "days" to "١٠ أيام", "weeks" to "الأسابيع القادمة",
        "air" to "جودة الهواء", "yanbuSea" to "بحر ينبع", "roadYM" to "طريق ينبع والمدينة", "season" to "التاريخ والموسم", "moon" to "القمر والشمس", "facts" to "دقة توقعنا والأرقام القياسية", "models" to "النماذج",
    )
    private val keys = all.map { it.first }
    fun name(k: String) = all.firstOrNull { it.first == k }?.second ?: k

    /** Saved order first (known keys only), then any card added in a later version at its default place. */
    fun ordered(saved: List<String>): List<String> {
        val out = saved.filter { it in keys }.distinct().toMutableList()
        keys.forEachIndexed { i, k -> if (k !in out) out.add(i.coerceAtMost(out.size), k) }
        return out
    }

    fun visible(s: Settings) = ordered(s.cardOrder).filter { it !in s.hiddenCards }

    fun move(s: Settings, k: String, by: Int): Settings {
        val o = ordered(s.cardOrder).toMutableList(); val i = o.indexOf(k); val j = i + by
        if (i < 0 || j !in o.indices) return s
        o.removeAt(i); o.add(j, k)
        return s.copy(cardOrder = o)
    }
}

/** Settings card: move cards up or down and show or hide them. */
@Composable
fun CardsOrderCard() = Card {
    val s = Store.settings
    CardTitle("الترتيب والظهور")
    Txt("اسحب البطاقة من علامة ☰ لتغيير مكانها، وأخفِ ما لا تحتاجه.", 12, T.text2)
    CardsDragList()
    Row(Modifier.fillMaxWidth().heightIn(min = 44.dp).clickable(role = Role.Button) {
        Store.updateSettings(Store.settings.copy(cardOrder = emptyList(), hiddenCards = emptySet()))
    }, verticalAlignment = Alignment.CenterVertically) { Txt("الترتيب الافتراضي", 14, T.accentText) }
    Row(Modifier.fillMaxWidth().heightIn(min = 44.dp).clickable(role = Role.Button) {
        Store.updateSettings(Store.settings.copy(onboarded = false))
    }, verticalAlignment = Alignment.CenterVertically) { Txt("اختيار الاهتمامات من جديد", 14, T.accentText) }
    listOf("شاشة مركّزة" to true, "ترتيب ذكي حسب الحالة" to false).forEach { (label, focus) ->
        Row(Modifier.fillMaxWidth().heightIn(min = 48.dp), verticalAlignment = Alignment.CenterVertically) {
            Txt(label, 14, modifier = Modifier.weight(1f))
            Switch(if (focus) s.focusHome else s.smartOrder, { on ->
                val cur = Store.settings
                Store.updateSettings(if (focus) cur.copy(focusHome = on) else cur.copy(smartOrder = on))
            }, colors = SwitchDefaults.colors(checkedTrackColor = T.accent, checkedThumbColor = Color.White))
        }
    }
    Txt("المركّزة تعرض الأساسيات وتضع باقي البطاقات تحت «المزيد». الذكي يرفع بطاقة المطر أو العاصفة أو الحر إلى الأعلى حين تحدث.", 11, T.text2)
}

/** Rows of one height: dragging the handle past half a row swaps it with its neighbour; saved when let go. */
@Composable
private fun CardsDragList() {
    val s = Store.settings
    val rowH = 52.dp
    val rowPx = with(LocalDensity.current) { rowH.toPx() }
    val order = remember(s.cardOrder) { mutableStateListOf<String>().apply { addAll(NowCards.ordered(s.cardOrder)) } }
    var held by remember { mutableStateOf<String?>(null) }
    var offset by remember { mutableFloatStateOf(0f) }
    fun save() { held = null; offset = 0f; Store.updateSettings(Store.settings.copy(cardOrder = order.toList())) }
    Column {
        order.forEach { k ->
            key(k) {
                val name = NowCards.name(k)
                Row(Modifier.fillMaxWidth().height(rowH).zIndex(if (held == k) 1f else 0f).graphicsLayer { translationY = if (held == k) offset else 0f }
                    .clip(RoundedCornerShape(12.dp)).background(if (held == k) T.card2 else T.card),
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    Box(Modifier.size(48.dp).semantics {
                        contentDescription = "تغيير مكان $name"
                        customActions = listOf(
                            CustomAccessibilityAction("نقل للأعلى") { Store.updateSettings(NowCards.move(Store.settings, k, -1)); true },
                            CustomAccessibilityAction("نقل للأسفل") { Store.updateSettings(NowCards.move(Store.settings, k, 1)); true })
                    }.pointerInput(k, order) {
                        detectVerticalDragGestures(onDragStart = { held = k; offset = 0f }, onDragEnd = { save() }, onDragCancel = { save() }) { change, dy ->
                            change.consume()
                            offset += dy
                            val i = order.indexOf(k)
                            if (offset > rowPx / 2 && i < order.size - 1) { order.add(i + 1, order.removeAt(i)); offset -= rowPx }
                            else if (offset < -rowPx / 2 && i > 0) { order.add(i - 1, order.removeAt(i)); offset += rowPx }
                        }
                    }, contentAlignment = Alignment.Center) { Txt("☰", 16, T.text2) }
                    Txt(name, 14, if (k in s.hiddenCards) T.text2 else T.text, modifier = Modifier.weight(1f), maxLines = 1)
                    if (k != "hero") Switch(k !in s.hiddenCards, { on ->
                        val cur = Store.settings
                        Store.updateSettings(cur.copy(hiddenCards = if (on) cur.hiddenCards - k else cur.hiddenCards + k))
                    }, Modifier.semantics { contentDescription = "إظهار $name" }, colors = SwitchDefaults.colors(checkedTrackColor = T.accent, checkedThumbColor = Color.White))
                }
            }
        }
    }
}
