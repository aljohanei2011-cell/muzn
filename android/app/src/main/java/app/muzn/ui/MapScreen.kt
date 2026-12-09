package app.muzn.ui

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Point
import android.graphics.Rect
import android.os.Handler
import android.os.Looper
import app.muzn.core.MuznCore
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import app.muzn.data.Fmt
import app.muzn.data.GridPainter
import app.muzn.data.GridReading
import app.muzn.data.GridService
import app.muzn.data.ImageLayer
import app.muzn.data.MapModel
import app.muzn.data.RadarService
import app.muzn.data.SatelliteService
import app.muzn.data.Store
import app.muzn.data.WeatherGrid
import app.muzn.data.reading
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import org.osmdroid.events.MapEventsReceiver
import org.osmdroid.tileprovider.tilesource.OnlineTileSourceBase
import org.osmdroid.util.GeoPoint
import org.osmdroid.util.MapTileIndex
import org.osmdroid.views.MapView
import org.osmdroid.views.overlay.MapEventsOverlay
import org.osmdroid.views.overlay.Overlay
import java.util.Locale
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/** Esri Canvas base map (light or dark gray, no key needed). CARTO tiles now need an API key. */
class EsriCanvas(dark: Boolean, labels: Boolean = false) : OnlineTileSourceBase(
    "Esri" + (if (dark) "Dark" else "Light") + (if (labels) "Ref" else "Base"), 0, 16, 256, "",
    arrayOf("https://server.arcgisonline.com/ArcGIS/rest/services/Canvas/World_${if (dark) "Dark" else "Light"}_Gray_${if (labels) "Reference" else "Base"}/MapServer/tile/"),
    "Esri, HERE, Garmin, © OpenStreetMap contributors") {
    override fun getTileURLString(i: Long) = baseUrl + "${MapTileIndex.getZoom(i)}/${MapTileIndex.getY(i)}/${MapTileIndex.getX(i)}"
}

/** NASA GIBS true-colour picture of the day (VIIRS on NOAA-20), no key needed (Muzn 1.4). */
class GibsTrueColor(val day: String) : OnlineTileSourceBase("GibsTrue$day", 0, 9, 256, ".jpg",
    arrayOf("https://gibs.earthdata.nasa.gov/wmts/epsg3857/best/VIIRS_NOAA20_CorrectedReflectance_TrueColor/default/$day/GoogleMapsCompatible_Level9/"),
    "NASA GIBS · VIIRS") {
    override fun getTileURLString(i: Long) = baseUrl + "${MapTileIndex.getZoom(i)}/${MapTileIndex.getY(i)}/${MapTileIndex.getX(i)}.jpg"

    companion object {
        /** The midday pass over Arabia is ready by about 14:00 UTC; before that, yesterday's picture. */
        fun latestDay(now: Long = System.currentTimeMillis()): String {
            val c = java.util.Calendar.getInstance(java.util.TimeZone.getTimeZone("UTC")).apply { timeInMillis = now }
            if (c.get(java.util.Calendar.HOUR_OF_DAY) < 14) c.add(java.util.Calendar.DAY_OF_MONTH, -1)
            return String.format(Locale.US, "%04d-%02d-%02d", c.get(java.util.Calendar.YEAR), c.get(java.util.Calendar.MONTH) + 1, c.get(java.util.Calendar.DAY_OF_MONTH))
        }
    }
}

/** Draws one image over its lat/lon box, crossfading from the previous one. */
class FrameOverlay : Overlay() {
    var box: DoubleArray? = null   // north, south, east, west
    var current: android.graphics.Bitmap? = null
    var previous: android.graphics.Bitmap? = null
    var mix = 1f
    private val paint = Paint(Paint.FILTER_BITMAP_FLAG)

    override fun draw(c: Canvas, map: MapView, shadow: Boolean) {
        if (shadow) return
        val b = box ?: return
        val pj = map.projection
        val a = pj.toPixels(GeoPoint(b[0], b[3]), null); val z = pj.toPixels(GeoPoint(b[1], b[2]), null)
        val dst = Rect(a.x, a.y, z.x, z.y)
        previous?.takeIf { mix < 1f }?.let { paint.alpha = ((1 - mix) * 255).toInt(); c.drawBitmap(it, null, dst, paint) }
        current?.let { paint.alpha = (mix * 255).toInt(); c.drawBitmap(it, null, dst, paint) }
    }
}

/** Official warning areas (NCM CAP polygons): a light fill per polygon, and one merged outline per kind of warning
 *  (shared borders between neighbouring areas are not drawn). */
