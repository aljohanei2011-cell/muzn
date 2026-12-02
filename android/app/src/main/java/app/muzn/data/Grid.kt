package app.muzn.data

import android.graphics.Bitmap
import android.graphics.Color
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/** A coarse lat/lon grid of hourly forecasts used to paint the map layers. Row 0 is north. */
import app.muzn.core.MuznCore
import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale

// Forecast grid for the map (ported from Shaqran): hourly model forecasts over the visible area,
// painted as layers and used for wind streamlines and storm cells. Muzn adds a model choice and a denser grid.
class WeatherGrid(
    val minLat: Double, val maxLat: Double, val minLon: Double, val maxLon: Double,
    val rows: Int, val cols: Int, val times: LongArray,
    val precip: List<DoubleArray>, val cloud: List<DoubleArray>, val storm: List<IntArray>,
    val temp: List<DoubleArray>, val wind: List<DoubleArray>, val windDir: List<DoubleArray>,
    val steerSpeed: List<DoubleArray>, val steerDir: List<DoubleArray>,
    val low: List<DoubleArray>, val mid: List<DoubleArray>, val high: List<DoubleArray>,
    val humidity: List<DoubleArray>, val pressure: List<DoubleArray>, val cape: List<DoubleArray>
) {
    val stamp = "$minLat-$minLon-${times.firstOrNull()}"
    fun coord(r: Int, c: Int): Pair<Double, Double> =
        (maxLat - (maxLat - minLat) * r / (rows - 1).coerceAtLeast(1)) to (minLon + (maxLon - minLon) * c / (cols - 1).coerceAtLeast(1))
    fun covers(n: Double, s: Double, e: Double, w: Double): Boolean =
        s >= minLat && n <= maxLat && w >= minLon && e <= maxLon && (maxLat - minLat) < (n - s) * 3

    data class StormCell(val lat: Double, val lon: Double, val level: Int, val speed: Double, val fromDeg: Double)

    fun stormCells(hour: Int): List<StormCell> {
        val s = storm.getOrNull(hour) ?: return emptyList()
        val seen = BooleanArray(rows * cols); val out = mutableListOf<StormCell>()
        for (start in s.indices) {
            if (s[start] < 2 || seen[start]) continue
            val stack = ArrayDeque<Int>(); val members = mutableListOf<Int>()
            stack.add(start); seen[start] = true
            while (stack.isNotEmpty()) {
                val i = stack.removeLast(); members += i
                val r = i / cols; val c = i % cols
                for (dr in -1..1) for (dc in -1..1) {
                    val nr = r + dr; val nc = c + dc
                    if (nr !in 0 until rows || nc !in 0 until cols) continue
                    val j = nr * cols + nc
                    if (!seen[j] && s[j] >= 2) { seen[j] = true; stack.add(j) }
                }
            }
            var lat = 0.0; var lon = 0.0; var u = 0.0; var v = 0.0; var best = 0
            for (i in members) {
                val (la, lo) = coord(i / cols, i % cols); lat += la; lon += lo; best = maxOf(best, s[i])
                val sp = steerSpeed[hour][i]; val d = Math.toRadians(steerDir[hour][i])
                u += -sp * sin(d); v += -sp * cos(d)
            }
            val n = members.size.toDouble(); u /= n; v /= n
            var from = Math.toDegrees(atan2(-u, -v)); if (from < 0) from += 360
            out += StormCell(lat / n, lon / n, best, sqrt(u * u + v * v), from)
        }
        return out
    }
}

enum class MapModel(val label: String, val apiId: String?) {
    BEST("الأفضل", null), ECMWF("ECMWF", "ecmwf_ifs"), GFS("GFS", "gfs_seamless"), AIFS("AIFS", "ecmwf_aifs025_single"), ICON("ICON", "icon_seamless")
}

data class GridReading(val time: Long, val temp: Double, val wind: Double, val windDir: Double, val rain: Double, val cloud: Double, val pressure: Double)

