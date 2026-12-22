package app.muzn.data

import android.annotation.SuppressLint
import android.content.Context
import android.content.SharedPreferences
import android.location.Geocoder
import android.location.LocationManager
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import app.muzn.core.MuznCore
import app.muzn.notify.Alerts
import app.muzn.widget.WeatherWidget
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.Locale

/** User settings (SharedPreferences). */
data class Settings(val alerts: Boolean = false, val heat: Double = 45.0, val gust: Double = 50.0, val rain: Boolean = true, val dust: Boolean = true,
                    val lightning: Boolean = true, val frost: Boolean = true, val fog: Boolean = true, val brief: Boolean = false, val briefHour: Int = 7,
                    val warnings: Boolean = true, val stormAlerts: Boolean = true, val liveRain: Boolean = false,
                    val allSaved: Boolean = true, val modelAlerts: Boolean = true, val pressureAlert: Boolean = true,
                    val evening: Boolean = false, val eveningHour: Int = 21,
                    val ongoingWeather: Boolean = false, val cardOrder: List<String> = emptyList(), val hiddenCards: Set<String> = emptySet(),
                    val animatedSky: Boolean = true, val westernDigits: Boolean = false,
                    val solarKWp: Double = 0.0, val lightningAlertKm: Int = 25,
                    val focusHome: Boolean = true, val smartOrder: Boolean = true, val onboarded: Boolean = true,
                    /** 3.5: background follows the hour and weather; no alerts (except red warnings) in the quiet hours. */
                    val skyAuto: Boolean = true, val quiet: Boolean = false, val quietFrom: Int = 23, val quietTo: Int = 6) {
    val thresholds get() = MuznCore.Thresholds(heat, gust, rain, dust, lightning, frost, fog)

    /** By the phone's clock. */
    fun isQuiet(t: Long = System.currentTimeMillis()) = quiet && MuznCore.inQuiet(DevTime.hourOf(t), quietFrom, quietTo)

    fun save(p: SharedPreferences) = p.edit().putString("settings", JSONObject().put("alerts", alerts).put("heat", heat).put("gust", gust).put("rain", rain)
        .put("dust", dust).put("lightning", lightning).put("frost", frost).put("fog", fog).put("brief", brief).put("briefHour", briefHour)
        .put("warnings", warnings).put("stormAlerts", stormAlerts).put("liveRain", liveRain).put("allSaved", allSaved).put("modelAlerts", modelAlerts)
        .put("pressureAlert", pressureAlert).put("evening", evening).put("eveningHour", eveningHour).put("ongoingWeather", ongoingWeather)
        .put("cardOrder", JSONArray(cardOrder)).put("hiddenCards", JSONArray(hiddenCards.toList()))
        .put("animatedSky", animatedSky).put("westernDigits", westernDigits).put("solarKWp", solarKWp).put("lightningAlertKm", lightningAlertKm)
        .put("focusHome", focusHome).put("smartOrder", smartOrder).put("onboarded", onboarded)
        .put("skyAuto", skyAuto).put("quiet", quiet).put("quietFrom", quietFrom).put("quietTo", quietTo).toString()).apply()

    companion object {
        fun load(p: SharedPreferences): Settings = runCatching {
            val o = JSONObject(p.getString("settings", null) ?: return Settings())
            Settings(o.optBoolean("alerts"), o.optDouble("heat", 45.0), o.optDouble("gust", 50.0), o.optBoolean("rain", true), o.optBoolean("dust", true),
                o.optBoolean("lightning", true), o.optBoolean("frost", true), o.optBoolean("fog", true), o.optBoolean("brief"), o.optInt("briefHour", 7),
                o.optBoolean("warnings", true), o.optBoolean("stormAlerts", true), o.optBoolean("liveRain", false),
                o.optBoolean("allSaved", true), o.optBoolean("modelAlerts", true), o.optBoolean("pressureAlert", true), o.optBoolean("evening", false), o.optInt("eveningHour", 21),
                o.optBoolean("ongoingWeather", false), o.optJSONArray("cardOrder").strings(), o.optJSONArray("hiddenCards").strings().toSet(),
                o.optBoolean("animatedSky", true), o.optBoolean("westernDigits", false), o.optDouble("solarKWp", 0.0), o.optInt("lightningAlertKm", 25),
                o.optBoolean("focusHome", true), o.optBoolean("smartOrder", true), true,
                o.optBoolean("skyAuto", true), o.optBoolean("quiet", false), o.optInt("quietFrom", 23), o.optInt("quietTo", 6))
        }.getOrDefault(Settings())
    }
}