class WarningOverlay : Overlay() {
    private class Group(val color: Int, val polys: List<List<Pair<Double, Double>>>, val edges: List<List<Pair<Double, Double>>>)
    private var groups: List<Group> = emptyList()
    var warnings: List<app.muzn.data.Warning> = emptyList()
        set(value) {
            field = value
            groups = value.groupBy { it.level to it.event }.map { (k, ws) ->
                val polys = ws.flatMap { w -> w.polygons.filter { it.size >= 6 }.map { p -> (0 until p.size - 1 step 2).map { p[it] to p[it + 1] } } }
                val c = warnColor(k.first)
                Group(android.graphics.Color.argb(255, (c.red * 255).toInt(), (c.green * 255).toInt(), (c.blue * 255).toInt()), polys, MuznCore.boundaryEdges(polys))
            }
        }
    private val fill = Paint(Paint.ANTI_ALIAS_FLAG)
    private val line = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeCap = Paint.Cap.ROUND }
    private val tmp = Point()

    override fun draw(c: Canvas, map: MapView, shadow: Boolean) {
        if (shadow) return
        line.strokeWidth = 2f * map.resources.displayMetrics.density
        for (g in groups) {
            fill.color = g.color; fill.alpha = 30
            for (poly in g.polys) {
                val path = Path()
                poly.forEachIndexed { i, (la, lo) ->
                    map.projection.toPixels(GeoPoint(la, lo), tmp)
                    if (i == 0) path.moveTo(tmp.x.toFloat(), tmp.y.toFloat()) else path.lineTo(tmp.x.toFloat(), tmp.y.toFloat())
                }
                path.close(); c.drawPath(path, fill)
            }
            line.color = g.color
            val pts = FloatArray(g.edges.size * 4); var n = 0
            for (e in g.edges) {
                if (e.size < 2) continue
                map.projection.toPixels(GeoPoint(e[0].first, e[0].second), tmp); pts[n++] = tmp.x.toFloat(); pts[n++] = tmp.y.toFloat()
                map.projection.toPixels(GeoPoint(e[1].first, e[1].second), tmp); pts[n++] = tmp.x.toFloat(); pts[n++] = tmp.y.toFloat()
            }
            c.drawLines(pts, 0, n, line)
        }
    }

}

/** Storm cells: a circle with a bolt and an arrow where the storm is heading. */
class StormOverlay : Overlay() {
    var cells: List<WeatherGrid.StormCell> = emptyList()
    private val fill = Paint(Paint.ANTI_ALIAS_FLAG)
    private val line = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeCap = Paint.Cap.ROUND }
    private val text = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = android.graphics.Color.WHITE; textAlign = Paint.Align.CENTER }

    override fun draw(c: Canvas, map: MapView, shadow: Boolean) {
        if (shadow) return
        val d = map.resources.displayMetrics.density
        line.strokeWidth = 3 * d; text.textSize = 13 * d
        for (s in cells) {
            val p = map.projection.toPixels(GeoPoint(s.lat, s.lon), null)
            val col = if (s.level >= 3) 0xFFE5484D.toInt() else 0xFFF08A1F.toInt()
            if (s.speed >= 5) {
                val to = Math.toRadians(s.fromDeg + 180); val len = (16 + min(40.0, s.speed)) * d
                line.color = col
                c.drawLine(p.x.toFloat(), p.y.toFloat(), (p.x + sin(to) * len).toFloat(), (p.y - cos(to) * len).toFloat(), line)
            }
            fill.color = col
            c.drawCircle(p.x.toFloat(), p.y.toFloat(), 13 * d, fill)
            c.drawText("⚡", p.x.toFloat(), p.y + 5 * d, text)
        }
    }
}

/** Animated wind streamlines (from Shaqran; darker on the light map). */
class WindFlowOverlay(private val map: MapView, var dark: Boolean) : Overlay() {
    private var g: WeatherGrid? = null
    private var u = DoubleArray(0); private var v = DoubleArray(0)
    private var key = ""
    private class P(var pts: ArrayList<Point>, var age: Int, var life: Int, var speed: Double)
    private val ps = ArrayList<P>()
    private val handler = Handler(Looper.getMainLooper())
    var running = false
        set(value) { if (field == value) return; field = value; if (value) handler.post(tick) else { ps.clear(); map.invalidate() } }
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeCap = Paint.Cap.ROUND; strokeWidth = 1.7f * map.resources.displayMetrics.density }
    private val tick = object : Runnable { override fun run() { if (!running) return; step(); map.invalidate(); handler.postDelayed(this, 33) } }

    fun setField(grid: WeatherGrid, hour: Int, model: String) {
        val k = grid.stamp + model + hour; if (k == key) return; key = k; g = grid
        val h = hour.coerceIn(0, grid.wind.size - 1)
        u = DoubleArray(grid.wind[h].size) { -grid.wind[h][it] * sin(Math.toRadians(grid.windDir[h][it])) }
        v = DoubleArray(grid.wind[h].size) { -grid.wind[h][it] * cos(Math.toRadians(grid.windDir[h][it])) }
    }
    fun reset() { ps.clear() }

    private fun spawn() = P(arrayListOf(Point((Math.random() * map.width).toInt(), (Math.random() * map.height).toInt())), 0, (40 + Math.random() * 50).toInt(), 0.0)

    private fun wind(p: Point): Pair<Double, Double>? {
        val grid = g ?: return null
        val c = map.projection.fromPixels(p.x, p.y)
        val fx = (c.longitude - grid.minLon) / (grid.maxLon - grid.minLon); val fy = (grid.maxLat - c.latitude) / (grid.maxLat - grid.minLat)
        if (fx !in 0.0..1.0 || fy !in 0.0..1.0) return null
        return GridPainter.sample(grid, u, fx, fy) to GridPainter.sample(grid, v, fx, fy)
    }

    private fun step() {
        if (map.width == 0 || g == null) return
        while (ps.size < 420) ps += spawn()
        val k = 0.045 * map.resources.displayMetrics.density
        for (i in ps.indices) {
            val p = ps[i]; val last = p.pts.last(); val w = wind(last)
            if (w == null) { ps[i] = spawn(); continue }
            val next = Point((last.x + w.first * k).toInt(), (last.y - w.second * k).toInt())
            p.pts.add(next); if (p.pts.size > 9) p.pts.removeAt(0)
            p.age++; p.speed = sqrt(w.first * w.first + w.second * w.second)
            if (p.age > p.life || next.x < -10 || next.y < -10 || next.x > map.width + 10 || next.y > map.height + 10) ps[i] = spawn()
        }
    }

    override fun draw(c: Canvas, mapView: MapView, shadow: Boolean) {
        if (shadow || !running) return
        for (p in ps) {
            if (p.pts.size < 2) continue
            val fade = minOf(1.0, p.age / 8.0) * minOf(1.0, (p.life - p.age) / 10.0)
            paint.color = when {
                p.speed >= 45 -> 0xFFE5484D.toInt(); p.speed >= 30 -> 0xFFF08A1F.toInt()
                p.speed >= 15 -> if (dark) 0xFF7FE3F5.toInt() else 0xFF1F7FB8.toInt()
                else -> if (dark) android.graphics.Color.WHITE else 0xFF2B3550.toInt()
            }
            paint.alpha = (217 * fade.coerceIn(0.0, 1.0)).toInt()
            val path = Path(); path.moveTo(p.pts[0].x.toFloat(), p.pts[0].y.toFloat())
            for (j in 1 until p.pts.size) path.lineTo(p.pts[j].x.toFloat(), p.pts[j].y.toFloat())
            c.drawPath(path, paint)
        }
    }
}