fun WeatherGrid.reading(lat: Double, lon: Double, hour: Int): GridReading? {
    val fx = (lon - minLon) / (maxLon - minLon); val fy = (maxLat - lat) / (maxLat - minLat)
    if (fx !in 0.0..1.0 || fy !in 0.0..1.0 || hour !in times.indices) return null
    val u = DoubleArray(wind[hour].size) { -wind[hour][it] * sin(Math.toRadians(windDir[hour][it])) }
    val v = DoubleArray(wind[hour].size) { -wind[hour][it] * cos(Math.toRadians(windDir[hour][it])) }
    val uu = GridPainter.sample(this, u, fx, fy); val vv = GridPainter.sample(this, v, fx, fy)
    var from = Math.toDegrees(atan2(-uu, -vv)); if (from < 0) from += 360
    return GridReading(times[hour], GridPainter.sample(this, temp[hour], fx, fy), sqrt(uu * uu + vv * vv), from,
        GridPainter.sample(this, precip[hour], fx, fy), GridPainter.sample(this, cloud[hour], fx, fy), GridPainter.sample(this, pressure[hour], fx, fy))
}

object GridService {
    const val SIZE = 13
    private val vars = listOf("precipitation", "cloud_cover", "weather_code", "cape", "precipitation_probability", "temperature_2m",
        "wind_speed_10m", "wind_direction_10m", "wind_speed_700hPa", "wind_direction_700hPa",
        "cloud_cover_low", "cloud_cover_mid", "cloud_cover_high", "relative_humidity_2m", "pressure_msl")

    suspend fun load(n: Double, s: Double, e: Double, w: Double, model: MapModel): WeatherGrid {
        val span = min(36.0, max(2.0, max(n - s, e - w) * 1.3))
        val cLat = (n + s) / 2; val cLon = (e + w) / 2
        val minLat = max(-80.0, cLat - span / 2); val maxLat = min(80.0, cLat + span / 2)
        val minLon = cLon - span / 2; val maxLon = cLon + span / 2
        val lats = ArrayList<String>(); val lons = ArrayList<String>()
        for (r in 0 until SIZE) for (c in 0 until SIZE) {
            lats += String.format(Locale.US, "%.3f", maxLat - (maxLat - minLat) * r / (SIZE - 1))
            lons += String.format(Locale.US, "%.3f", minLon + (maxLon - minLon) * c / (SIZE - 1))
        }
        val q = mutableMapOf("latitude" to lats.joinToString(","), "longitude" to lons.joinToString(","), "hourly" to vars.joinToString(","),
            "forecast_hours" to "73", "timezone" to "GMT", "timeformat" to "unixtime")
        model.apiId?.let { q["models"] = it }
        val raw = Api.text(Api.url("https://api.open-meteo.com/v1/forecast", q), 45_000).trim()
        val list = if (raw.startsWith("[")) JSONArray(raw).objects() else listOf(JSONObject(raw))
        require(list.size == SIZE * SIZE)
        val hs = list.map { it.getJSONObject("hourly") }
        val times = hs[0].longs("time")
        val count = times.size
        require(count > 0)
        val cols = vars.associateWith { v -> hs.map { it.nums(v) } }
        fun field(v: String, fallback: Double = 0.0) = (0 until count).map { h -> DoubleArray(hs.size) { cols[v]!![it].getOrNull(h) ?: fallback } }
        val code = field("weather_code"); val cape = field("cape"); val prob = field("precipitation_probability"); val precip = field("precipitation")
        val storm = (0 until count).map { h -> IntArray(hs.size) { MuznCore.lightningLevel(code[h][it].toInt(), cape[h][it], prob[h][it], precip[h][it]) } }
        return WeatherGrid(minLat, maxLat, minLon, maxLon, SIZE, SIZE, LongArray(count) { times[it] * 1000 },
            precip, field("cloud_cover"), storm, field("temperature_2m"), field("wind_speed_10m"), field("wind_direction_10m"),
            field("wind_speed_700hPa"), field("wind_direction_700hPa"), field("cloud_cover_low"), field("cloud_cover_mid"), field("cloud_cover_high"),
            field("relative_humidity_2m"), field("pressure_msl", 1013.0), cape)
    }
}
typealias RGB = Triple<Double, Double, Double>