private fun JSONArray?.strings(): List<String> = if (this == null) emptyList() else List(length()) { optString(it) }.filter { it.isNotEmpty() }

/** App state: places, the selected one, its forecast and extras. */
object Store {
    val riyadh = Place("riyadh", "الرياض", 24.7136, 46.6753)

    var places by mutableStateOf(listOf(riyadh))
    var gps by mutableStateOf<Place?>(null)
    var selectedId by mutableStateOf(riyadh.id)
    val forecasts = mutableStateMapOf<String, Forecast>()
    val extras = mutableStateMapOf<String, Extras>()
    val runs = mutableStateMapOf<String, List<ModelRun>>()
    val briefs = mutableStateMapOf<String, Brief>()
    /** Every current official warning in the kingdom (for the map). */
    var allWarnings by mutableStateOf<List<Warning>>(emptyList())
    var loading by mutableStateOf(false)
    var failed by mutableStateOf(false)
    /** 1.5: the last refresh failed but a saved forecast is shown. */
    var offline by mutableStateOf(false)
    var settings by mutableStateOf(Settings())

    private lateinit var prefs: SharedPreferences
    private lateinit var dir: File
    private lateinit var appCtx: Context
    private val scope = MainScope()

    /** Preferences and cache folder for code outside the store (appointments, scores). */
    fun sharedPrefs(): SharedPreferences = prefs
    fun cacheDir(): File = dir

    val allPlaces get() = listOfNotNull(gps) + places
    val selected get() = allPlaces.firstOrNull { it.id == selectedId } ?: gps ?: places.firstOrNull() ?: riyadh
    val forecast get() = forecasts[selected.id]
    val extra get() = extras[selected.id] ?: Extras()

    fun init(ctx: Context) {
        if (::prefs.isInitialized) return
        appCtx = ctx.applicationContext
        prefs = appCtx.getSharedPreferences("muzn", Context.MODE_PRIVATE)
        dir = File(appCtx.cacheDir, "wx").apply { mkdirs() }
        places = loadPlaces(prefs).ifEmpty { listOf(riyadh, Place("yanbu","ينبع",24.09,38.06), Place("london","لندن",51.5,-0.12), Place("abha","أبها",18.22,42.5)) }
        gps = prefs.getString("gps", null)?.let { runCatching { Place.from(JSONObject(it)) }.getOrNull() }
        selectedId = prefs.getString("selected", null) ?: gps?.id ?: places.first().id
        settings = Settings.load(prefs)
        allPlaces.forEach { p -> cachedForecast(p.id)?.let { forecasts[p.id] = it } }
    }

    fun loadPlaces(p: SharedPreferences): List<Place> = runCatching {
        val a = JSONArray(p.getString("places", "[]")); List(a.length()) { Place.from(a.getJSONObject(it)) }
    }.getOrDefault(emptyList())

    private fun savePlaces() = prefs.edit().putString("places", JSONArray(places.map { it.json() }).toString()).apply()

    fun cachedForecast(id: String): Forecast? = runCatching {
        val f = File(dir, "fc_$id.json"); Api.parseForecast(f.readText(), f.lastModified())
    }.getOrNull()

    fun updateSettings(s: Settings) {
        settings = s; s.save(prefs); Alerts.schedule(appCtx)
        forecast?.let { if (selected.id == savedPlace(appCtx).id) live(it, selected, extra) }
    }