private enum class Layer(val label: String, val mode: String, val forecast: Boolean, val wind: Boolean = false) {
    WIND("الرياح", "wind", true, true), FORECAST("المطر والسحب", "forecast", true), PRESSURE("الضغط", "pressure", true, true),
    CLOUDS("طبقات السحب", "clouds3", true), TEMP("الحرارة", "temp", true), TOTALS("مجموع المطر", "total", true),
    STORMS("العواصف", "cape", true), HUMIDITY("الرطوبة", "humidity", true), DIFF("فرق النماذج", "diff", true),
    RADAR("الرادار", "radar", false), SATRAIN("مطر الأقمار", "rain", false), CELLS("العواصف الآن", "rdt", false),
    SATELLITE("الأقمار", "clouds", false), LIGHTNING("البرق", "lightning", false), DUST("الغبار", "dust", false),
    TRUECOLOR("صورة حقيقية", "truecolor", false)
}

@Composable
fun MapScreen(dark: Boolean) {
    val ctx = LocalContext.current
    val haptic = LocalHapticFeedback.current
    var layer by remember { mutableStateOf(Layer.WIND) }
    var model by remember { mutableStateOf(MapModel.BEST) }
    var grid by remember { mutableStateOf<WeatherGrid?>(null) }
    var hour by remember { mutableIntStateOf(0) }
    var frames by remember { mutableStateOf<ImageLayer?>(null) }
    var index by remember { mutableIntStateOf(0) }
    var playing by remember { mutableStateOf(false) }
    var loading by remember { mutableStateOf(false) }
    var failed by remember { mutableStateOf(false) }
    var windOn by remember { mutableStateOf(true) }
    var box by remember { mutableStateOf<DoubleArray?>(null) }
    var recenter by remember { mutableIntStateOf(0) }
    var reading by remember { mutableStateOf<GridReading?>(null) }
    var showModels by remember { mutableStateOf(false) }
    var diffA by remember { mutableStateOf(MapModel.ECMWF) }
    var diffB by remember { mutableStateOf(MapModel.GFS) }
    var diffMetric by remember { mutableIntStateOf(0) }
    var gridB by remember { mutableStateOf<WeatherGrid?>(null) }
    var diffTap by remember { mutableStateOf<Double?>(null) }
    var menuOpen by remember { mutableIntStateOf(0) }   // 1 = single model, 2 = model A, 3 = model B
    var tappedWarnings by remember { mutableStateOf<List<app.muzn.data.Warning>>(emptyList()) }
    var showWarnings by remember { mutableStateOf(Store.sharedPrefs().getBoolean("mapWarnings", true)) }
    val frame = remember { FrameOverlay() }
    val storms = remember { StormOverlay() }
    val warnOverlay = remember { WarningOverlay() }
    val cache = remember { object : LinkedHashMap<String, android.graphics.Bitmap>(16, 0.75f, true) {
        override fun removeEldestEntry(e: MutableMap.MutableEntry<String, android.graphics.Bitmap>?) = size > 60 } }
    val tapHandler = remember { mutableStateOf<(Double, Double) -> Unit>({ _, _ -> }) }
    val map = remember { makeMap(ctx, dark, frame, storms, { n, s, e, w -> box = doubleArrayOf(n, s, e, w) }) { la, lo -> tapHandler.value(la, lo) } }
    val wind = remember { WindFlowOverlay(map, dark).also { map.overlays.add(it) } }
    remember { map.overlays.add(warnOverlay) }
    LaunchedEffect(Store.allWarnings, showWarnings) { warnOverlay.warnings = if (showWarnings) Store.allWarnings else emptyList(); map.invalidate() }
    // White clouds need a dark base map to be seen.
    val trueColor = layer == Layer.TRUECOLOR
    val darkBase = dark || trueColor || layer in setOf(Layer.FORECAST, Layer.CLOUDS, Layer.SATELLITE)
    LaunchedEffect(darkBase, trueColor) {
        map.setTileSource(if (trueColor) GibsTrueColor(GibsTrueColor.latestDay()) else EsriCanvas(darkBase))
        val old = map.overlays.filterIsInstance<org.osmdroid.views.overlay.TilesOverlay>()
        val labels = org.osmdroid.views.overlay.TilesOverlay(org.osmdroid.tileprovider.MapTileProviderBasic(ctx, EsriCanvas(darkBase, labels = true)), ctx).apply {
            loadingBackgroundColor = android.graphics.Color.TRANSPARENT; loadingLineColor = android.graphics.Color.TRANSPARENT
        }
        val at = old.firstOrNull()?.let { map.overlays.indexOf(it) } ?: map.overlays.size
        old.forEach { map.overlays.remove(it); it.onDetach(map) }
        map.overlays.add(at.coerceAtMost(map.overlays.size), labels)
        wind.dark = darkBase
        map.invalidate()
    }
    val place = Store.selected
    tapHandler.value = { la, lo ->
        tappedWarnings = if (showWarnings) Store.allWarnings.filter { it.covers(la, lo) } else emptyList()
        val g = grid; val gb = gridB
        if (layer == Layer.DIFF) {
            reading = null
            diffTap = if (g != null && gb != null) GridPainter.diffValue(g, gb, la, lo, hour.coerceAtMost(g.times.size - 1), diffMetric) else null
        } else {
            diffTap = null
            reading = if (layer.forecast) g?.reading(la, lo, hour.coerceAtMost((g.times.size) - 1)) else null
        }
    }

    DisposableEffect(Unit) { map.onResume(); onDispose { wind.running = false; map.onPause() } }
    LaunchedEffect(place.id, recenter) { map.controller.animateTo(GeoPoint(place.lat, place.lon), 6.0, 600L) }

    // Load data for the layer and view.
    LaunchedEffect(layer.forecast, if (layer.forecast) "" else layer.mode, model, box, if (layer == Layer.DIFF) "$diffA$diffB" else "") {
        val b = box ?: return@LaunchedEffect
        val viewW = b[2] - b[3]
        if (layer.forecast) {
            val g = grid
            if (g != null && g.covers(b[0], b[1], b[2], b[3]) && (layer != Layer.DIFF || gridB != null)) return@LaunchedEffect
        } else {
            val f = frames
            if (f != null && f.product == layer.mode && f.covers(b[0], b[1], b[2], b[3], 15 * 60_000L) &&
                (f.east - f.west) < viewW * 3) return@LaunchedEffect
        }
        if (layer == Layer.TRUECOLOR) { loading = false; failed = false; frames = null; return@LaunchedEffect }
        delay(700)
        loading = true; failed = false
        if (layer.forecast) {
            if (layer == Layer.DIFF) {
                val (ga, gb) = coroutineScope {
                    val x = async { runCatching { GridService.load(b[0], b[1], b[2], b[3], diffA) }.getOrNull() }
                    val y = async { runCatching { GridService.load(b[0], b[1], b[2], b[3], diffB) }.getOrNull() }
                    x.await() to y.await()
                }
                loading = false
                if (ga != null && gb != null) { grid = ga; gridB = gb; cache.clear(); hour = hour.coerceAtMost(ga.times.size - 1) } else failed = true
            } else {
                val g = runCatching { GridService.load(b[0], b[1], b[2], b[3], model) }.getOrNull()
                loading = false
                if (g != null) { grid = g; cache.clear(); hour = hour.coerceAtMost(g.times.size - 1) } else failed = true
            }
        } else {
            val got = when (layer) {
                Layer.RADAR -> RadarService.load(b[0], b[1], b[2], b[3])
                Layer.SATELLITE -> SatelliteService.load(b[0], b[1], b[2], b[3], "clouds", 8)
                Layer.LIGHTNING -> SatelliteService.load(b[0], b[1], b[2], b[3], "lightning", 10)
                Layer.SATRAIN -> SatelliteService.load(b[0], b[1], b[2], b[3], "rain", 6)
                Layer.CELLS -> SatelliteService.load(b[0], b[1], b[2], b[3], "rdt", 6)
                else -> SatelliteService.load(b[0], b[1], b[2], b[3], "dust", 6)
            }
            loading = false
            frames = got; failed = got == null; index = max(0, (got?.frames?.size ?: 1) - 1)
        }
    }

    LaunchedEffect(box) { wind.reset() }

    // Playback
    LaunchedEffect(playing, layer, grid, frames) {
        while (playing) {
            delay(800)
            if (layer.forecast) { val n = min(72, (grid?.times?.size ?: 1) - 1); if (n > 0) hour = if (hour >= n) 0 else hour + (if (layer == Layer.TOTALS) 3 else 1) }
            else { val n = (frames?.frames?.size ?: 1) - 1; if (n > 0) index = if (index >= n) 0 else index + 1 }
        }
    }

    // Paint the current image and crossfade to it.
    LaunchedEffect(layer, grid, gridB, hour, frames, index, diffMetric) {
        val g = grid
        val img: android.graphics.Bitmap?; val b: DoubleArray?
        if (layer.forecast) {
            if (g == null) { img = null; b = null } else {
                val h = hour.coerceIn(0, g.times.size - 1)
                val gb = gridB
                val k = "${g.stamp}-${layer.mode}-$h" + (if (layer == Layer.DIFF) "-$diffA$diffB$diffMetric" else "")
                img = if (layer == Layer.DIFF && gb == null) null else cache[k] ?: withContext(Dispatchers.Default) {
                    if (layer == Layer.DIFF) GridPainter.diffImage(g, gb!!, h, diffMetric)
                    else if (layer == Layer.TOTALS) GridPainter.total(g, max(1, h)) else GridPainter.image(layer.mode, g, h, clouds = true, rain = true)
                }?.also { cache[k] = it }
                b = doubleArrayOf(g.maxLat, g.minLat, g.maxLon, g.minLon)
                storms.cells = if (layer == Layer.FORECAST || layer == Layer.STORMS) g.stormCells(h) else emptyList()
            }
        } else {
            storms.cells = emptyList()
            img = frames?.frames?.getOrNull(index)?.bitmap
            b = frames?.let { doubleArrayOf(it.north, it.south, it.east, it.west) }
        }
        if (img == null || b == null) { frame.box = null; frame.current = null; frame.previous = null; map.invalidate(); return@LaunchedEffect }
        val sameBox = frame.box?.contentEquals(b) == true
        frame.box = b
        if (!sameBox || frame.current == null) { frame.previous = null; frame.current = img; frame.mix = 1f; map.invalidate(); return@LaunchedEffect }
        if (frame.current === img) return@LaunchedEffect
        frame.previous = frame.current; frame.current = img; frame.mix = 0f
        for (k in 1..5) { frame.mix = k / 5f; map.invalidate(); delay(40) }
        frame.previous = null
    }

    // Wind streamlines
    LaunchedEffect(layer, windOn, grid, hour, model) {
        val g = grid
        if (layer.forecast && windOn && g != null) { wind.setField(g, hour, model.name); wind.running = true } else wind.running = false
    }

    Box(Modifier.fillMaxSize()) {
        AndroidView({ map }, Modifier.fillMaxSize())
        Column(Modifier.statusBarsPadding().padding(top = 8.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Layer.entries.forEach { l ->
                    val on = l == layer
                    Txt(l.label, 13, if (on) Color.White else T.text, FontWeight.Medium,
                        Modifier.shadow(4.dp, CircleShape).clip(CircleShape).background(if (on) (if (l.forecast) T.accent else T.hero) else T.card)
                            .semantics { selected = on }.clickable(role = Role.Tab) {
                                if (l != layer) {
                                    val was = layer.forecast
                                    if ((l == Layer.DIFF) != (layer == Layer.DIFF)) { grid = null; gridB = null; cache.clear() }
                                    layer = l; reading = null; diffTap = null; tappedWarnings = emptyList(); menuOpen = 0
                                    windOn = l != Layer.DIFF && l.forecast && (l.wind || (windOn && was))
                                    if (l == Layer.TOTALS) hour = max(hour, 24)
                                    if (!l.forecast) frames = null
                                }
                            }.padding(horizontal = 14.dp, vertical = 9.dp))
                }
            }
            Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp), verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                if (layer == Layer.DIFF) Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.Top) {
                    ModelPicker("أ", diffA, menuOpen == 2, { menuOpen = if (menuOpen == 2) 0 else 2 }) { m ->
                        if (m != diffA) { diffA = m; grid = null; gridB = null; cache.clear() }; menuOpen = 0
                    }
                    ModelPicker("ب", diffB, menuOpen == 3, { menuOpen = if (menuOpen == 3) 0 else 3 }) { m ->
                        if (m != diffB) { diffB = m; grid = null; gridB = null; cache.clear() }; menuOpen = 0
                    }
                } else if (layer.forecast) Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Txt("النموذج: ${model.label} ▾", 13, T.text, FontWeight.Medium, Modifier.shadow(4.dp, CircleShape).clip(CircleShape).background(T.card)
                        .clickable(role = Role.Button) { showModels = !showModels }.padding(horizontal = 12.dp, vertical = 9.dp))
                    if (showModels) Column(Modifier.shadow(6.dp, RoundedCornerShape(16.dp)).clip(RoundedCornerShape(16.dp)).background(T.card).padding(4.dp)) {
                        MapModel.entries.forEach { m ->
                            Txt(m.label, 14, if (m == model) T.accentText else T.text, if (m == model) FontWeight.SemiBold else FontWeight.Normal,
                                Modifier.clickable(role = Role.Button) { if (m != model) { model = m; grid = null; cache.clear() }; showModels = false }
                                    .padding(horizontal = 16.dp, vertical = 10.dp))
                        }
                    }
                }
                Box(Modifier.weight(1f))
                if (layer.forecast && layer != Layer.DIFF) RoundButton(Ico.wind, if (windOn) "إخفاء حركة الرياح" else "إظهار حركة الرياح", windOn) { windOn = !windOn }
                if (Store.allWarnings.isNotEmpty()) RoundButton(Ico.warn, if (showWarnings) "إخفاء حدود الإنذارات" else "إظهار حدود الإنذارات", showWarnings) {
                    showWarnings = !showWarnings; tappedWarnings = emptyList()
                    Store.sharedPrefs().edit().putBoolean("mapWarnings", showWarnings).apply()
                }
                RoundButton(Ico.locate, "مكاني", false) { recenter++ }
            }
        }
        Column(Modifier.align(Alignment.BottomCenter).fillMaxWidth().shadow(12.dp, RoundedCornerShape(topStart = 28.dp, topEnd = 28.dp))
            .clip(RoundedCornerShape(topStart = 28.dp, topEnd = 28.dp)).background(T.card).padding(horizontal = 18.dp).padding(top = 10.dp, bottom = 100.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Box(Modifier.width(40.dp).height(4.dp).clip(CircleShape).background(T.line).align(Alignment.CenterHorizontally))
            reading?.let { r ->
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                    Cell("الحرارة", Fmt.t(r.temp), "")
                    Cell("الرياح", "${r.wind.toInt()} كم/س", Fmt.dir(r.windDir))
                    Cell("المطر", String.format(Locale.US, "%.1f مم", r.rain), "سحب ${r.cloud.toInt()}%")
                    Cell("الضغط", "${r.pressure.toInt()}", "هـ.ب")
                    Icon(Ico.close, "إغلاق", Modifier.clip(CircleShape).clickable(role = Role.Button) { reading = null }.padding(16.dp).size(16.dp), tint = T.text2)
                }
            }
            if (layer == Layer.DIFF) diffTap?.let { v ->
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                    val unit = listOf("°", " مم", " كم/س")[diffMetric.coerceIn(0, 2)]
                    Cell("الفرق عند النقطة", String.format(Locale.US, "%+.1f", v) + unit, "${diffA.label} − ${diffB.label}")
                    Icon(Ico.close, "إغلاق", Modifier.clip(CircleShape).clickable(role = Role.Button) { diffTap = null }.padding(16.dp).size(16.dp), tint = T.text2)
                }
            }
            if (tappedWarnings.isNotEmpty()) WarningTap(tappedWarnings) { tappedWarnings = emptyList() }
            if (layer == Layer.DIFF) Segmented(listOf("الحرارة", "المطر ٢٤ ساعة", "الرياح"), diffMetric) { diffMetric = it; diffTap = null }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Txt(when (layer) {
                        Layer.RADAR -> "الرادار · آخر ساعتين"; Layer.SATELLITE -> "السحب بالأشعة تحت الحمراء"
                        Layer.LIGHTNING -> "البرق حسب عمره"; Layer.DUST -> "الغبار من القمر الصناعي"
                        Layer.SATRAIN -> "المطر من الأقمار الصناعية (H63)"; Layer.CELLS -> "خلايا العواصف الرعدية الآن (RDT)"
                        Layer.TRUECOLOR -> "صورة الأقمار بالألوان الحقيقية"
                        Layer.TOTALS -> "مجموع المطر من الآن · ${model.label}"; Layer.DIFF -> "فرق النماذج · ${diffA.label} − ${diffB.label}"
                        else -> "${layer.label} · ${model.label}"
                    }, 15, weight = FontWeight.SemiBold)
                    val sub = when {
                        failed -> "تعذّر جلب البيانات. حرّك الخريطة لإعادة المحاولة."
                        layer == Layer.TRUECOLOR -> "مرور ظهر ${GibsTrueColor.latestDay()} · NASA GIBS (VIIRS)"
                        layer.forecast -> grid?.let { g -> val h = hour.coerceIn(0, g.times.size - 1); val t = g.times[h]
                            if (layer == Layer.TOTALS) "حتى ${Fmt.weekday(t)} ${Fmt.hour(t)} ($h ساعة)" else "${if (h == 0) "الآن" else "بعد $h ساعة"} · ${Fmt.weekday(t)} ${Fmt.hour(t)} · المس أي نقطة" }
                            ?: if (loading) "جارٍ تحميل توقع النموذج…" else ""
                        else -> frames?.frames?.getOrNull(index)?.let { Fmt.clock(it.time) + " · " + (if (layer == Layer.RADAR) "RainViewer" else "EUMETSAT") }
                            ?: if (loading) "جارٍ التحميل…" else "لا توجد صور لهذه المنطقة الآن"
                    }
                    Txt(sub, 12, T.text2)
                }
                if (loading) CircularProgressIndicator(Modifier.size(20.dp), color = T.accent, strokeWidth = 2.dp)
                Box(Modifier.padding(start = 8.dp).size(46.dp).clip(CircleShape).background(T.hero).clickable(role = Role.Button) { playing = !playing }
                    .semantics { contentDescription = if (playing) "إيقاف" else "تشغيل" }, contentAlignment = Alignment.Center) {
                    Icon(if (playing) Ico.pause else Ico.play, if (playing) "إيقاف" else "تشغيل", Modifier.size(18.dp), tint = Color.White)
                }
            }
            val g = grid; val f = frames
            if (layer.forecast && g != null && g.times.size > 1) {
                val n = min(72, g.times.size - 1)
                Ltr { Slider(hour.coerceAtMost(n).toFloat(), { val nxt = it.toInt(); if (nxt != hour) haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove); hour = nxt; playing = false; reading = null }, valueRange = 0f..n.toFloat(), steps = max(0, n - 1),
                    colors = SliderDefaults.colors(thumbColor = T.accent, activeTrackColor = T.accent)) }
            } else if (!layer.forecast && f != null && f.frames.size > 1) {
                Ltr { Slider(index.toFloat(), { index = it.toInt(); playing = false }, valueRange = 0f..(f.frames.size - 1).toFloat(), steps = max(0, f.frames.size - 2),
                    colors = SliderDefaults.colors(thumbColor = T.accent, activeTrackColor = T.accent)) }
            }
            if (layer == Layer.DIFF) {
                Gradient(listOf(0xFF326EF0, 0xFFDDDDDD, 0xFFE6463C), "أزرق: ${diffA.label} أقل من ${diffB.label} ← أحمر: أعلى")
                Txt("الشفاف: النموذجان متقاربان. الفرق الكامل: ${GridPainter.diffScale(diffMetric).toInt()}" + listOf("°", " مم", " كم/س")[diffMetric.coerceIn(0, 2)] + " أو أكثر.", 11, T.text2)
            } else Legend(layer)
        }
    }
}

