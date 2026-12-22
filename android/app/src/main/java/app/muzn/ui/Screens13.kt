package app.muzn.ui

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Typeface
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import android.text.TextDirectionHeuristics
import android.widget.Toast
import androidx.activity.compose.BackHandler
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
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import app.muzn.data.WadiRisk
import app.muzn.data.Api12
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.FileProvider
import app.muzn.core.MuznCore
import app.muzn.data.Api
import app.muzn.data.Api13
import app.muzn.data.Appointment
import app.muzn.data.Appointments
import app.muzn.data.Extras
import app.muzn.data.Fmt
import app.muzn.data.Place
import app.muzn.data.RoadPoint
import app.muzn.data.RouteLine
import app.muzn.data.Store
import app.muzn.data.TideInfo
import app.muzn.data.Time
import app.muzn.notify.Alerts
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import org.osmdroid.util.BoundingBox
import org.osmdroid.util.GeoPoint
import org.osmdroid.views.MapView
import org.osmdroid.views.overlay.Overlay
import java.io.File
import java.util.Calendar
import java.util.Locale
import java.util.UUID
import kotlin.math.roundToInt

// Muzn 1.3 cards and screens on the "الآن" tab: tide, lightning, road weather, appointments, reading aloud, sharing a card.

@Composable
fun levelColor(level: Int): Color = when (level) { 0 -> T.green; 1 -> Color(0xFFE8B500); 2 -> Color(0xFFF08A1F); else -> T.red }

@Composable
fun TideCard(tide: TideInfo) = Card {
    CardTitle("المد والجزر", tide.rising?.let { if (it) "يرتفع الآن" else "ينخفض الآن" })
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        tide.extremes.forEach { x ->
            Column(Modifier.weight(1f).clip(RoundedCornerShape(12.dp)).background(T.card2).padding(vertical = 8.dp, horizontal = 2.dp),
                horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Txt(if (x.high) "↑ مدّ" else "↓ جزر", 12, if (x.high) T.cyan else T.text2, FontWeight.SemiBold)
                Txt(Fmt.weekday(x.time) + " " + Fmt.hour(x.time), 11, maxLines = 1)
                Txt(String.format(Locale.US, "%+.2f م", x.level), 12, T.text2)
            }
        }
    }
    Txt("ارتفاع سطح البحر عن المتوسط. تقدير نموذجي من Open-Meteo Marine، وليس جدولاً ملاحياً.", 10, T.text2)
}

/** Lightning seen by the MTG satellite near the place. */
@Composable
fun LightningCard(km: Double, ageMin: Int?) = Card {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Icon(Ico.bolt, null, Modifier.size(26.dp), tint = if (km <= 25) T.red else T.amber)
        Column(Modifier.weight(1f)) {
            Txt("برق على بعد ${km.roundToInt()} كم", 15, weight = FontWeight.SemiBold)
            Txt(if (km <= 25) "ابتعد عن الأماكن المكشوفة والماء." else "رُصد خلال آخر نصف ساعة" + (ageMin?.let { " · قبل $it دقيقة" } ?: "") + " · القمر الصناعي MTG", 12, T.text2)
        }
    }
}

@Composable
fun InfoLineCard(icon: ImageVector, title: String, text: String) = Card {
    Row(verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Icon(icon, null, Modifier.size(22.dp), tint = T.accentText)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) { Txt(title, 12, T.text2); Txt(text, 14, weight = FontWeight.Medium) }
    }
}

/** Entry points to road weather and appointments. */
@Composable
fun ToolsRow(onRoad: () -> Unit, onAppointments: () -> Unit) {
    val prefs = Store.sharedPrefs()
    val next = remember { Appointments.load(prefs).firstOrNull { it.date > System.currentTimeMillis() } }
    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Tool(Ico.car, "طقس الطريق", "قبل أن تسافر", Modifier.weight(1f), onRoad)
        Tool(Ico.calendar, "موعدي", next?.title ?: "الطقس لموعدك", Modifier.weight(1f), onAppointments)
    }
}

