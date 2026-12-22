package app.muzn.data

import app.muzn.core.MuznCore
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Locale
import java.util.TimeZone
import kotlin.math.PI
import kotlin.math.atan
import kotlin.math.exp
import kotlin.math.floor
import kotlin.math.ln
import kotlin.math.log2
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.tan

class ImageFrame(val time: Long, val bitmap: Bitmap)

/** Time-stamped images covering a lat/lon box (Web Mercator inside). */
class ImageLayer(val product: String, val north: Double, val south: Double, val east: Double, val west: Double,
                 val frames: List<ImageFrame>, val loadedAt: Long = System.currentTimeMillis()) {
    fun covers(n: Double, s: Double, e: Double, w: Double, maxAgeMs: Long): Boolean =
        n <= north && s >= south && e <= east && w >= west && (north - south) < (n - s) * 3.5 && System.currentTimeMillis() - loadedAt < maxAgeMs
}

object Mercator {
    const val R = 6_378_137.0
    fun x(lon: Double) = R * Math.toRadians(lon)
    fun y(lat: Double) = R * ln(tan(PI / 4 + Math.toRadians(lat) / 2))
    fun lat(y: Double) = Math.toDegrees(2 * atan(exp(y / R)) - PI / 2)
}

/** Meteosat IODC from EUMETSAT View: IR clouds (made transparent), dust RGB, fog RGB. */
object SatelliteService {
    const val BASE = "https://view.eumetsat.int/geoserver/ows"
    fun layerName(p: String) = when (p) { "dust" -> "msg_iodc:rgb_dust"; "fog" -> "msg_iodc:rgb_fog"; "lightning" -> "mtg_fd:li_afa"; "rain" -> "msg_iodc:h63"; "rdt" -> "msg_fes:rdt"; else -> "msg_iodc:ir108" }

    suspend fun load(n: Double, s: Double, e: Double, w: Double, product: String, frames: Int = 9): ImageLayer? = coroutineScope {
        val span = min(60.0, max(3.0, max(n - s, e - w) * 1.4))
        val cLat = (n + s) / 2; val cLon = (e + w) / 2
        val north = min(78.0, cLat + span / 2); val south = max(-78.0, cLat - span / 2)
        val west = cLon - span / 2; val east = cLon + span / 2
        val bbox = listOf(Mercator.x(west), Mercator.y(south), Mercator.x(east), Mercator.y(north)).joinToString(",") { String.format(Locale.US, "%.0f", it) }
        val px = 720
        val py = (px * (Mercator.y(north) - Mercator.y(south)) / (Mercator.x(east) - Mercator.x(west))).toInt().coerceIn(240, 1200)
        // Lightning (MTG LI) comes every 5 min with ~15 min delay; the Meteosat images every 15 min with ~30 min.
        val step = if (product == "lightning") 10 * 60_000L else 15 * 60_000L
        val delay = if (product == "lightning") 20 * 60_000L else if (product == "rain") 45 * 60_000L else 35 * 60_000L
        val latest = floor((System.currentTimeMillis() - delay) / step.toDouble()).toLong() * step
        val fmt = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:00.000'Z'", Locale.US).apply { timeZone = TimeZone.getTimeZone("UTC") }
        val got = (frames - 1 downTo 0).map { k ->
            val t = latest - k * step
            async {
                runCatching {
                    val url = Api.url(BASE, mapOf("service" to "WMS", "version" to "1.3.0", "request" to "GetMap",
                        "layers" to layerName(product), "styles" to "", "crs" to "EPSG:3857", "bbox" to bbox,
                        "width" to "$px", "height" to "$py", "format" to "image/png", "transparent" to "true", "time" to fmt.format(t)))
                    val bytes = Api.bytes(url, 30_000)
                    val src = BitmapFactory.decodeByteArray(bytes, 0, bytes.size) ?: return@runCatching null
                    ImageFrame(t, when (product) { "clouds" -> cloudify(src); "lightning" -> src; else -> translucent(src) })
                }.getOrNull()
            }
        }.awaitAll().filterNotNull().sortedBy { it.time }
        val frames = if (product == "lightning") lightningHistory(got) else got
        if (frames.isEmpty()) null else ImageLayer(product, north, south, east, west, frames)
    }

    fun cloudify(src: Bitmap): Bitmap {
        val w = src.width; val h = src.height; val px = IntArray(w * h); src.getPixels(px, 0, w, 0, 0, w, h)
        for (i in px.indices) {
            val v = Color.red(px[i]).toDouble()
            val a = ((v - 62) / 88).coerceIn(0.0, 1.0)
            val alpha = a.pow(0.8) * 0.9
            val cold = ((v - 185) / 50).coerceIn(0.0, 1.0)
            px[i] = Color.argb((alpha * 255).toInt(), (255 * (1 - 0.3 * cold)).toInt(), (255 * (1 - 0.1 * cold)).toInt(), 255)
        }
        return Bitmap.createBitmap(px, w, h, Bitmap.Config.ARGB_8888)
    }

