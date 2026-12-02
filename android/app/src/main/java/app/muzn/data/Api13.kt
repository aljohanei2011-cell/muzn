package app.muzn.data

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import app.muzn.core.MuznCore
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale
import java.util.TimeZone
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.max

/** Muzn 1.3 requests: tide, nearby lightning, records for the day, yesterday's check and road weather. Each fails quietly. */
object Api13 {

    // Tide (Open-Meteo Marine)

    suspend fun tide(lat: Double, lon: Double): TideInfo? = runCatching {
        val q = Api.ll(lat, lon); q["hourly"] = "sea_level_height_msl"; q["forecast_days"] = "3"
        val h = JSONObject(Api.text(Api.url("https://marine-api.open-meteo.com/v1/marine", q), 25_000)).getJSONObject("hourly")
        val times = h.longs("time").map { it.toDouble() }; val levels = h.nums("sea_level_height_msl")
        if (levels.none { it != null }) return@runCatching null
        val now = System.currentTimeMillis() / 1000.0
        val ex = MuznCore.tideExtremes(times, levels).filter { it.time >= now - 3600 && it.time <= now + 36 * 3600 }
        if (ex.isEmpty()) return@runCatching null
        val nearest = times.indices.minByOrNull { abs(times[it] - now) }
        val next = ex.firstOrNull { it.time > now }
        TideInfo(ex.take(4).map { TideEx((it.time * 1000).toLong(), it.level, it.high) }, nearest?.let { levels.getOrNull(it) }, next?.high)
    }.getOrNull()

    // Lightning near the place (MTG Lightning Imager, last frames)

    private fun litPixels(b: Bitmap): List<Pair<Int, Int>>? {
        val w = b.width; val h = b.height
        if (w <= 0 || h <= 0) return null
        val px = IntArray(w * h); b.getPixels(px, 0, w, 0, 0, w, h)
        val lit = ArrayList<Pair<Int, Int>>()
        for (y in 0 until h) for (x in 0 until w) if (((px[y * w + x] ushr 24) and 0xFF) > 40) lit += x to y
        // An image that is lit everywhere has no transparent background: not usable.
        return if (lit.size > w * h / 2) null else lit
    }

    /** Distance (km) to the nearest flash within about 100 km in the last half hour, and how old that frame is (minutes). */
    suspend fun lightning(lat: Double, lon: Double): Pair<Double, Int>? = runCatching {
        coroutineScope {
            val dLat = 0.9; val dLon = 0.9 / max(0.2, cos(Math.toRadians(lat)))
            val south = lat - dLat; val north = lat + dLat; val west = lon - dLon; val east = lon + dLon
            val bbox = String.format(Locale.US, "%.4f,%.4f,%.4f,%.4f", south, west, north, east)
            val step = 10 * 60_000L
            val now = System.currentTimeMillis()
            val latest = floor((now - 20 * 60_000L) / step.toDouble()).toLong() * step
            val fmt = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:00.000'Z'", Locale.US).apply { timeZone = TimeZone.getTimeZone("UTC") }
            val got = (0 until 3).map { k ->
                val t = latest - k * step
                async {
                    runCatching {
                        val url = Api.url(SatelliteService.BASE, mapOf("service" to "WMS", "version" to "1.3.0", "request" to "GetMap",
                            "layers" to SatelliteService.layerName("lightning"), "styles" to "", "crs" to "EPSG:4326", "bbox" to bbox,
                            "width" to "90", "height" to "90", "format" to "image/png", "transparent" to "true", "time" to fmt.format(t)))
                        val bytes = Api.bytes(url, 25_000)
                        val bm = BitmapFactory.decodeByteArray(bytes, 0, bytes.size) ?: return@runCatching null
                        val lit = litPixels(bm) ?: return@runCatching null
                        val km = MuznCore.nearestFlashKm(lit, bm.width, bm.height, north, south, east, west, lat, lon) ?: return@runCatching null
                        km to max(0, ((now - t) / 60_000).toInt())
                    }.getOrNull()
                }
            }.awaitAll().filterNotNull()
            got.minByOrNull { it.first }
        }
    }.getOrNull()

    // Records for today's date (ERA5 since 1996, cached for 90 days)

    suspend fun records(lat: Double, lon: Double): String? = runCatching {
        val file = File(Store.cacheDir(), String.format(Locale.US, "archive_%.2f_%.2f.json", lat, lon))
        val cached: String? = if (file.exists() && System.currentTimeMillis() - file.lastModified() < 90L * 86_400_000) withContext(Dispatchers.IO) { file.readText() } else null
        val raw: String = cached ?: run {
            val y = Calendar.getInstance().get(Calendar.YEAR) - 1
            val q = Api.ll(lat, lon); q["timeformat"] = "iso8601"; q["start_date"] = "1996-01-01"; q["end_date"] = "$y-12-31"
            q["daily"] = "temperature_2m_max,temperature_2m_min,precipitation_sum"
            val txt = Api.text(Api.url("https://archive-api.open-meteo.com/v1/archive", q), 40_000)
            withContext(Dispatchers.IO) { runCatching { file.writeText(txt) } }
            txt
        }
        val d = JSONObject(raw).getJSONObject("daily")
        val ta = d.getJSONArray("time"); val dates = List(ta.length()) { ta.getString(it) }
        val c = Calendar.getInstance()
        val r = withContext(Dispatchers.Default) {
            MuznCore.dayRecords(dates, d.nums("temperature_2m_max"), d.nums("temperature_2m_min"), d.nums("precipitation_sum"),
                c.get(Calendar.MONTH) + 1, c.get(Calendar.DAY_OF_MONTH))
        } ?: return@runCatching null
        MuznCore.recordsSentence(r)
    }.getOrNull()