@Composable
private fun Tool(icon: ImageVector, title: String, sub: String, modifier: Modifier, onClick: () -> Unit) =
    Row(modifier.clip(RoundedCornerShape(20.dp)).background(T.card).clickable(role = Role.Button, onClick = onClick).padding(12.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Box(Modifier.size(38.dp).clip(CircleShape).background(T.accent), contentAlignment = Alignment.Center) { Icon(icon, null, Modifier.size(18.dp), tint = Color.White) }
        Column(Modifier.weight(1f)) { Txt(title, 14, weight = FontWeight.SemiBold, maxLines = 1); Txt(sub, 11, T.text2, maxLines = 1) }
    }

// Reading aloud

object Speech {
    private var tts: TextToSpeech? = null
    private var ready = false
    private var pending: String? = null
    var speaking by mutableStateOf(false)

    /** Reads the text in Arabic; a second call while speaking stops it. */
    fun toggle(ctx: Context, text: String) {
        if (speaking) { tts?.stop(); speaking = false; return }
        val app = ctx.applicationContext
        val t = tts
        pending = text
        if (t != null && ready) { say(t, text); return }
        if (t == null) tts = TextToSpeech(app) { status ->
            val engine = tts
            if (status == TextToSpeech.SUCCESS && engine != null) {
                val r = engine.setLanguage(Locale("ar"))
                ready = r != TextToSpeech.LANG_MISSING_DATA && r != TextToSpeech.LANG_NOT_SUPPORTED
                if (ready) pending?.let { say(engine, it) }
                else Handler(Looper.getMainLooper()).post { Toast.makeText(app, "صوت اللغة العربية غير مثبّت في جهازك.", Toast.LENGTH_LONG).show() }
            }
            pending = null
        }
    }

    private fun say(t: TextToSpeech, text: String) {
        t.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
            override fun onStart(utteranceId: String?) { speaking = true }
            override fun onDone(utteranceId: String?) { speaking = false }
            @Deprecated("Deprecated in Java")
            override fun onError(utteranceId: String?) { speaking = false }
        })
        speaking = true
        t.speak(text, TextToSpeech.QUEUE_FLUSH, null, "muzn")
    }
}

// Sharing a weather card as a picture

object ShareCard {
    private fun paint(size: Float, color: Int, bold: Boolean = false) = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
        textSize = size; this.color = color; typeface = if (bold) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
    }

    private fun draw(c: Canvas, text: String, p: TextPaint, right: Float, y: Float, width: Int): Float {
        val layout = StaticLayout.Builder.obtain(text, 0, text.length, p, width).setAlignment(Layout.Alignment.ALIGN_NORMAL)
            .setTextDirection(TextDirectionHeuristics.RTL).setLineSpacing(0f, 1.15f).build()
        c.save(); c.translate(right - width, y); layout.draw(c); c.restore()
        return layout.height.toFloat()
    }

    fun make(place: String, temp: String, condition: String, range: String, sentence: String): Bitmap {
        val w = 1080; val pad = 72
        val inner = w - pad * 2
        val bmp = Bitmap.createBitmap(w, 860, Bitmap.Config.ARGB_8888)
        val c = Canvas(bmp)
        c.drawColor(0xFF14161D.toInt())
        val right = (w - pad).toFloat()
        var y = 70f
        draw(c, place, paint(56f, 0xFFFFFFFF.toInt(), true), right, y, inner)
        c.drawText("مُزن", pad.toFloat(), y + 52f, paint(40f, 0xFFB3B7C2.toInt(), true))
        y += 130f
        draw(c, temp, paint(210f, 0xFFFFFFFF.toInt()), right, y, inner)
        y += 270f
        y += draw(c, condition, paint(52f, 0xFFC7CAD3.toInt()), right, y, inner) + 14f
        y += draw(c, range, paint(42f, 0xFFA7ADBC.toInt()), right, y, inner) + 40f
        y += draw(c, sentence, paint(46f, 0xFF9DE4F7.toInt(), true), right, y, inner) + 30f
        draw(c, Fmt.clock(System.currentTimeMillis()) + " · " + Fmt.weekday(System.currentTimeMillis()), paint(32f, 0xFF7F8594.toInt()), right, bmp.height - 90f, inner)
        return bmp
    }

    fun share(ctx: Context, bmp: Bitmap) {
        runCatching {
            val dir = File(ctx.cacheDir, "share").apply { mkdirs() }
            val f = File(dir, "muzn-weather.png")
            f.outputStream().use { bmp.compress(Bitmap.CompressFormat.PNG, 100, it) }
            val uri = FileProvider.getUriForFile(ctx, ctx.packageName + ".fileprovider", f)
            val i = Intent(Intent.ACTION_SEND).setType("image/png").putExtra(Intent.EXTRA_STREAM, uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            ctx.startActivity(Intent.createChooser(i, null))
        }
    }
}