    /** Lightning frames → each frame shows every flash seen so far, coloured by its age (bright yellow
     *  under 10 minutes, orange to 30, faded brown to 90), so the storm's track shows. */
    fun lightningHistory(raw: List<ImageFrame>): List<ImageFrame> {
        val first = raw.firstOrNull()?.bitmap ?: return emptyList()
        val w = first.width; val h = first.height; val n = w * h
        val usable = raw.filter { it.bitmap.width == w && it.bitmap.height == h }
        val alphas = usable.map { f -> IntArray(n).also { px -> f.bitmap.getPixels(px, 0, w, 0, 0, w, h); for (i in 0 until n) px[i] = (px[i] ushr 24) and 0xFF } }
        val frames = app.muzn.core.WxCore.lightningHistory(alphas, usable.map { it.time / 60_000.0 })
        return usable.indices.map { k -> ImageFrame(usable[k].time, Bitmap.createBitmap(frames[k], w, h, Bitmap.Config.ARGB_8888)) }
    }

    fun translucent(src: Bitmap): Bitmap {
        val out = Bitmap.createBitmap(src.width, src.height, Bitmap.Config.ARGB_8888)
        Canvas(out).drawBitmap(src, 0f, 0f, Paint().apply { alpha = 217 })
        return out
    }
}

/** Live radar from RainViewer (free API: ~2 h, every 10 min, zoom ≤ 7). Coverage in KSA is partial. */
object RadarService {
    /** Tiles already downloaded (a past frame never changes) and the requests made in the last minute. */
    private val tiles = object : android.util.LruCache<String, ByteArray>(12_000_000) { override fun sizeOf(key: String, value: ByteArray) = value.size + 64 }
    private val used = ArrayDeque<Pair<Long, Int>>()
    private fun tileUrl(host: String, path: String, z: Int, x: Int, y: Int) = "$host$path/256/$z/$x/$y/2/1_1.png"
    @Synchronized private fun remaining(): Int {
        val from = System.currentTimeMillis() - 60_000
        while (used.isNotEmpty() && used.first().first < from) used.removeFirst()
        return 90 - used.sumOf { it.second }
    }
    @Synchronized private fun spend(n: Int) { used.addLast(System.currentTimeMillis() to n) }

    suspend fun load(n: Double, s: Double, e: Double, w: Double): ImageLayer? = coroutineScope {
        val maps = runCatching { JSONObject(Api.text("https://api.rainviewer.com/public/weather-maps.json", 15_000)) }.getOrNull() ?: return@coroutineScope null
        val host = maps.getString("host")
        val past = maps.getJSONObject("radar").getJSONArray("past")
        val frames = (max(0, past.length() - 12) until past.length()).map { past.getJSONObject(it) }
        val span = min(80.0, max(1.0, max(n - s, e - w) * 1.3))
        val z = floor(log2(360 * 2.6 / span)).toInt().coerceIn(3, 7)
        val nTiles = 1 shl z
        val cLat = (n + s) / 2; val cLon = (e + w) / 2
        fun tx(lon: Double) = ((lon + 180) / 360 * nTiles).toInt().coerceIn(0, nTiles - 1)
        fun ty(lat: Double) = ((1 - ln(tan(Math.toRadians(lat)) + 1 / Math.cos(Math.toRadians(lat))) / PI) / 2 * nTiles).toInt().coerceIn(0, nTiles - 1)
        val x0 = tx(cLon - span / 2); val x1 = tx(cLon + span / 2)
        val y0 = ty(min(80.0, cLat + span / 2)); val y1 = ty(max(-80.0, cLat - span / 2))
        if ((x1 - x0 + 1) * (y1 - y0 + 1) > 16) return@coroutineScope null
        fun tileLon(x: Int) = x.toDouble() / nTiles * 360 - 180
        fun tileLat(y: Int) = Math.toDegrees(atan(Math.sinh(PI * (1 - 2.0 * y / nTiles))))
        // 3.4: stay under the free limit (100 requests a minute): cached tiles are free, then as many frames as fit, newest first.
        val newest = frames.reversed()
        val costs = newest.map { f -> var n = 0; for (x in x0..x1) for (y in y0..y1) if (tiles.get(tileUrl(host, f.getString("path"), z, x, y)) == null) n++; n }
        val count = MuznCore.radarFrames(costs, remaining())
        spend(costs.take(count).sum())
        val got = newest.take(count).map { f ->
            async {
                runCatching {
                    val cols = x1 - x0 + 1; val rows = y1 - y0 + 1
                    val out = Bitmap.createBitmap(cols * 256, rows * 256, Bitmap.Config.ARGB_8888)
                    val c = Canvas(out); var any = false
                    for (x in x0..x1) for (y in y0..y1) {
                        val u = tileUrl(host, f.getString("path"), z, x, y)
                        val b = tiles.get(u) ?: runCatching { Api.bytes(u, 20_000, retry = false) }.getOrNull()?.also { tiles.put(u, it) } ?: continue
                        val bm = BitmapFactory.decodeByteArray(b, 0, b.size) ?: continue
                        c.drawBitmap(bm, ((x - x0) * 256).toFloat(), ((y - y0) * 256).toFloat(), null); any = true
                    }
                    if (any) ImageFrame(f.getLong("time") * 1000, out) else null
                }.getOrNull()
            }
        }.awaitAll().filterNotNull().sortedBy { it.time }
        if (got.isEmpty()) null else ImageLayer("radar", tileLat(y0), tileLat(y1 + 1), tileLon(x1 + 1), tileLon(x0), got)
    }
}