@Composable
private fun RoundButton(icon: androidx.compose.ui.graphics.vector.ImageVector, label: String, on: Boolean, onClick: () -> Unit) =
    Box(Modifier.size(46.dp).shadow(6.dp, RoundedCornerShape(16.dp)).clip(RoundedCornerShape(16.dp)).background(if (on) T.accent else T.card)
        .clickable(role = Role.Button, onClick = onClick).semantics { contentDescription = label }, contentAlignment = Alignment.Center) {
        Icon(icon, null, Modifier.size(20.dp), tint = if (on) Color.White else T.text)
    }

@Composable
private fun Gradient(colors: List<Long>, label: String) = Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
    Ltr { Box(Modifier.weight(1f).height(8.dp).clip(CircleShape).background(Brush.horizontalGradient(colors.map { Color(it) }))) }
    Txt(label, 11, T.text2, maxLines = 1)
}

@Composable
private fun Legend(layer: Layer) = when (layer) {
    Layer.WIND -> Gradient(listOf(0xFFAAC8FF, 0xFF6EBEEB, 0xFF50C896, 0xFFFAD73C, 0xFFFF8A1F, 0xFFE6283C), "هادئة ← ٦٠ كم/س")
    Layer.FORECAST -> Gradient(listOf(0xFF2F7BFF, 0xFF2ED47A, 0xFFFFC21A, 0xFFFF8A1F, 0xFFFF3B4E), "مطر خفيف ← غزير · الأبيض سحب · ⚡ عواصف")
    Layer.PRESSURE -> Txt("خطوط تساوي الضغط كل ٢ هـ.ب · الأزرق منخفض · البرتقالي مرتفع", 11, T.text2)
    Layer.CLOUDS -> Txt("أبيض: منخفضة · أزرق: متوسطة · بنفسجي: عالية", 11, T.text2)
    Layer.TEMP -> Gradient(listOf(0xFF786EDC, 0xFF3C6EFF, 0xFF28C8E6, 0xFF3CD278, 0xFFFADC3C, 0xFFFF9628, 0xFFF03C32, 0xFFAA145A), "−٥° ← ٤٤°")
    Layer.TOTALS -> Gradient(listOf(0xFF8CC8FF, 0xFF2F7BFF, 0xFF2ED47A, 0xFFFFD628, 0xFFFF8A1F, 0xFFFF3B4E, 0xFFAA3CDC), "٠٫٥ ← ١٠٠ مم")
    Layer.STORMS -> Gradient(listOf(0xFFFFF078, 0xFFFFC828, 0xFFFF781E, 0xFFE6283C, 0xFFBE28C8), "CAPE: أين قد تتشكل العواصف")
    Layer.HUMIDITY -> Gradient(listOf(0xFFC8823C, 0xFFE6BE6E, 0xFFC8DCA0, 0xFF5AC8C8, 0xFF2878E6, 0xFF2832AA), "جاف ← رطب")
    Layer.RADAR -> Txt("تغطية الرادار جزئية فوق المملكة: المنطقة الفارغة لا تعني بالضرورة عدم وجود مطر.", 11, T.text2)
    Layer.LIGHTNING -> Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
        listOf(Color(0xFFFFE27A) to "أقل من ١٠ د", Color(0xFFFF8A1F) to "حتى ٣٠ د", Color(0xFF8A6A52) to "حتى ٩٠ د").forEach { (c, t) ->
            Row(verticalAlignment = Alignment.CenterVertically) { Box(Modifier.size(9.dp).clip(CircleShape).background(c)); Txt(" $t", 11, T.text2) }
        }
    }
    Layer.DUST -> Txt("الوردي والأرجواني: غبار. الأزرق: سحب عالية باردة.", 11, T.text2)
    Layer.SATELLITE -> Txt("الأبيض: سحب. الأبيض المزرق: قمم عواصف باردة.", 11, T.text2)
    Layer.SATRAIN -> Txt("تقدير المطر من القمر الصناعي: يغطي ما لا يراه الرادار. أزرق خفيف ← أحمر غزير.", 11, T.text2)
    Layer.CELLS -> Txt("كل شكل خلية رعدية رصدها القمر الصناعي، والسهم اتجاه حركتها.", 11, T.text2)
    Layer.TRUECOLOR -> Txt("صورة يومية من القمر NOAA-20 قرابة الظهر: السحب بيضاء والغبار بنيّ ضبابي. ليست حيّة.", 11, T.text2)
    Layer.DIFF -> Unit
}