// Road weather

class RoadOverlay : Overlay() {
    private var line: List<Pair<Double, Double>> = emptyList()
    private var points: List<RoadPoint> = emptyList()
    private var cum = DoubleArray(0)
    private val gray = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeCap = Paint.Cap.ROUND; color = 0x88808080.toInt() }
    private val seg = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeCap = Paint.Cap.ROUND }
    private val dot = Paint(Paint.ANTI_ALIAS_FLAG)
    private val ring = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; color = android.graphics.Color.WHITE }
    private val colors = intArrayOf(0xFF2FA866.toInt(), 0xFFE8B500.toInt(), 0xFFF08A1F.toInt(), 0xFFE5484D.toInt())

    fun set(l: List<Pair<Double, Double>>, p: List<RoadPoint>) {
        line = l; points = p
        cum = DoubleArray(l.size)
        for (i in 1 until l.size) cum[i] = cum[i - 1] + MuznCore.distanceKm(l[i - 1].first, l[i - 1].second, l[i].first, l[i].second)
    }

    private fun levelAt(km: Double): Int = points.minByOrNull { Math.abs(it.km - km) }?.level ?: 0

    override fun draw(c: Canvas, map: MapView, shadow: Boolean) {
        if (shadow || line.size < 2) return
        val d = map.resources.displayMetrics.density
        val px = line.map { map.projection.toPixels(GeoPoint(it.first, it.second), null) }
        val path = Path()
        px.forEachIndexed { i, p -> if (i == 0) path.moveTo(p.x.toFloat(), p.y.toFloat()) else path.lineTo(p.x.toFloat(), p.y.toFloat()) }
        gray.strokeWidth = 8 * d; c.drawPath(path, gray)
        seg.strokeWidth = 4 * d
        for (i in 1 until px.size) {
            seg.color = colors[levelAt((cum[i - 1] + cum[i]) / 2).coerceIn(0, 3)]
            c.drawLine(px[i - 1].x.toFloat(), px[i - 1].y.toFloat(), px[i].x.toFloat(), px[i].y.toFloat(), seg)
        }
        ring.strokeWidth = 2 * d
        for (p in points) {
            val pt = map.projection.toPixels(GeoPoint(p.lat, p.lon), null)
            dot.color = colors[p.level.coerceIn(0, 3)]
            c.drawCircle(pt.x.toFloat(), pt.y.toFloat(), 7 * d, dot); c.drawCircle(pt.x.toFloat(), pt.y.toFloat(), 7 * d, ring)
        }
    }
}

private fun startDate(choice: Int): Long {
    val now = System.currentTimeMillis()
    return when (choice) {
        1 -> now + 3_600_000
        2 -> now + 3 * 3_600_000
        3 -> app.muzn.data.DevTime.cal(now).apply { add(Calendar.DAY_OF_YEAR, 1); set(Calendar.HOUR_OF_DAY, 6); set(Calendar.MINUTE, 0); set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0) }.timeInMillis
        else -> now
    }
}