    // Backup (3.5): places, settings and appointments in one file.

    fun backup(): String = JSONObject().put("app", "muzn-android").put("settings", prefs.getString("settings", "{}"))
        .put("places", JSONArray(places.map { it.json() })).put("appointments", JSONArray(Appointments.load(prefs).map { it.json() })).toString()

    /** Settings are replaced; places and appointments are added to the ones already here. False when the file is not a Muzn backup. */
    fun restore(text: String): Boolean = runCatching {
        val o = JSONObject(text)
        require(o.optString("app") == "muzn-android")
        val newPlaces = o.getJSONArray("places").objects().map { Place.from(it) }
        val newAppts = o.getJSONArray("appointments").objects().map { Appointment.from(it) }
        JSONObject(o.getString("settings"))
        places = places + newPlaces.filter { p -> places.none { it.id == p.id } }
        savePlaces()
        val have = Appointments.load(prefs)
        Appointments.save(prefs, have + newAppts.filter { a -> have.none { it.id == a.id } })
        prefs.edit().putString("settings", o.getString("settings")).commit()
        updateSettings(Settings.load(prefs))
        refreshBriefs()
        true
    }.getOrDefault(false)

    /** Time of day and weather for the page background, from the hours around now. */
    val sky: Pair<String, String>? get() {
        val f = forecast ?: return null
        val now = System.currentTimeMillis()
        fun day(offset: Long) = f.hours.minByOrNull { kotlin.math.abs(it.time - now - offset) }?.isDay ?: f.current.isDay
        return MuznCore.skyPhase(day(-3_600_000), day(0), day(3_600_000)) to MuznCore.skyScene(f.current.code, f.current.precip, extra.dustAt(now) >= 2)
    }

    /** Moves to the neighbouring place after a sideways swipe on the top of «الآن». */
    fun swipe(dx: Double, dy: Double): Boolean {
        val all = allPlaces
        val t = MuznCore.swipeTarget(all.indexOfFirst { it.id == selected.id }, all.size, dx, dy) ?: return false
        select(all[t]); return true
    }

    /** The rain countdown and the weather-now notification follow the alerts place (Muzn 1.4). */
    private fun live(f: Forecast, p: Place, e: Extras) {
        app.muzn.notify.LiveRain.rain(appCtx, f, p, settings.liveRain)
        val dust = e.dustAt(System.currentTimeMillis())
        app.muzn.notify.LiveRain.current(appCtx, f, p, settings.ongoingWeather, Read.now(f, dust))
    }

    fun select(p: Place) { selectedId = p.id; prefs.edit().putString("selected", p.id).apply(); refresh(false) }

    fun add(p: Place) { if (places.none { it.id == p.id }) { places = places + p; savePlaces() }; select(p) }

    fun remove(p: Place) {
        places = places.filter { it.id != p.id }
        if (places.isEmpty() && gps == null) places = listOf(riyadh)
        savePlaces()
        if (selectedId == p.id) selectedId = allPlaces.first().id
    }

    @SuppressLint("MissingPermission")
    fun locate() {
        val lm = appCtx.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        val loc = runCatching {
            listOf(LocationManager.NETWORK_PROVIDER, LocationManager.GPS_PROVIDER, LocationManager.PASSIVE_PROVIDER)
                .mapNotNull { lm.getLastKnownLocation(it) }.maxByOrNull { it.time }
        }.getOrNull() ?: return
        val moved = gps?.let { MuznCore.distanceKm(it.lat, it.lon, loc.latitude, loc.longitude) > 2 } ?: true
        if (!moved) return
        scope.launch {
            val name = withContext(Dispatchers.IO) {
                runCatching {
                    @Suppress("DEPRECATION")
                    Geocoder(appCtx, Locale("ar")).getFromLocation(loc.latitude, loc.longitude, 1)?.firstOrNull()?.let { a ->
                        listOfNotNull(a.subLocality, a.locality).joinToString("، ").ifBlank { a.adminArea }
                    }
                }.getOrNull() ?: "موقعي"
            }
            val first = gps == null
            gps = Place("gps", name, loc.latitude, loc.longitude, true)
            prefs.edit().putString("gps", gps!!.json().toString()).apply()
            if (first || selectedId == "gps") { selectedId = "gps"; prefs.edit().putString("selected", "gps").apply() }
            refresh(true)
        }
    }