object GridPainter {
    fun sample(g: WeatherGrid, a: DoubleArray, x: Double, y: Double): Double {
        val gx = x * (g.cols - 1); val gy = y * (g.rows - 1)
        val x0 = gx.toInt().coerceIn(0, g.cols - 1); val y0 = gy.toInt().coerceIn(0, g.rows - 1)
        val x1 = min(g.cols - 1, x0 + 1); val y1 = min(g.rows - 1, y0 + 1)
        val fx = gx - x0; val fy = gy - y0
        val top = a[y0 * g.cols + x0] + (a[y0 * g.cols + x1] - a[y0 * g.cols + x0]) * fx
        val bot = a[y1 * g.cols + x0] + (a[y1 * g.cols + x1] - a[y1 * g.cols + x0]) * fx
        return top + (bot - top) * fy
    }

    private fun paint(colour: (Double, Double) -> DoubleArray): Bitmap {
        val w = 200; val h = 200; val px = IntArray(w * h)
        for (y in 0 until h) for (x in 0 until w) {
            val c = colour(x / (w - 1.0), y / (h - 1.0))
            px[y * w + x] = Color.argb((c[3] * 255).toInt().coerceIn(0, 255), c[0].toInt().coerceIn(0, 255), c[1].toInt().coerceIn(0, 255), c[2].toInt().coerceIn(0, 255))
        }
        return Bitmap.createBitmap(px, w, h, Bitmap.Config.ARGB_8888)
    }

    fun ramp(v: Double, stops: List<Pair<Double, RGB>>): RGB {
        if (v <= stops.first().first) return stops.first().second
        if (v >= stops.last().first) return stops.last().second
        for (i in 1 until stops.size) if (v <= stops[i].first) {
            val (a, ca) = stops[i - 1]; val (b, cb) = stops[i]; val t = (v - a) / (b - a)
            return RGB(ca.first + (cb.first - ca.first) * t, ca.second + (cb.second - ca.second) * t, ca.third + (cb.third - ca.third) * t)
        }
        return stops.last().second
    }

    fun rainRGB(mm: Double): RGB = when {
        mm < 1 -> RGB(47.0, 123.0, 255.0); mm < 2.5 -> RGB(46.0, 212.0, 122.0); mm < 5 -> RGB(255.0, 194.0, 26.0)
        mm < 10 -> RGB(255.0, 138.0, 31.0); else -> RGB(255.0, 59.0, 78.0)
    }

    private fun over(base: DoubleArray, c: RGB, a: Double): DoubleArray {
        val outA = a + base[3] * (1 - a); if (outA <= 0) return base
        return doubleArrayOf((c.first * a + base[0] * base[3] * (1 - a)) / outA, (c.second * a + base[1] * base[3] * (1 - a)) / outA,
            (c.third * a + base[2] * base[3] * (1 - a)) / outA, outA)
    }

    fun forecast(g: WeatherGrid, hour: Int, clouds: Boolean, rain: Boolean): Bitmap? {
        val P = g.precip.getOrNull(hour) ?: return null; val C = g.cloud[hour]
        return paint { x, y ->
            var px = doubleArrayOf(0.0, 0.0, 0.0, 0.0)
            if (clouds) { val ca = max(0.0, sample(g, C, x, y) / 100 - 0.15) * 0.62; px = doubleArrayOf(235.0, 240.0, 250.0, ca) }
            if (rain) { val mm = sample(g, P, x, y); if (mm >= 0.1) px = over(px, rainRGB(mm), min(0.85, 0.45 + mm / 12)) }
            px
        }
    }