private fun durationText(s: Double): String {
    val h = (s / 3600).toInt(); val m = ((s % 3600) / 60).toInt()
    return if (h == 0) "$m دقيقة" else "$h ساعة و$m دقيقة"
}

@Composable
private fun PlaceChip(name: String, on: Boolean, onClick: () -> Unit) =
    Txt(name, 13, if (on) Color.White else T.accentText, FontWeight.Medium,
        Modifier.clip(CircleShape).background(if (on) T.accent else T.accentSoft).clickable(role = Role.Button, onClick = onClick).padding(horizontal = 12.dp, vertical = 7.dp), maxLines = 1)

/** "طقس الطريق": pick a destination and a start time; the app shows the weather at each stop when you get there. */
@Composable
fun RoadScreen(onClose: () -> Unit) {
    BackHandler(onBack = onClose)
    val ctx = LocalContext.current
    val scope = rememberCoroutineScope()
    var origin by remember { mutableStateOf<Place?>(null) }
    var dest by remember { mutableStateOf<Place?>(null) }
    var query by remember { mutableStateOf("") }
    var found by remember { mutableStateOf<List<Place>>(emptyList()) }
    var startChoice by remember { mutableIntStateOf(0) }
    var loading by remember { mutableStateOf(false) }
    var failed by remember { mutableStateOf(false) }
    var route by remember { mutableStateOf<RouteLine?>(null) }
    var points by remember { mutableStateOf<List<RoadPoint>>(emptyList()) }
    var tripStart by remember { mutableLongStateOf(0L) }
    var crossings by remember { mutableStateOf<List<WadiRisk>>(emptyList()) }
    var reminded by remember { mutableStateOf(false) }
    val from = origin ?: Store.selected

    LaunchedEffect(query) {
        if (query.trim().length < 2) { found = emptyList(); return@LaunchedEffect }
        delay(350); found = Api.search(query)
    }

    Column(Modifier.fillMaxSize().background(T.bg).verticalScroll(rememberScrollState()).statusBarsPadding().padding(16.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Txt("طقس الطريق", 26, weight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
            IconCircle(Ico.close, "إغلاق", onClose)
        }
        Card(padding = 16.dp) {
            Txt("من", 12, T.text2)
            Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Store.allPlaces.forEach { p -> PlaceChip(p.name, p.id == from.id) { origin = p } }
            }
            HorizontalDivider(color = T.card2)
            Txt("إلى", 12, T.text2)
            val d = dest
            if (d != null) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Txt("🏁 " + d.name, 14, weight = FontWeight.SemiBold, modifier = Modifier.weight(1f), maxLines = 1)
                    Txt("✕", 16, T.text2, modifier = Modifier.clickable(role = Role.Button) { dest = null; points = emptyList(); route = null }.padding(8.dp))
                }
            } else {
                OutlinedTextField(query, { query = it }, Modifier.fillMaxWidth(), singleLine = true, placeholder = { Txt("ابحث عن مدينة أو مكان", 14, T.text2) })
                found.take(5).forEach { p ->
                    Txt(p.name, 13, modifier = Modifier.fillMaxWidth().clickable(role = Role.Button) { dest = p; found = emptyList(); query = "" }.padding(vertical = 8.dp))
                }
                if (found.isEmpty()) Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    Store.allPlaces.filter { it.id != from.id }.forEach { p -> PlaceChip(p.name, false) { dest = p } }
                }
            }
            HorizontalDivider(color = T.card2)
            Txt("وقت الانطلاق", 12, T.text2)
            Segmented(listOf("الآن", "بعد ساعة", "بعد ٣ ساعات", "غداً ٦ ص"), startChoice) { startChoice = it }
            Txt(if (dest == null) "اعرض طقس الطريق" else if (loading) "جارٍ الحساب…" else "اعرض طقس الطريق", 15, Color.White, FontWeight.SemiBold,
                Modifier.fillMaxWidth().clip(CircleShape).background(if (dest == null || loading) T.text2 else T.accent)
                    .clickable(enabled = dest != null && !loading, role = Role.Button) {
                        val dd = dest ?: return@clickable
                        val start = startDate(startChoice)
                        loading = true; failed = false; points = emptyList(); route = null; tripStart = start; crossings = emptyList(); reminded = false
                        scope.launch {
                            val r = Api13.route(from, dd)
                            val pts = if (r != null) Api13.roadWeather(r, start) else null
                            route = r; points = pts ?: emptyList(); failed = pts == null; loading = false
                            if (r != null) crossings = Api12.routeWadis(ctx, r.line)
                        }
                    }.padding(vertical = 12.dp), maxLines = 1)
        }
        when {
            loading -> Box(Modifier.fillMaxWidth().padding(30.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = T.accent) }
            failed -> Txt("تعذّر جلب الطريق أو الطقس. جرّب لاحقاً.", 14, T.text2, modifier = Modifier.padding(20.dp))
            points.isNotEmpty() -> {
                val summary = MuznCore.routeSummary(points.map { it.level }, points.map { it.reasons }, points.map { it.km }, points.map { (it.eta - tripStart) / 1000.0 })
                Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(22.dp)).background(T.hero).padding(18.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    route?.let { Txt("${it.km.roundToInt()} كم · نحو ${durationText(it.seconds)}", 12, T.heroText2) }
                    Txt(summary, 16, Color.White, FontWeight.SemiBold)
                }
                if (crossings.isNotEmpty()) RouteWadisCard(crossings)
                val d = dest
                if (d != null && tripStart > System.currentTimeMillis() + 30 * 60_000L) {
                    Txt(if (reminded) "✓ أُضيفت إلى «موعدي»، وسينبهك مُزن إن ساء طقس الوجهة" else "نبّهني بطقس الوجهة عند الوصول", 14, Color.White, FontWeight.SemiBold,
                        Modifier.fillMaxWidth().clip(CircleShape).background(T.accent).clickable(enabled = !reminded, role = Role.Button) {
                            val arrive = tripStart + ((route?.seconds ?: 0.0) * 1000).toLong()
                            Appointments.add(Store.sharedPrefs(), Appointment(UUID.randomUUID().toString(), "رحلة إلى " + d.name, d.name, d.lat, d.lon, arrive, null))
                            reminded = true
                        }.padding(vertical = 12.dp, horizontal = 14.dp))
                }
                val line = route?.line ?: emptyList()
                val overlay = remember { RoadOverlay() }
                AndroidView({ context ->
                    MapView(context).apply {
                        setTileSource(EsriCanvas(false)); setMultiTouchControls(true)
                        zoomController.setVisibility(org.osmdroid.views.CustomZoomButtonsController.Visibility.NEVER)
                        minZoomLevel = 3.0; maxZoomLevel = 12.0; isTilesScaledToDpi = true
                        overlays.add(overlay)
                    }
                }, Modifier.fillMaxWidth().height(240.dp).clip(RoundedCornerShape(20.dp)), update = { m ->
                    overlay.set(line, points)
                    if (line.size >= 2) m.post {
                        runCatching { m.zoomToBoundingBox(BoundingBox.fromGeoPoints(line.map { GeoPoint(it.first, it.second) }), false, 70) }
                        m.invalidate()
                    }
                    m.invalidate()
                })
                Card(padding = 16.dp) {
                    points.forEachIndexed { i, p ->
                        Row(Modifier.fillMaxWidth().height(48.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            Box(Modifier.size(12.dp).clip(CircleShape).background(levelColor(p.level)))
                            Column(Modifier.weight(1f)) {
                                Txt(if (p.km < 1) "الانطلاق" else "الكيلو ${p.km.roundToInt()}", 13, weight = FontWeight.SemiBold)
                                Txt(if (p.reasons.isEmpty()) "لا تقلبات متوقعة" else p.reasons.joinToString(" · "), 11, if (p.level >= 2) levelColor(p.level) else T.text2)
                            }
                            Column(horizontalAlignment = Alignment.End) { Txt(app.muzn.data.DevFmt.clock(p.eta), 13); Txt(Fmt.t(p.temp), 11, T.text2) }
                        }
                        if (i < points.size - 1) HorizontalDivider(color = T.card2)
                    }
                }
            }
        }
        Txt("المسار من OSRM (OpenStreetMap) والطقس من Open-Meteo. التوقيت تقديري بسرعة الطريق المعتادة.", 11, T.text2, modifier = Modifier.padding(bottom = 30.dp))
    }
}