    private fun put(p: Place, change: (Extras) -> Extras) { extras[p.id] = change(extras[p.id] ?: Extras()) }

    fun refresh(force: Boolean) {
        val p = selected
        val f = forecasts[p.id]
        if (!force && f != null && System.currentTimeMillis() - f.fetchedAt < 10 * 60_000) return
        scope.launch {
            loading = true
            val hidden = settings.hiddenCards
            // 3.4: each part appears as soon as it arrives instead of waiting for the slowest source.
            coroutineScope {
                launch {
                    runCatching { Api.forecast(p.lat, p.lon) }.getOrNull()?.let { forecasts[p.id] = it; failed = false; offline = false
                        withContext(Dispatchers.IO) { File(dir, "fc_${p.id}.json").writeText(it.raw) } }
                        ?: run { if (forecasts[p.id] == null) failed = true else offline = true }
                }
                launch {
                    val w = Api12.warnings(appCtx)
                    if (w == null) put(p) { it.copy(warningsFailed = true) } else {
                        allWarnings = w.list
                        put(p) { it.copy(warnings = w.list.filter { x -> x.covers(p.lat, p.lon) }, warningsFailed = !w.complete) }
                    }
                }
                launch { val v = ModelsApi.runs(p.lat, p.lon); if (v.isNotEmpty()) runs[p.id] = v }
                launch { val v = Api.dust(p.lat, p.lon); if (v.isNotEmpty()) put(p) { it.copy(dust = v) } }
                launch { val v = Api.observation(p.lat, p.lon); put(p) { it.copy(observation = v) } }
                launch { val v = Api.odds(p.lat, p.lon); if (v.isNotEmpty()) put(p) { it.copy(odds = v) } }
                launch { val v = Api12.satelliteRain(p.lat, p.lon); put(p) { it.copy(satRain = v) } }
                launch { val v = Api12.storms(p.lat, p.lon); put(p) { it.copy(storms = v) } }
                launch { val v = Api12.cyclones(p.lat, p.lon); put(p) { it.copy(cyclones = v) } }
                launch { val v = Api12.sea(p.lat, p.lon); put(p) { it.copy(sea = v) } }
                launch { Api12.pastRain(p.lat, p.lon)?.let { v -> put(p) { it.copy(pastDay = v.first, pastWeek = v.second) } } }
                launch { val v = Api13.tide(p.lat, p.lon); put(p) { it.copy(tide = v) } }
                launch { val v = Api13.lightning(p.lat, p.lon)?.takeIf { it.first <= 100 }; put(p) { it.copy(lightningKm = v?.first, lightningAge = v?.second) } }
                launch { val v = Api.air(p.lat, p.lon); put(p) { it.copy(air = v) } }
                if ("yanbuSea" !in hidden) launch { val v = Api12.sea(24.09, 38.06); val w = Api.yanbuWind(); put(p) { it.copy(yanbuSea = v, yanbuWind = w) } }
                if ("roadYM" !in hidden) launch { val v = Api.roadYanbuMadinah(); put(p) { it.copy(roadYM = v) } }
            }
            loading = false
            forecasts[p.id]?.let { Verify.record(prefs, p, it) }
            // Slower or rarer parts after the screen is filled.
            if (System.currentTimeMillis() - (extras[p.id]?.weeksAt ?: 0L) > 12 * 3_600_000L) {
                val wk = Api12.weeks(p.lat, p.lon); if (wk.isNotEmpty()) put(p) { it.copy(weeks = wk, weeksAt = System.currentTimeMillis()) }
            }
            val checked = withContext(Dispatchers.IO) { Api13.verify(prefs, p, extras[p.id]?.observation?.id) }
            val rainSoon = (forecasts[p.id]?.futureHours?.take(24)?.sumOf { it.precip } ?: 0.0) >= 2
            val wadis = if (rainSoon) Api12.wadis(appCtx, p.lat, p.lon) else emptyList()
            put(p) { it.copy(verify = checked, wadis = wadis) }
            val e = extras[p.id] ?: Extras()
            if (e.normals == null) normals(p)?.let { n -> extras[p.id] = (extras[p.id] ?: Extras()).copy(normals = n) }
            Api13.records(p.lat, p.lon)?.let { r -> extras[p.id] = (extras[p.id] ?: Extras()).copy(records = r) }
            Alerts.schedule(appCtx)
            WeatherWidget.refreshAll(appCtx)
            if (p.id == savedPlace(appCtx).id) forecasts[p.id]?.let { fc2 -> live(fc2, p, e) }
        }
    }