@Composable
private fun ModelPicker(tag: String, model: MapModel, open: Boolean, toggle: () -> Unit, pick: (MapModel) -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
    Txt("$tag: ${model.label} ▾", 13, T.text, FontWeight.Medium, Modifier.shadow(4.dp, CircleShape).clip(CircleShape).background(T.card)
        .clickable(role = Role.Button, onClick = toggle).padding(horizontal = 12.dp, vertical = 9.dp))
    if (open) Column(Modifier.shadow(6.dp, RoundedCornerShape(16.dp)).clip(RoundedCornerShape(16.dp)).background(T.card).padding(4.dp)) {
        MapModel.entries.filter { it != MapModel.BEST }.forEach { m ->
            Txt(m.label, 14, if (m == model) T.accentText else T.text, if (m == model) FontWeight.SemiBold else FontWeight.Normal,
                Modifier.clickable(role = Role.Button) { pick(m) }.padding(horizontal = 16.dp, vertical = 10.dp))
        }
    }
}

/** Text of the warnings covering the touched point. */
@Composable
private fun WarningTap(ws: List<app.muzn.data.Warning>, onClose: () -> Unit) =
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(T.card2).padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        ws.take(3).forEach { w ->
            Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Txt("إنذار ${w.levelName}: ${w.event}", 14, warnColor(w.level), FontWeight.SemiBold)
                if (w.detail.isNotBlank()) Txt(w.detail, 12, maxLines = 5)
                if (w.area.isNotBlank()) Txt(w.area, 11, T.text2, maxLines = 2)
                Txt("من " + Fmt.weekday(w.onset) + " " + Fmt.clock(w.onset) + " إلى " + Fmt.weekday(w.expires) + " " + Fmt.clock(w.expires) + " · المركز الوطني للأرصاد", 10, T.text2)
            }
        }
        Txt("إغلاق", 12, T.accentText, FontWeight.Medium, Modifier.clickable(role = Role.Button, onClick = onClose))
    }


