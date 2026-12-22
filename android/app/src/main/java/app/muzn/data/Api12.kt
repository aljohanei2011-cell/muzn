package app.muzn.data

import android.content.Context
import app.muzn.R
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
import java.util.Locale

/** Muzn 1.2 sources: NCM warnings (CAP), EUMETSAT satellite rain and storm cells, GDACS, EC46, sea, past rain, wadis. Each fails quietly. */
object Api12 {
    private fun tag(s: String, t: String): String? {
        val a = s.indexOf("<$t>").takeIf { it >= 0 } ?: return null
        val b = s.indexOf("</$t>", a).takeIf { it >= 0 } ?: return null
        return s.substring(a + t.length + 2, b).trim()
    }

    private fun tags(s: String, t: String): List<String> {
        val out = mutableListOf<String>(); var from = 0
        while (true) {
            val a = s.indexOf("<$t>", from); if (a < 0) break
            val b = s.indexOf("</$t>", a); if (b < 0) break
            out += s.substring(a + t.length + 2, b); from = b + t.length + 3
        }
        return out
    }

    private fun iso(s: String?): Long? = s?.let { v ->
        runCatching { java.time.OffsetDateTime.parse(v).toInstant().toEpochMilli() }.getOrNull()
    }

    fun parseCap(x: String, id: String): Warning? {
        val info = tag(x, "info") ?: return null
        val onset = iso(tag(info, "onset") ?: tag(info, "effective")) ?: System.currentTimeMillis()
        val expires = iso(tag(info, "expires")) ?: return null
        val headline = tag(info, "headline") ?: ""
        val areas = tags(info, "area")
        val polys = areas.flatMap { a -> tags(a, "polygon").map { p -> MuznCore.capPolygon(p).flatMap { listOf(it.first, it.second) } } }
        return Warning(id, tag(info, "event") ?: "", headline, MuznCore.warningLevel(headline, tag(info, "severity") ?: ""),
            areas.mapNotNull { tag(it, "areaDesc") }.joinToString("، "), tag(info, "description") ?: "", onset, expires, polys)
    }

    /** Current warnings in the kingdom; each alert is fetched once and cached (alerts never change once issued). */
    class WarningFeed(val list: List<Warning>, /** False when some alerts in the list could not be read. */ val complete: Boolean)

    suspend fun warnings(ctx: Context): WarningFeed? = runCatching {
        val rss = Api.text("https://www.ncm.gov.sa/ar/cap-alerts")
        val f = File(File(ctx.cacheDir, "wx").apply { mkdirs() }, "cap_cache.json")
        val cache = mutableMapOf<String, Warning>()
        runCatching { JSONArray(withContext(Dispatchers.IO) { f.readText() }).objects().forEach { Warning.from(it).let { w -> cache[w.id] = w } } }
        val items = tags(rss, "item").mapNotNull { it ->
            val link = tag(it, "link") ?: return@mapNotNull null
            (tag(it, "guid") ?: link).trim('{', '}') to link
        }
        var complete = true
        coroutineScope {
            items.filter { cache[it.first] == null }.map { (id, link) ->
                async {
                    val x = runCatching { Api.text(link, 15_000) }.getOrNull()
                    if (x == null) complete = false
                    x?.let { runCatching { parseCap(it, id) }.getOrNull() }
                }
            }.awaitAll().filterNotNull().forEach { cache[it.id] = it }
        }
        val now = System.currentTimeMillis()
        val keep = cache.values.filter { it.expires > now - 3_600_000 }
        withContext(Dispatchers.IO) { f.writeText(JSONArray(keep.map { it.json() }).toString()) }
        val live = items.map { it.first }.toSet()
        WarningFeed(keep.filter { it.id in live && it.expires > now }.sortedWith(compareByDescending<Warning> { it.level }.thenBy { it.onset }), complete)
    }.getOrNull()

    /** True when the H SAF satellite rain estimate (H63) shows rain at the place. */
    suspend fun satelliteRain(lat: Double, lon: Double): Boolean? = runCatching {
        val b = String.format(Locale.US, "%.3f,%.3f,%.3f,%.3f", lat - 0.06, lon - 0.06, lat + 0.06, lon + 0.06)
        val u = Api.url("https://view.eumetsat.int/geoserver/ows", mapOf("service" to "WMS", "version" to "1.3.0", "request" to "GetFeatureInfo",
            "layers" to "msg_iodc:h63", "query_layers" to "msg_iodc:h63", "crs" to "EPSG:4326", "bbox" to b, "width" to "5", "height" to "5",
            "i" to "2", "j" to "2", "info_format" to "application/json"))
        val p = JSONObject(Api.text(u, 15_000)).getJSONArray("features").getJSONObject(0).getJSONObject("properties")
        listOf("RED_BAND", "GREEN_BAND", "BLUE_BAND").sumOf { p.optDouble(it, 0.0) } > 0
    }.getOrNull()