// Appointments

@Composable
private fun Stepper2(label: String, minus: () -> Unit, plus: () -> Unit) = Row(Modifier.fillMaxWidth().heightIn(min = 44.dp), verticalAlignment = Alignment.CenterVertically,
    horizontalArrangement = Arrangement.spacedBy(8.dp)) {
    Txt(label, 15, modifier = Modifier.weight(1f))
    listOf("−" to minus, "+" to plus).forEach { (t, f) ->
        Txt(t, 18, T.text, FontWeight.SemiBold, Modifier.size(40.dp).clip(CircleShape).background(T.card2).clickable(role = Role.Button, onClick = f).padding(top = 6.dp))
    }
}

/** "موعدي": appointments with the weather's verdict, and a notice when the forecast for one changes. */
@Composable
fun AppointmentsScreen(onClose: () -> Unit, askNotify: ((Boolean) -> Unit) -> Unit) {
    BackHandler(onBack = onClose)
    val prefs = remember { Store.sharedPrefs() }
    var list by remember { mutableStateOf(Appointments.load(prefs)) }
    var verdicts by remember { mutableStateOf<Map<String, Pair<Int, String>>>(emptyMap()) }
    var adding by remember { mutableStateOf(false) }
    var title by remember { mutableStateOf("") }
    var placeId by remember { mutableStateOf(Store.selected.id) }
    var dayOffset by remember { mutableIntStateOf(1) }
    var hour by remember { mutableIntStateOf(16) }
    var minute by remember { mutableIntStateOf(0) }

    LaunchedEffect(Unit) { Appointments.prune(prefs); list = Appointments.load(prefs) }
    LaunchedEffect(list) {
        val out = HashMap<String, Pair<Int, String>>()
        for (a in list) {
            if (a.date <= System.currentTimeMillis()) continue
            val f = runCatching { Api.forecast(a.lat, a.lon, 7) }.getOrNull() ?: continue
            MuznCore.appointmentVerdict(Alerts.hours(f, Extras()), a.date / 1000.0, Store.settings.thresholds)?.let { out[a.id] = it }
        }
        verdicts = out
    }

    Column(Modifier.fillMaxSize().background(T.bg).verticalScroll(rememberScrollState()).statusBarsPadding().padding(16.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Txt("موعدي", 26, weight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
            IconCircle(Ico.plus, "موعد جديد") { adding = !adding }
            IconCircle(Ico.close, "إغلاق", onClose)
        }
        if (adding) Card(padding = 16.dp) {
            CardTitle("موعد جديد")
            OutlinedTextField(title, { title = it }, Modifier.fillMaxWidth(), singleLine = true, placeholder = { Txt("اسم الموعد", 14, T.text2) })
            Txt("المكان", 12, T.text2)
            Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Store.allPlaces.forEach { p -> PlaceChip(p.name, p.id == placeId) { placeId = p.id } }
            }
            Txt("اليوم", 12, T.text2)
            Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                (0..6).forEach { i -> PlaceChip(app.muzn.data.DevFmt.weekday(System.currentTimeMillis() + i * 86_400_000L), i == dayOffset) { dayOffset = i } }
            }
            Stepper2("الساعة " + app.muzn.data.DevFmt.clock(app.muzn.data.DevTime.cal(System.currentTimeMillis()).apply { set(Calendar.HOUR_OF_DAY, hour); set(Calendar.MINUTE, minute) }.timeInMillis),
                { hour = (hour + 23) % 24 }, { hour = (hour + 1) % 24 })
            Stepper2("الدقائق ${String.format(Locale.US, "%02d", minute)}", { minute = (minute + 45) % 60 }, { minute = (minute + 15) % 60 })
            Txt("حفظ", 15, Color.White, FontWeight.SemiBold, Modifier.fillMaxWidth().clip(CircleShape).background(T.accent).clickable(role = Role.Button) {
                val p = Store.allPlaces.firstOrNull { it.id == placeId } ?: Store.selected
                val at = app.muzn.data.DevTime.cal(System.currentTimeMillis()).apply {
                    add(Calendar.DAY_OF_YEAR, dayOffset); set(Calendar.HOUR_OF_DAY, hour); set(Calendar.MINUTE, minute); set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0)
                }.timeInMillis.coerceAtLeast(System.currentTimeMillis() + 30 * 60_000L)
                Appointments.add(prefs, Appointment(UUID.randomUUID().toString(), title.ifBlank { "موعد" }, p.name, p.lat, p.lon, at, null))
                list = Appointments.load(prefs); title = ""; adding = false
                askNotify { }
            }.padding(vertical = 12.dp))
        }
        if (list.isEmpty() && !adding) Txt("أضف موعداً مثل «غداً العصر ٤» ليخبرك التطبيق برأي الطقس فيه وينبّهك إن تغيّر التوقع.", 14, T.text2)
        list.forEach { a ->
            Card(padding = 16.dp) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                        Txt(a.title, 16, weight = FontWeight.SemiBold)
                        Txt(app.muzn.data.DevFmt.weekday(a.date) + " " + app.muzn.data.DevFmt.clock(a.date) + " · " + a.placeName, 12, T.text2)
                    }
                    Icon(Ico.trash, "حذف", Modifier.size(22.dp).clickable(role = Role.Button) { Appointments.remove(prefs, a.id); list = Appointments.load(prefs) }, tint = T.text2)
                }
                val v = verdicts[a.id]
                if (v != null) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    Box(Modifier.size(10.dp).clip(CircleShape).background(levelColor(v.first)))
                    Txt(v.second, 13, if (v.first >= 2) levelColor(v.first) else T.text, FontWeight.Medium)
                } else Txt(if (a.date < System.currentTimeMillis()) "انتهى" else "لم يصل التوقع إلى هذا الوقت بعد", 12, T.text2)
            }
        }
        Txt("ينبّهك التطبيق في الخلفية إذا ساء الطقس على موعدك أو تحسّن.", 11, T.text2, modifier = Modifier.padding(bottom = 30.dp))
    }
}


/** Muzn 2.1: wadis the route crosses, with the ones expected to flow. */
@Composable
private fun RouteWadisCard(crossings: List<WadiRisk>) = Card {
    val risky = crossings.filter { it.level > 0 }
    val names = listOf("لا جريان متوقع", "جريان محتمل", "جريان متوقع", "سيول خطرة")
    CardTitle("الأودية على المسار", "${crossings.size} وادٍ")
    if (risky.isEmpty()) Txt("يعبر المسار ${crossings.size} من الأودية، ولا جريان متوقع فيها خلال ٢٤ ساعة.", 13, T.text2)
    else {
        risky.forEach { w ->
            Row(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}, verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(10.dp).clip(CircleShape).background(warnColor(w.level)))
                Txt(w.name, 13, weight = FontWeight.Medium, modifier = Modifier.weight(1f).padding(start = 10.dp), maxLines = 1)
                Txt("الكيلو ${w.km.roundToInt()} · ${names[w.level.coerceIn(0, 3)]}", 12, T.text2)
            }
        }
        Txt("لا تعبر الأودية أثناء الجريان، وابحث عن طريق بديل.", 11, T.text2)
    }
}
