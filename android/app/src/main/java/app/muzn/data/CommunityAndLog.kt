package app.muzn.data

import android.content.SharedPreferences
import androidx.compose.runtime.mutableStateListOf
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.UUID

data class FieldReport(
    val id: String = UUID.randomUUID().toString(),
    val kind: String,
    val note: String,
    val lat: Double,
    val lon: Double,
    val createdAt: Long = System.currentTimeMillis(),
    val confirmations: Int = 1
) {
    val isActive: Boolean get() = System.currentTimeMillis() - createdAt < 7_200_000L
}

data class RainLogEntry(val id: String, val date: Long, val placeName: String, val mm: Double)

object FieldAndLogStore {
    val reportKinds = listOf("جريان وادٍ", "تجمع مياه", "غبار كثيف", "تساقط بَرَد")
    val reports = mutableStateListOf<FieldReport>()
    val rainLogs = mutableStateListOf<RainLogEntry>()

    fun init(prefs: SharedPreferences) {
        reports.clear()
        runCatching {
            val arr = JSONArray(prefs.getString("field_reports_v1", "[]"))
            for (i in 0 until arr.length()) {
                val o = arr.getJSONObject(i)
                val r = FieldReport(o.getString("id"), o.getString("kind"), o.optString("note"), o.getDouble("lat"), o.getDouble("lon"), o.getLong("at"), o.optInt("conf", 1))
                if (r.isActive) reports.add(r)
            }
        }
        rainLogs.clear()
        runCatching {
            val arr = JSONArray(prefs.getString("rain_logs_v1", "[]"))
            for (i in 0 until arr.length()) {
                val o = arr.getJSONObject(i)
                rainLogs.add(RainLogEntry(o.getString("id"), o.getLong("date"), o.getString("place"), o.getDouble("mm")))
            }
        }
    }

    fun addReport(prefs: SharedPreferences, kind: String, note: String, lat: Double, lon: Double) {
        reports.removeAll { !it.isActive }
        reports.add(0, FieldReport(kind = kind, note = note, lat = lat, lon = lon))
        saveReports(prefs)
    }

    fun confirmReport(prefs: SharedPreferences, id: String) {
        val idx = reports.indexOfFirst { it.id == id }
        if (idx >= 0) {
            val old = reports[idx]
            reports[idx] = old.copy(confirmations = old.confirmations + 1)
            saveReports(prefs)
        }
    }

    fun recordRain(prefs: SharedPreferences, placeId: String, placeName: String, mm: Double) {
        if (mm < 0.5) return
        val day = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
        val key = "$day|$placeId"
        val idx = rainLogs.indexOfFirst { it.id == key }
        if (idx >= 0) {
            if (mm > rainLogs[idx].mm) rainLogs[idx] = rainLogs[idx].copy(mm = mm)
        } else {
            rainLogs.add(0, RainLogEntry(key, System.currentTimeMillis(), placeName, mm))
        }
        val arr = JSONArray()
        rainLogs.take(200).forEach {
            arr.put(JSONObject().put("id", it.id).put("date", it.date).put("place", it.placeName).put("mm", it.mm))
        }
        prefs.edit().putString("rain_logs_v1", arr.toString()).apply()
    }

    private fun saveReports(prefs: SharedPreferences) {
        val arr = JSONArray()
        reports.forEach {
            arr.put(JSONObject().put("id", it.id).put("kind", it.kind).put("note", it.note).put("lat", it.lat).put("lon", it.lon).put("at", it.createdAt).put("conf", it.confirmations))
        }
        prefs.edit().putString("field_reports_v1", arr.toString()).apply()
    }
}