    /** Thunderstorm cells (NWC SAF RDT) within ~250 km, nearest first. */
    suspend fun storms(lat: Double, lon: Double): List<StormNow> = runCatching {
        val b = String.format(Locale.US, "%.2f,%.2f,%.2f,%.2f,urn:ogc:def:crs:EPSG::4326", lat - 2.3, lon - 2.5, lat + 2.3, lon + 2.5)
        val u = Api.url("https://view.eumetsat.int/geoserver/ows", mapOf("service" to "WFS", "version" to "2.0.0", "request" to "GetFeature",
            "typeNames" to "msg_fes:rdt", "bbox" to b, "outputFormat" to "application/json", "count" to "60"))
        val fs = JSONObject(Api.text(u)).getJSONArray("features").objects()
        val newest = fs.mapNotNull { it.optJSONObject("properties")?.optString("time")?.takeIf { s -> s.isNotEmpty() } }.maxOrNull()
        fs.mapNotNull { f ->
            val p = f.optJSONObject("properties") ?: return@mapNotNull null
            if (newest != null && p.optString("time") != newest) return@mapNotNull null
            val c = centroid(f.optJSONObject("geometry")) ?: return@mapNotNull null
            val dir = p.optDouble("MvtDirecti", 0.0).takeIf { !it.isNaN() } ?: 0.0
            val speed = (p.optDouble("MvtSpeed", 0.0).takeIf { !it.isNaN() } ?: 0.0) * 3.6
            StormNow(c.first, c.second, dir, speed, MuznCore.stormArrival(c.first, c.second, dir, speed, lat, lon), MuznCore.distanceKm(c.first, c.second, lat, lon))
        }.sortedBy { it.km }
    }.getOrDefault(emptyList())

    private fun centroid(g: JSONObject?): Pair<Double, Double>? {
        val coords = g?.opt("coordinates") ?: return null
        val pts = mutableListOf<Pair<Double, Double>>()
        fun walk(o: Any?) {
            if (o !is JSONArray) return
            if (o.length() >= 2 && o.opt(0) is Number) { pts += o.getDouble(1) to o.getDouble(0); return }
            for (i in 0 until o.length()) walk(o.opt(i))
        }
        walk(coords)
        if (pts.isEmpty()) return null
        return pts.sumOf { it.first } / pts.size to pts.sumOf { it.second } / pts.size
    }

    /** Current tropical cyclones (GDACS) within `withinKm`. */
    suspend fun cyclones(lat: Double, lon: Double, withinKm: Double = 2200.0): List<Cyclone> = runCatching {
        val fs = JSONObject(Api.text("https://www.gdacs.org/gdacsapi/api/events/geteventlist/SEARCH?eventlist=TC&alertlevel=Green;Orange;Red")).getJSONArray("features").objects()
        fs.mapNotNull { f ->
            val p = f.optJSONObject("properties") ?: return@mapNotNull null
            if (p.optString("iscurrent") != "true") return@mapNotNull null
            val c = f.optJSONObject("geometry")?.optJSONArray("coordinates") ?: return@mapNotNull null
            if (c.length() < 2) return@mapNotNull null
            val km = MuznCore.distanceKm(lat, lon, c.getDouble(1), c.getDouble(0))
            if (km > withinKm) return@mapNotNull null
            val lvl = p.optString("alertlevel", "Green")
            val sev = p.optJSONObject("severitydata")?.num("severity")?.let { "رياح حتى ${it.toInt()} كم/س" } ?: ""
            Cyclone(p.optString("eventname", "إعصار"), if (lvl == "Red") "أحمر" else if (lvl == "Orange") "برتقالي" else "أخضر", km, sev, p.optString("country"))
        }.sortedBy { it.km }
    }.getOrDefault(emptyList())

