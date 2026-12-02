package app.muzn.data

import org.json.JSONArray
import org.json.JSONObject

// Muzn 1.3 shared types.

/** What the models chart can show for each model. */
class ModelMetric(val key: String, val title: String, val unit: String) {
    companion object {
        val all = listOf(ModelMetric("precip", "المطر", "مم/س"), ModelMetric("temp", "الحرارة", "°"), ModelMetric("wind", "الرياح", "كم/س"),
            ModelMetric("gust", "الهبّات", "كم/س"), ModelMetric("rh", "الرطوبة", "%"), ModelMetric("cloud", "السحب", "%"))
    }
}

/** Each model's mean absolute error at the place over the last month (day-before forecast against what was measured). */
data class ModelScores(val temp: Map<String, Double> = emptyMap(), val rain: Map<String, Double> = emptyMap(), val wind: Map<String, Double> = emptyMap(),
                       val tempSource: String = "ERA5") {
    val isEmpty get() = temp.isEmpty() && rain.isEmpty() && wind.isEmpty()

    fun json(): JSONObject = JSONObject().put("temp", JSONObject(temp)).put("rain", JSONObject(rain)).put("wind", JSONObject(wind)).put("src", tempSource)

    companion object {
        private fun map(o: JSONObject?): Map<String, Double> = o?.let { m -> m.keys().asSequence().associateWith { m.getDouble(it) } } ?: emptyMap()
        fun from(o: JSONObject) = ModelScores(map(o.optJSONObject("temp")), map(o.optJSONObject("rain")), map(o.optJSONObject("wind")), o.optString("src", "ERA5"))
    }
}

/** Daily rain total and highest temperature of each model for up to ten days. Dates are milliseconds. */
data class ModelDaily(val dates: List<Long>, val rain: Map<String, List<Double?>>, val tmax: Map<String, List<Double?>>)

/** The grand ensemble (8 systems, each counting equally) for one day: chance of passing 2, 5 and 10 mm, and the spread of rain and highest temperature. */
data class EnsDay(val date: Long, val p2: Double, val p5: Double, val p10: Double, val rainLo: Double, val rainMid: Double, val rainHi: Double,
                  val tLo: Double, val tHi: Double, val members: Int)

/** What Open-Meteo says about a model's latest run (milliseconds). */
data class ModelMeta(val lastRun: Long?, val perDay: Int?)

data class TideEx(val time: Long, val level: Double, val high: Boolean)
data class TideInfo(val extremes: List<TideEx>, val level: Double?, val rising: Boolean?)

/** One stop on a road trip with the weather expected when the driver arrives. */
data class RoadPoint(val km: Double, val lat: Double, val lon: Double, val eta: Long, val level: Int, val reasons: List<String>, val temp: Double)

class RouteLine(val line: List<Pair<Double, Double>>, val km: Double, val seconds: Double)

/** An appointment whose weather the app watches. */
data class Appointment(val id: String, val title: String, val placeName: String, val lat: Double, val lon: Double, val date: Long, val lastLevel: Int?) {
    fun json(): JSONObject = JSONObject().put("id", id).put("title", title).put("place", placeName).put("lat", lat).put("lon", lon).put("date", date)
        .put("level", lastLevel ?: JSONObject.NULL)

    companion object {
        fun from(o: JSONObject) = Appointment(o.getString("id"), o.optString("title"), o.optString("place"), o.getDouble("lat"), o.getDouble("lon"), o.getLong("date"),
            if (o.isNull("level")) null else o.optInt("level"))
    }
}

/** Appointments ("موعدي") kept on the device. */
object Appointments {
    private const val KEY = "appointments"

    fun load(p: android.content.SharedPreferences): List<Appointment> = runCatching {
        val a = JSONArray(p.getString(KEY, "[]")); List(a.length()) { Appointment.from(a.getJSONObject(it)) }.sortedBy { it.date }
    }.getOrDefault(emptyList())

    fun save(p: android.content.SharedPreferences, list: List<Appointment>) { p.edit().putString(KEY, JSONArray(list.map { it.json() }).toString()).apply() }

    fun add(p: android.content.SharedPreferences, a: Appointment) = save(p, load(p) + a)

    fun remove(p: android.content.SharedPreferences, id: String) = save(p, load(p).filter { it.id != id })

    /** Drops appointments that ended more than a day ago. */
    fun prune(p: android.content.SharedPreferences) = save(p, load(p).filter { it.date > System.currentTimeMillis() - 86_400_000 })
}

/** Day-ahead forecasts we keep so tomorrow can say how right they were. */
object Verify {
    private const val KEY = "fcLog"

    fun dayKey(t: Long): String = java.text.SimpleDateFormat("yyyy-MM-dd", java.util.Locale.US).format(t)

    private fun log(p: android.content.SharedPreferences): JSONObject = runCatching { JSONObject(p.getString(KEY, "{}")) }.getOrDefault(JSONObject())

    /** Remember the highest temperature forecast for tomorrow (the last forecast made before the day wins). */
    fun record(p: android.content.SharedPreferences, place: Place, f: Forecast) {
        val tomorrow = f.days.firstOrNull { Time.dayDiff(it.date) == 1 } ?: return
        val l = log(p)
        l.put("${place.id}|${dayKey(tomorrow.date)}", tomorrow.tMax)
        val cutoff = dayKey(System.currentTimeMillis() - 10 * 86_400_000L)
        val keep = JSONObject()
        l.keys().forEach { k -> if (k.substringAfterLast('|') >= cutoff) keep.put(k, l.getDouble(k)) }
        p.edit().putString(KEY, keep.toString()).apply()
    }

    fun forecastMax(p: android.content.SharedPreferences, place: Place, day: Long): Double? = log(p).let { l ->
        val k = "${place.id}|${dayKey(day)}"; if (l.has(k)) l.getDouble(k) else null
    }
}