    val tempStops = listOf(-5.0 to RGB(120.0, 80.0, 220.0), 0.0 to RGB(60.0, 110.0, 255.0), 10.0 to RGB(40.0, 200.0, 230.0),
        18.0 to RGB(60.0, 210.0, 120.0), 25.0 to RGB(250.0, 220.0, 60.0), 31.0 to RGB(255.0, 150.0, 40.0),
        37.0 to RGB(240.0, 60.0, 50.0), 44.0 to RGB(170.0, 20.0, 90.0))
    val totalStops = listOf(0.5 to RGB(140.0, 200.0, 255.0), 2.0 to RGB(47.0, 123.0, 255.0), 5.0 to RGB(46.0, 212.0, 122.0),
        10.0 to RGB(255.0, 214.0, 40.0), 25.0 to RGB(255.0, 138.0, 31.0), 50.0 to RGB(255.0, 59.0, 78.0), 100.0 to RGB(170.0, 60.0, 220.0))
    val humidityStops = listOf(0.0 to RGB(200.0, 130.0, 60.0), 20.0 to RGB(230.0, 190.0, 110.0), 40.0 to RGB(200.0, 220.0, 160.0),
        60.0 to RGB(90.0, 200.0, 200.0), 80.0 to RGB(40.0, 120.0, 230.0), 100.0 to RGB(40.0, 50.0, 170.0))
    val capeStops = listOf(300.0 to RGB(255.0, 240.0, 120.0), 800.0 to RGB(255.0, 200.0, 40.0), 1500.0 to RGB(255.0, 120.0, 30.0),
        2500.0 to RGB(230.0, 40.0, 60.0), 3500.0 to RGB(190.0, 40.0, 200.0))

    fun temp(g: WeatherGrid, hour: Int): Bitmap? { val T = g.temp.getOrNull(hour) ?: return null
        return paint { x, y -> val c = ramp(sample(g, T, x, y), tempStops); doubleArrayOf(c.first, c.second, c.third, 0.55) } }

    fun totals(g: WeatherGrid, hours: Int): DoubleArray {
        val sum = DoubleArray(g.rows * g.cols)
        for (h in 0 until min(hours, g.precip.size)) for (i in sum.indices) sum[i] += g.precip[h][i]
        return sum
    }
    fun total(g: WeatherGrid, hours: Int): Bitmap { val S = totals(g, hours)
        return paint { x, y -> val v = sample(g, S, x, y)
            if (v < 0.5) doubleArrayOf(0.0, 0.0, 0.0, 0.0) else { val c = ramp(v, totalStops); doubleArrayOf(c.first, c.second, c.third, min(0.8, 0.45 + v / 60)) } } }

    fun cloudLevels(g: WeatherGrid, hour: Int): Bitmap? {
        if (hour !in g.low.indices) return null
        val L = g.low[hour]; val M = g.mid[hour]; val H = g.high[hour]
        return paint { x, y ->
            var px = doubleArrayOf(0.0, 0.0, 0.0, 0.0)
            for ((v, c) in listOf(sample(g, H, x, y) to RGB(190.0, 140.0, 255.0), sample(g, M, x, y) to RGB(120.0, 200.0, 255.0), sample(g, L, x, y) to RGB(245.0, 245.0, 245.0))) {
                val a = max(0.0, v / 100 - 0.1) * 0.6; if (a > 0) px = over(px, c, a)
            }
            px
        }
    }
    fun humidity(g: WeatherGrid, hour: Int): Bitmap? { val Hm = g.humidity.getOrNull(hour) ?: return null
        return paint { x, y -> val c = ramp(sample(g, Hm, x, y), humidityStops); doubleArrayOf(c.first, c.second, c.third, 0.5) } }
    fun cape(g: WeatherGrid, hour: Int): Bitmap? { val C = g.cape.getOrNull(hour) ?: return null
        return paint { x, y -> val v = sample(g, C, x, y)
            if (v < 300) doubleArrayOf(0.0, 0.0, 0.0, 0.0) else { val c = ramp(v, capeStops); doubleArrayOf(c.first, c.second, c.third, min(0.75, 0.3 + v / 5000)) } } }
    fun pressure(g: WeatherGrid, hour: Int): Bitmap? {
        val P = g.pressure.getOrNull(hour) ?: return null
        val w = 200; val h = 200
        val vals = DoubleArray(w * h) { sample(g, P, (it % w) / (w - 1.0), (it / w) / (h - 1.0)) }
        return paint { fx, fy ->
            val x = (fx * (w - 1)).toInt(); val y = (fy * (h - 1)).toInt(); val v = vals[y * w + x]; val band = floor(v / 2)
            val edge = (x + 1 < w && floor(vals[y * w + x + 1] / 2) != band) || (y + 1 < h && floor(vals[(y + 1) * w + x] / 2) != band)
            if (edge) doubleArrayOf(255.0, 255.0, 255.0, 0.9) else {
                val t = ((v - 1012) / 10).coerceIn(-1.0, 1.0)
                if (t < 0) doubleArrayOf(80.0, 130.0, 255.0, -t * 0.35) else doubleArrayOf(255.0, 160.0, 60.0, t * 0.35)
            }
        }
    }