    /** ECMWF extended range: weekly anomalies against normal. */
    suspend fun weeks(lat: Double, lon: Double): List<WeekOutlook> = runCatching {
        val q = Api.ll(lat, lon); q["weekly"] = "temperature_2m_anomaly,precipitation_anomaly"; q["models"] = "ecmwf_ec46"; q["forecast_days"] = "46"
        q["timeformat"] = "iso8601"
        val w = JSONObject(Api.text(Api.url("https://seasonal-api.open-meteo.com/v1/seasonal", q), 25_000)).getJSONObject("weekly")
        val times = w.getJSONArray("time"); val t = w.nums("temperature_2m_anomaly"); val r = w.nums("precipitation_anomaly")
        val f = SimpleDateFormat("yyyy-MM-dd", Locale.US)
        val today = Time.startOfDay(System.currentTimeMillis())
        (0 until times.length()).mapNotNull { i ->
            val d = runCatching { f.parse(times.getString(i))?.time }.getOrNull() ?: return@mapNotNull null
            val a = t.getOrNull(i) ?: return@mapNotNull null
            if (d + 6 * 86_400_000L < today) null else WeekOutlook(d, a, r.getOrNull(i) ?: 0.0)
        }
    }.getOrDefault(emptyList())

    suspend fun sea(lat: Double, lon: Double): SeaNow? = runCatching {
        val q = Api.ll(lat, lon); q["current"] = "wave_height,wave_period,sea_surface_temperature"
        val c = JSONObject(Api.text(Api.url("https://marine-api.open-meteo.com/v1/marine", q), 15_000)).getJSONObject("current")
        c.num("wave_height")?.let { SeaNow(it, c.num("wave_period"), c.num("sea_surface_temperature")) }
    }.getOrNull()

    /** Rain in the last 24 hours and 7 days (model analysis). */
    suspend fun pastRain(lat: Double, lon: Double): Pair<Double, Double>? = runCatching {
        val q = Api.ll(lat, lon); q["hourly"] = "precipitation"; q["past_days"] = "7"; q["forecast_days"] = "1"
        val h = JSONObject(Api.text(Api.url("https://api.open-meteo.com/v1/forecast", q))).getJSONObject("hourly")
        val t = h.longs("time"); val p = h.nums("precipitation")
        val now = System.currentTimeMillis() / 1000
        var day = 0.0; var week = 0.0
        t.indices.filter { t[it] <= now }.forEach { i -> val v = p.getOrNull(i) ?: 0.0; week += v; if (t[i] > now - 86_400) day += v }
        day to week
    }.getOrNull()

    // Wadis

    private class Way(val name: Int, val lat: DoubleArray, val lon: DoubleArray)
    private var wadiNames: List<String> = emptyList()
    private var wadiWays: List<Way> = emptyList()

    private fun loadWadis(ctx: Context) {
        if (wadiWays.isNotEmpty()) return
        val d = runCatching { ctx.resources.openRawResource(R.raw.wadis).use { it.readBytes() } }.getOrNull() ?: return
        if (d.size < 8) return
        var o = 3
        fun u16(): Int { val v = (d[o].toInt() and 0xFF) or ((d[o + 1].toInt() and 0xFF) shl 8); o += 2; return v }
        fun u32(): Int { val v = (d[o].toInt() and 0xFF) or ((d[o + 1].toInt() and 0xFF) shl 8) or ((d[o + 2].toInt() and 0xFF) shl 16) or ((d[o + 3].toInt() and 0xFF) shl 24); o += 4; return v }
        val names = List(u32()) { val l = u16(); val s = String(d, o, l, Charsets.UTF_8); o += l; s }
        val ways = List(u32()) {
            val ni = u16(); val n = u16()
            val la = DoubleArray(n); val lo = DoubleArray(n)
            for (k in 0 until n) { la[k] = u16() / 2000.0 + 15; lo[k] = u16() / 2000.0 + 33 }
            Way(ni, la, lo)
        }
        wadiNames = names; wadiWays = ways
    }

