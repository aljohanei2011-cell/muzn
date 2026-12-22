package app.muzn.data

import app.muzn.core.MuznCore
import org.json.JSONArray
import org.json.JSONObject

data class Place(val id: String, val name: String, val lat: Double, val lon: Double, val isGps: Boolean = false) {
    fun json(): JSONObject = JSONObject().put("id", id).put("name", name).put("lat", lat).put("lon", lon).put("gps", isGps)
    companion object {
        fun from(o: JSONObject) = Place(o.getString("id"), o.getString("name"), o.getDouble("lat"), o.getDouble("lon"), o.optBoolean("gps"))
    }
}

data class Current(val time: Long, val temp: Double, val feels: Double, val humidity: Double, val dew: Double, val code: Int, val isDay: Boolean,
                   val wind: Double, val gust: Double, val windDir: Double, val precip: Double, val uv: Double, val visibility: Double?)

data class Hour(val time: Long, val temp: Double, val feels: Double, val precip: Double, val prob: Double, val code: Int, val isDay: Boolean,
                val wind: Double, val gust: Double, val uv: Double, val humidity: Double, val cape: Double, val visibility: Double?,
                val sw: Double? = null, val dni: Double? = null, val dhi: Double? = null, val pressure: Double? = null) {
    val lightning: Int get() = MuznCore.lightningLevel(code, cape, prob, precip)
}

data class Quarter(val time: Long, val precip: Double)

data class Day(val date: Long, val code: Int, val tMax: Double, val tMin: Double, val precip: Double, val prob: Double, val gust: Double, val uv: Double)

/** Times are milliseconds since 1970. */
data class Forecast(val current: Current, val hours: List<Hour>, val quarters: List<Quarter>, val days: List<Day>, val fetchedAt: Long, val raw: String,
                    val tz: String = "") {
    /** 3.4: the place's own time zone. */
    val zone: java.util.TimeZone by lazy { if (tz.isEmpty()) java.util.TimeZone.getDefault() else java.util.TimeZone.getTimeZone(tz) }
    val futureHours: List<Hour> get() { val n = System.currentTimeMillis() - 3_600_000; return hours.filter { it.time >= n } }
    val futureDays: List<Day> get() { val t = Time.startOfDay(System.currentTimeMillis()); return days.filter { it.date >= t } }
    val today: Day? get() = days.firstOrNull { Time.sameDay(it.date, System.currentTimeMillis()) }
}

data class DustHour(val time: Long, val dust: Double)

data class Observation(val id: String, val name: String, val km: Double, val time: Long, val temp: Double?, val dew: Double?, val windDir: Double?,
                       val windKmh: Double?, val visibility: String?, val weather: String?)

data class OddsDay(val date: Long, val rain: Double, val heavy: Double, val tLo: Double, val tMid: Double, val tHi: Double, val members: Int)

data class NormalDay(val tMax: Double, val tMin: Double, val rainChance: Double)

data class Extras(
    val dust: List<DustHour> = emptyList(),
    val normals: List<NormalDay>? = null,
    val observation: Observation? = null,
    val odds: List<OddsDay> = emptyList(),
    val warnings: List<Warning> = emptyList(),
    val satRain: Boolean? = null,
    val storms: List<StormNow> = emptyList(),
    val cyclones: List<Cyclone> = emptyList(),
    val weeks: List<WeekOutlook> = emptyList(),
    val sea: SeaNow? = null,
    val pastDay: Double? = null,
    val pastWeek: Double? = null,
    val wadis: List<WadiRisk> = emptyList(),
    val tide: TideInfo? = null,
    val lightningKm: Double? = null,
    val lightningAge: Int? = null,
    val records: String? = null,
    val verify: String? = null,
    // 3.4
    val warningsFailed: Boolean = false,
    val weeksAt: Long = 0,
    val air: AirNow? = null,
    val yanbuSea: SeaNow? = null,
    val yanbuWind: Double? = null,
    val roadYM: MuznCore.Verdict? = null,
) {
    /** Official warnings still in force (one loaded earlier may have ended since). */
    val liveWarnings: List<Warning> get() { val n = System.currentTimeMillis(); return warnings.filter { it.expires > n } }

    fun dustAt(t: Long): Int {
        val d = dust.minByOrNull { kotlin.math.abs(it.time - t) } ?: return 0
        return if (kotlin.math.abs(d.time - t) <= 5_400_000) MuznCore.dustLevel(d.dust) else 0
    }

    fun normalFor(t: Long): NormalDay? {
        val c = Time.cal(t)
        return normals?.getOrNull(MuznCore.dayOfYear(c.get(java.util.Calendar.MONTH) + 1, c.get(java.util.Calendar.DAY_OF_MONTH)) - 1)
    }
}

