package app.muzn.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import app.muzn.data.Fmt
import app.muzn.data.Forecast
import app.muzn.data.Read
import app.muzn.data.Store
import kotlinx.coroutines.delay
import kotlin.math.roundToInt

/** "وضع الشاشة": a large always-on board for a tablet or a docked phone. Refreshes every 10 minutes. */
@Composable
fun DeskScreen(onClose: () -> Unit) {
    BackHandler(onBack = onClose)
    val view = LocalView.current
    DisposableEffect(Unit) { view.keepScreenOn = true; onDispose { view.keepScreenOn = false } }
    var now by remember { mutableLongStateOf(System.currentTimeMillis()) }
    LaunchedEffect(Unit) {
        while (true) {
            delay(30_000); now = System.currentTimeMillis()
            if (now - (Store.forecast?.fetchedAt ?: 0) > 10 * 60_000) Store.refresh(true)
        }
    }
    BoxWithConstraints(Modifier.fillMaxSize().background(Color(0xFF0E1016))) {
        val wide = maxWidth > maxHeight
        val s = (minOf(maxWidth.value, maxHeight.value) / 400f).coerceIn(0.8f, 2.2f)
        val f = Store.forecast
        if (f != null) {
            if (wide) Row(Modifier.fillMaxSize().padding(28.dp), horizontalArrangement = Arrangement.spacedBy((28 * s).dp)) {
                Column(Modifier.weight(1f)) { Main(f, now, s) }
                Column(Modifier.weight(1f)) { Side(f, s) }
            } else Column(Modifier.fillMaxSize().padding(28.dp), verticalArrangement = Arrangement.spacedBy((22 * s).dp)) { Main(f, now, s); Side(f, s) }
        }
        Box(Modifier.align(Alignment.TopStart).padding(12.dp)) { IconCircle(Ico.close, "إغلاق", onClose) }
    }
}

@Composable
private fun ColumnScope.Main(f: Forecast, now: Long, s: Float) {
    val sz = { v: Int -> (v * s).roundToInt() }
    Txt(app.muzn.data.DevFmt.clock(now), sz(72), Color.White, FontWeight.Thin)
    Txt(Store.selected.name + " · " + app.muzn.data.DevFmt.weekday(now), sz(16), Color(0xFFA7ADBC))
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy((14 * s).dp)) {
        WxGlyph(f.current.code, f.current.isDay, (64 * s).dp, Store.extra.dustAt(now) >= 2, onDark = true)
        Column {
            Txt(Fmt.t(f.current.temp), sz(56), Color.White, FontWeight.Light)
            Txt(Fmt.condition(f.current.code) + " · المحسوسة " + Fmt.t(f.current.feels), sz(14), Color(0xFFB3B8C4))
        }
    }
    Txt(Read.now(f, Store.extra.dustAt(now)), sz(17), T.cyan, FontWeight.Medium)
    Store.extra.liveWarnings.forEach { w -> Txt("⚠ إنذار ${w.levelName}: ${w.event}", sz(15), warnColor(w.level), FontWeight.SemiBold) }
}

@Composable
private fun ColumnScope.Side(f: Forecast, s: Float) {
    val sz = { v: Int -> (v * s).roundToInt() }
    Row(Modifier.fillMaxWidth()) {
        f.futureHours.take(6).forEach { h ->
            Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy((6 * s).dp)) {
                Txt(Fmt.hour(h.time), sz(12), Color(0xFF9AA0AD), maxLines = 1)
                WxGlyph(h.code, h.isDay, (26 * s).dp, onDark = true)
                Txt(Fmt.t(h.temp), sz(16), Color.White, FontWeight.Medium)
                Txt(if (h.prob >= 20) "${h.prob.roundToInt()}%" else " ", sz(11), T.cyan)
            }
        }
    }
    Column(Modifier.padding(top = (18 * s).dp), verticalArrangement = Arrangement.spacedBy((8 * s).dp)) {
        f.futureDays.take(5).forEach { d ->
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy((12 * s).dp)) {
                Txt(Fmt.weekday(d.date), sz(15), Color.White, modifier = Modifier.width((80 * s).dp), maxLines = 1)
                WxGlyph(d.code, true, (24 * s).dp, onDark = true)
                Txt(if (d.prob >= 20) "${d.prob.roundToInt()}%" else "", sz(12), T.cyan, modifier = Modifier.width((40 * s).dp))
                Box(Modifier.weight(1f))
                Txt(Fmt.t(d.tMin), sz(15), Color(0xFF9AA0AD))
                Txt(Fmt.t(d.tMax), sz(15), Color.White, FontWeight.SemiBold, Modifier.width((44 * s).dp))
            }
        }
    }
    Txt("آخر تحديث " + Fmt.ago(f.fetchedAt), sz(11), Color(0xFF737985), modifier = Modifier.padding(top = (10 * s).dp))
}