    // Yesterday: what we forecast and what the station measured

    /** Highest temperature the airport station reported yesterday (needs at least eight reports). */
    suspend fun yesterdayMax(station: String): Double? = runCatching {
        val arr = JSONArray(Api.text("https://aviationweather.gov/api/data/metar?ids=$station&format=json&hours=48", 25_000)).objects()
        val start = Time.startOfDay(System.currentTimeMillis() - 86_400_000L); val end = Time.startOfDay(System.currentTimeMillis())
        val temps = arr.mapNotNull { m ->
            val t = m.num("obsTime") ?: return@mapNotNull null; val v = m.num("temp") ?: return@mapNotNull null
            val ms = (t * 1000).toLong(); if (ms in start until end) v else null
        }
        if (temps.size >= 8) temps.max() else null
    }.getOrNull()

    suspend fun verify(prefs: android.content.SharedPreferences, place: Place, station: String?): String? {
        val ck = "verify|${place.id}|${Verify.dayKey(System.currentTimeMillis())}"
        prefs.getString(ck, null)?.let { return it }
        val st = station ?: return null
        val fc = Verify.forecastMax(prefs, place, System.currentTimeMillis() - 86_400_000L) ?: return null
        val obs = yesterdayMax(st) ?: return null
        val s = MuznCore.verifySentence(fc, obs)
        prefs.edit().putString(ck, s).apply()
        return s
    }

    // Road weather (OSRM route, then one Open-Meteo request for every stop)

    suspend fun route(a: Place, b: Place): RouteLine? = runCatching {
        val url = String.format(Locale.US, "https://router.project-osrm.org/route/v1/driving/%.5f,%.5f;%.5f,%.5f?overview=simplified&geometries=geojson", a.lon, a.lat, b.lon, b.lat)
        val r = JSONObject(Api.text(url, 25_000)).getJSONArray("routes").getJSONObject(0)
        val cs = r.getJSONObject("geometry").getJSONArray("coordinates")
        val line = List(cs.length()) { val c = cs.getJSONArray(it); c.getDouble(1) to c.getDouble(0) }
        if (line.size < 2) null else RouteLine(line, r.getDouble("distance") / 1000, r.getDouble("duration"))
    }.getOrNull()

    private fun list(raw: String): List<JSONObject> = raw.trim().let { if (it.startsWith("[")) JSONArray(it).objects() else listOf(JSONObject(it)) }

    /** The weather at each stop at the moment the driver is expected to be there. [start] is milliseconds. */
    suspend fun roadWeather(route: RouteLine, start: Long): List<RoadPoint>? = runCatching {
        val pts = MuznCore.routePoints(route.line, route.seconds)
        if (pts.size < 2) return@runCatching null
        val lats = pts.joinToString(",") { String.format(Locale.US, "%.3f", it.lat) }
        val lons = pts.joinToString(",") { String.format(Locale.US, "%.3f", it.lon) }
        val base = mapOf("latitude" to lats, "longitude" to lons, "timezone" to "GMT", "timeformat" to "unixtime", "forecast_days" to "4")
        val weather = list(Api.text(Api.url("https://api.open-meteo.com/v1/forecast",
            base + ("hourly" to "precipitation,wind_gusts_10m,visibility,weather_code,cape,precipitation_probability,temperature_2m")), 40_000))
        val dust = runCatching { list(Api.text(Api.url("https://air-quality-api.open-meteo.com/v1/air-quality", base + ("hourly" to "dust")), 30_000)) }.getOrDefault(emptyList())
        if (weather.size != pts.size) return@runCatching null
        val out = ArrayList<RoadPoint>()
        pts.forEachIndexed { i, p ->
            val h = weather[i].optJSONObject("hourly") ?: return@forEachIndexed
            val t = h.longs("time")
            val target = start / 1000.0 + p.etaSec
            val k = t.indices.minByOrNull { abs(t[it] - target) } ?: return@forEachIndexed
            if (abs(t[k] - target) > 5400) return@forEachIndexed
            fun v(key: String): Double? = h.nums(key).getOrNull(k)
            var dustLevel = 0
            dust.getOrNull(i)?.optJSONObject("hourly")?.let { dh ->
                val j = dh.longs("time").indexOf(t[k])
                if (j >= 0) dh.nums("dust").getOrNull(j)?.let { dustLevel = MuznCore.dustLevel(it) }
            }
            val precip = v("precipitation") ?: 0.0
            val lightning = MuznCore.lightningLevel((v("weather_code") ?: 0.0).toInt(), v("cape") ?: 0.0, v("precipitation_probability") ?: 0.0, precip)
            val r = MuznCore.routeLevel(precip, v("wind_gusts_10m") ?: 0.0, v("visibility"), dustLevel, lightning)
            out += RoadPoint(p.km, p.lat, p.lon, start + (p.etaSec * 1000).toLong(), r.first, r.second, v("temperature_2m") ?: 0.0)
        }
        if (out.size >= 2) out else null
    }.getOrNull()
}