/** One global model's next 48 hours at a place. Every series lines up with [times] (null where the model has no value). */
data class ModelRun(val id: String, val name: String, val org: String, val times: List<Long> = emptyList(), val series: Map<String, List<Double?>> = emptyMap()) {
    val ok get() = times.isNotEmpty()
    fun v(k: String): List<Double?> = series[k] ?: emptyList()
    /** Total rain in the next 24 hours. */
    val rain24: Double get() { val end = System.currentTimeMillis() + 86_400_000; val p = v("precip"); return times.indices.filter { times[it] <= end }.sumOf { p.getOrNull(it) ?: 0.0 } }
    val start: Long? get() { val p = v("precip"); return times.indices.firstOrNull { (p.getOrNull(it) ?: 0.0) >= 0.2 }?.let { times[it] } }
}

data class Brief(val temp: Double, val code: Int, val isDay: Boolean, val next: List<Double>, val rainSoon: Boolean, val tMax: Double, val yMax: Double?, val tMin: Double)

/** JSON helpers for Open-Meteo's parallel arrays. */
fun JSONObject.nums(k: String): List<Double?> {
    val a = optJSONArray(k) ?: return emptyList()
    return List(a.length()) { i -> if (a.isNull(i)) null else a.optDouble(i).takeIf { !it.isNaN() } }
}

fun JSONObject.longs(k: String): List<Long> {
    val a = optJSONArray(k) ?: return emptyList()
    return List(a.length()) { a.optLong(it) }
}

fun JSONObject.num(k: String): Double? = if (has(k) && !isNull(k)) optDouble(k).takeIf { !it.isNaN() } else null

fun JSONArray.objects(): List<JSONObject> = List(length()) { getJSONObject(it) }

// Muzn 1.2

/** An official NCM warning; each polygon is lat, lon, lat, lon, … */
data class Warning(val id: String, val event: String, val headline: String, val level: Int, val area: String, val detail: String,
                   val onset: Long, val expires: Long, val polygons: List<List<Double>>) {
    fun covers(lat: Double, lon: Double) = polygons.any { p -> MuznCore.inside(lat, lon, (0 until p.size - 1 step 2).map { p[it] to p[it + 1] }) }
    val levelName get() = listOf("", "أصفر", "برتقالي", "أحمر")[level.coerceIn(1, 3)]
    fun json(): JSONObject = JSONObject().put("id", id).put("event", event).put("headline", headline).put("level", level).put("area", area)
        .put("detail", detail).put("onset", onset).put("expires", expires).put("polygons", JSONArray(polygons.map { JSONArray(it) }))
    companion object {
        fun from(o: JSONObject): Warning {
            val ps = o.optJSONArray("polygons") ?: JSONArray()
            return Warning(o.getString("id"), o.optString("event"), o.optString("headline"), o.optInt("level", 1), o.optString("area"), o.optString("detail"),
                o.optLong("onset"), o.optLong("expires"), List(ps.length()) { i -> ps.getJSONArray(i).let { a -> List(a.length()) { a.getDouble(it) } } })
        }
    }
}

data class StormNow(val lat: Double, val lon: Double, val dir: Double, val speedKmh: Double, val minutes: Int?, val km: Double)
data class Cyclone(val name: String, val level: String, val km: Double, val severity: String, val country: String)
data class WeekOutlook(val start: Long, val tempAnomaly: Double, val rainAnomaly: Double)
data class AirNow(val aqi: Double, val pm25: Double?, val pm10: Double?, val dust: Double?)
data class SeaNow(val wave: Double, val period: Double?, val water: Double?)
data class WadiRisk(val name: String, val km: Double, val rain24: Double, val level: Int)