    /** Normals are cached for 90 days per place (365 rows). */
    private suspend fun normals(p: Place): List<NormalDay>? {
        val f = File(dir, String.format(Locale.US, "normals_%.2f_%.2f.json", p.lat, p.lon))
        if (f.exists() && System.currentTimeMillis() - f.lastModified() < 90L * 86_400_000) runCatching {
            val a = JSONArray(withContext(Dispatchers.IO) { f.readText() })
            return List(a.length()) { a.getJSONArray(it).let { r -> NormalDay(r.optDouble(0), r.optDouble(1), r.optDouble(2)) } }
        }
        val n = Api.normals(p.lat, p.lon) ?: return null
        withContext(Dispatchers.IO) { f.writeText(JSONArray(n.map { JSONArray().put(if (it.tMax.isNaN()) JSONObject.NULL else it.tMax).put(if (it.tMin.isNaN()) JSONObject.NULL else it.tMin).put(it.rainChance) }).toString()) }
        return n
    }

    fun refreshBriefs() { scope.launch { val b = Api.briefs(allPlaces); if (b.isNotEmpty()) { briefs.clear(); briefs.putAll(b) } } }

    /** Today's normal high from the cached table, for background work. */
    fun cachedNormal(ctx: Context, p: Place): Double? = runCatching {
        val f = File(File(ctx.cacheDir, "wx"), String.format(Locale.US, "normals_%.2f_%.2f.json", p.lat, p.lon))
        val c = Time.cal(System.currentTimeMillis())
        val doy = MuznCore.dayOfYear(c.get(java.util.Calendar.MONTH) + 1, c.get(java.util.Calendar.DAY_OF_MONTH))
        JSONArray(f.readText()).getJSONArray(doy - 1).optDouble(0).takeIf { !it.isNaN() }
    }.getOrNull()

    /** The place alerts and the widget follow, read without the UI (background work). */
    fun savedPlace(ctx: Context): Place {
        val p = ctx.getSharedPreferences("muzn", Context.MODE_PRIVATE)
        val sel = p.getString("selected", "gps")
        if (sel == "gps") p.getString("gps", null)?.let { return Place.from(JSONObject(it)) }
        return loadPlaces(p).firstOrNull { it.id == sel } ?: loadPlaces(p).firstOrNull() ?: riyadh
    }

    /** The selected place first, then the other saved ones (at most [limit] in all), read without the UI. */
    fun savedPlaces(ctx: Context, limit: Int = 5): List<Place> {
        val p = ctx.getSharedPreferences("muzn", Context.MODE_PRIVATE)
        val all = listOfNotNull(p.getString("gps", null)?.let { runCatching { Place.from(JSONObject(it)) }.getOrNull() }) + loadPlaces(p)
        val primary = savedPlace(ctx)
        return (listOf(primary) + all.filter { it.id != primary.id }).take(limit)
    }
}