    // Muzn 1.3: the difference between two models

    /** Per-cell difference A − B: metric 0 temperature (selected hour), 1 rain over the next 24 hours, 2 wind speed (selected hour). */
    fun diffField(a: WeatherGrid, b: WeatherGrid, hour: Int, metric: Int): DoubleArray? {
        if (a.rows != b.rows || a.cols != b.cols) return null
        return when (metric) {
            1 -> { val x = totals(a, 24); val y = totals(b, 24); DoubleArray(x.size) { x[it] - y[it] } }
            2 -> { val x = a.wind.getOrNull(hour) ?: return null; val y = b.wind.getOrNull(hour) ?: return null; DoubleArray(x.size) { x[it] - y[it] } }
            else -> { val x = a.temp.getOrNull(hour) ?: return null; val y = b.temp.getOrNull(hour) ?: return null; DoubleArray(x.size) { x[it] - y[it] } }
        }
    }

    /** The difference (units of the metric) that paints at full strength. */
    fun diffScale(metric: Int): Double = doubleArrayOf(4.0, 15.0, 15.0)[metric.coerceIn(0, 2)]

    /** Red where A is higher than B, blue where it is lower; transparent where they agree. */
    fun diffImage(a: WeatherGrid, b: WeatherGrid, hour: Int, metric: Int): Bitmap? {
        val d = diffField(a, b, hour, metric) ?: return null
        val scale = diffScale(metric)
        return paint { x, y ->
            val v = sample(a, d, x, y) / scale
            val m = min(1.0, kotlin.math.abs(v))
            if (m < 0.06) doubleArrayOf(0.0, 0.0, 0.0, 0.0)
            else if (v > 0) doubleArrayOf(230.0, 70.0, 60.0, 0.25 + 0.5 * m) else doubleArrayOf(50.0, 110.0, 240.0, 0.25 + 0.5 * m)
        }
    }

    /** Difference at one point (null outside the grid). */
    fun diffValue(a: WeatherGrid, b: WeatherGrid, lat: Double, lon: Double, hour: Int, metric: Int): Double? {
        val fx = (lon - a.minLon) / (a.maxLon - a.minLon); val fy = (a.maxLat - lat) / (a.maxLat - a.minLat)
        if (fx !in 0.0..1.0 || fy !in 0.0..1.0) return null
        val d = diffField(a, b, hour, metric) ?: return null
        return sample(a, d, fx, fy)
    }

    val windStops = listOf(0.0 to RGB(170.0, 200.0, 255.0), 10.0 to RGB(110.0, 190.0, 235.0), 20.0 to RGB(80.0, 200.0, 150.0),
        30.0 to RGB(250.0, 215.0, 60.0), 45.0 to RGB(255.0, 138.0, 31.0), 60.0 to RGB(230.0, 40.0, 60.0))
    fun wind(g: WeatherGrid, hour: Int): Bitmap? { val W = g.wind.getOrNull(hour) ?: return null
        return paint { x, y -> val c = ramp(sample(g, W, x, y), windStops); doubleArrayOf(c.first, c.second, c.third, 0.42) } }

    fun image(mode: String, g: WeatherGrid, hour: Int, clouds: Boolean, rain: Boolean): Bitmap? {
        val h = hour.coerceIn(0, (g.times.size - 1).coerceAtLeast(0))
        return when {
            mode == "temp" -> temp(g, h); mode.startsWith("total") -> total(g, mode.removePrefix("total").toIntOrNull() ?: 24)
            mode == "clouds3" -> cloudLevels(g, h); mode == "humidity" -> humidity(g, h); mode == "pressure" -> pressure(g, h)
            mode == "cape" -> cape(g, h); mode == "wind" -> wind(g, h); else -> forecast(g, h, clouds, rain)
        }
    }
}