    /** Valleys within `radiusKm`, scored by forecast rain over their points. */
    suspend fun wadis(ctx: Context, lat: Double, lon: Double, radiusKm: Double = 20.0): List<WadiRisk> = runCatching {
        val near = withContext(Dispatchers.Default) {
            loadWadis(ctx)
            val m = mutableMapOf<Int, Pair<Double, MutableList<Pair<Double, Double>>>>()
            for (w in wadiWays) {
                val d = w.lat.indices.minOf { MuznCore.distanceKm(lat, lon, w.lat[it], w.lon[it]) }
                if (d > radiusKm) continue
                val pts = w.lat.indices.map { w.lat[it] to w.lon[it] }
                val e = m[w.name]
                if (e != null) { e.second += pts; m[w.name] = minOf(e.first, d) to e.second } else m[w.name] = d to pts.toMutableList()
            }
            m.entries.sortedBy { it.value.first }.take(6)
        }
        if (near.isEmpty()) return@runCatching emptyList()
        val lats = mutableListOf<String>(); val lons = mutableListOf<String>(); val owner = mutableListOf<Int>()
        near.forEachIndexed { k, e ->
            val pts = e.value.second
            for (j in setOf(0, pts.size / 2, pts.size - 1).sorted()) {
                lats += String.format(Locale.US, "%.3f", pts[j].first); lons += String.format(Locale.US, "%.3f", pts[j].second); owner += k
            }
        }
        val raw = Api.text(Api.url("https://api.open-meteo.com/v1/forecast", mapOf("latitude" to lats.joinToString(","), "longitude" to lons.joinToString(","),
            "hourly" to "precipitation", "forecast_hours" to "24", "timezone" to "GMT", "timeformat" to "unixtime")))
        val list = if (raw.trimStart().startsWith("[")) JSONArray(raw).objects() else listOf(JSONObject(raw))
        val rain = DoubleArray(near.size)
        list.forEachIndexed { i, o ->
            if (i >= owner.size) return@forEachIndexed
            val s = o.optJSONObject("hourly")?.nums("precipitation")?.filterNotNull()?.sum() ?: 0.0
            rain[owner[i]] = maxOf(rain[owner[i]], s)
        }
        near.mapIndexed { k, e -> WadiRisk(wadiNames.getOrNull(e.key) ?: "وادٍ", e.value.first, rain[k], MuznCore.wadiLevel(rain[k])) }
            .sortedWith(compareByDescending<WadiRisk> { it.level }.thenBy { it.km })
    }.getOrDefault(emptyList())

    /** Muzn 2.1: wadis a route crosses (km = distance along the route), each scored by forecast rain at the crossing. */
    suspend fun routeWadis(ctx: Context, line: List<Pair<Double, Double>>): List<WadiRisk> = runCatching {
        val xs = withContext(Dispatchers.Default) {
            loadWadis(ctx)
            if (line.size < 2) return@withContext emptyList()
            // About one point per km keeps the search light on long trips.
            val route = mutableListOf(line.first())
            for (p in line.drop(1)) if (MuznCore.distanceKm(route.last().first, route.last().second, p.first, p.second) >= 1.0) route += p
            if (route.last() != line.last()) route += line.last()
            val pad = 0.03
            val laMin = route.minOf { it.first } - pad; val laMax = route.maxOf { it.first } + pad
            val loMin = route.minOf { it.second } - pad; val loMax = route.maxOf { it.second } + pad
            val cand = HashMap<String, MutableList<Pair<Double, Double>>>()
            for (w in wadiWays) {
                val name = wadiNames.getOrNull(w.name)?.takeIf { it.isNotBlank() } ?: continue
                for (i in w.lat.indices) if (w.lat[i] in laMin..laMax && w.lon[i] in loMin..loMax) cand.getOrPut(name) { mutableListOf() } += w.lat[i] to w.lon[i]
            }
            MuznCore.routeWadiCrossings(route, cand.map { it.key to it.value }, 1.0).take(12)
        }
        if (xs.isEmpty()) return@runCatching emptyList()
        val raw = Api.text(Api.url("https://api.open-meteo.com/v1/forecast", mapOf(
            "latitude" to xs.joinToString(",") { String.format(Locale.US, "%.3f", it.lat) },
            "longitude" to xs.joinToString(",") { String.format(Locale.US, "%.3f", it.lon) },
            "hourly" to "precipitation", "forecast_hours" to "24", "timezone" to "GMT", "timeformat" to "unixtime")))
        val list = if (raw.trimStart().startsWith("[")) JSONArray(raw).objects() else listOf(JSONObject(raw))
        xs.mapIndexed { i, x ->
            val r = list.getOrNull(i)?.optJSONObject("hourly")?.nums("precipitation")?.filterNotNull()?.sum() ?: 0.0
            WadiRisk(x.name, x.km, r, MuznCore.wadiLevel(r))
        }
    }.getOrDefault(emptyList())

    /** UTCI for an hour (needs radiation). */
    fun utci(h: Hour, lat: Double, lon: Double): Double? {
        val sw = h.sw ?: return null
        val elev = MuznCore.sunElevation(h.time / 1000.0 + 1800, lat, lon)
        val mrt = MuznCore.meanRadiantTemperature(h.temp, h.dni ?: 0.0, h.dhi ?: 0.0, sw, elev)
        return MuznCore.utci(h.temp, h.humidity, h.wind, mrt)
    }

}