private fun makeMap(ctx: Context, dark: Boolean, frame: FrameOverlay, storms: StormOverlay, onBox: (Double, Double, Double, Double) -> Unit,
                    onTap: (Double, Double) -> Unit): MapView {
    val m = MapView(ctx)
    m.setTileSource(EsriCanvas(dark))
    m.setMultiTouchControls(true)
    m.zoomController.setVisibility(org.osmdroid.views.CustomZoomButtonsController.Visibility.NEVER)
    m.minZoomLevel = 3.0; m.maxZoomLevel = 12.0
    m.isTilesScaledToDpi = true
    m.overlays.add(MapEventsOverlay(object : MapEventsReceiver {
        override fun singleTapConfirmedHelper(p: GeoPoint?): Boolean { p?.let { onTap(it.latitude, it.longitude) }; return p != null }
        override fun longPressHelper(p: GeoPoint?) = false
    }))
    m.overlays.add(frame)
    // Place names above the weather image.
    m.overlays.add(org.osmdroid.views.overlay.TilesOverlay(org.osmdroid.tileprovider.MapTileProviderBasic(ctx, EsriCanvas(dark, labels = true)), ctx).apply {
        loadingBackgroundColor = android.graphics.Color.TRANSPARENT; loadingLineColor = android.graphics.Color.TRANSPARENT
    })
    m.overlays.add(storms)
    m.controller.setZoom(6.0)
    m.controller.setCenter(GeoPoint(Store.selected.lat, Store.selected.lon))
    m.addMapListener(object : org.osmdroid.events.MapListener {
        private fun report(): Boolean { val bb = m.boundingBox; onBox(bb.latNorth, bb.latSouth, bb.lonEast, bb.lonWest); return false }
        override fun onScroll(e: org.osmdroid.events.ScrollEvent?) = report()
        override fun onZoom(e: org.osmdroid.events.ZoomEvent?) = report()
    })
    m.post { val bb = m.boundingBox; onBox(bb.latNorth, bb.latSouth, bb.lonEast, bb.lonWest) }
    return m
}
