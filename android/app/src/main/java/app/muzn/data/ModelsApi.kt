package app.muzn.data

import app.muzn.core.MuznCore
import app.muzn.core.WxCore
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.text.SimpleDateFormat
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt

/** Independent global models in one request, plus how accurate each has been at the place (Muzn 1.3). */
object ModelsApi {
    /** Approximate grid spacing and the Open-Meteo domain that carries the run times. */
    val facts: Map<String, Pair<String, String>> = mapOf(
        "ecmwf_ifs" to ("نحو 9 كم" to "ecmwf_ifs025"),
        "ecmwf_aifs025_single" to ("نحو 28 كم" to "ecmwf_aifs025_single"),
        "gfs_seamless" to ("13 إلى 25 كم" to "ncep_gfs025"),
        "icon_seamless" to ("نحو 13 كم" to "dwd_icon"),
        "ukmo_seamless" to ("نحو 10 كم" to "ukmo_global_deterministic_10km"),
        "meteofrance_seamless" to ("نحو 25 كم" to "meteofrance_arpege_world025"),
        "gem_seamless" to ("نحو 15 كم" to "cmc_gem_gdps"),
        "jma_seamless" to ("نحو 55 كم" to "jma_gsm"),
        "cma_grapes_global" to ("نحو 15 كم" to "cma_grapes_global"),
        "ncep_aigfs025" to ("نحو 25 كم" to "ncep_aigfs025"),
        "dwd_aicon_global_native" to ("نحو 13 كم" to "dwd_aicon_global_native"),
        "ncep_hgefs025_ensemble_mean" to ("نحو 25 كم" to "ncep_hgefs025_ensemble_mean"),
    )

    private val ids get() = Api.catalog.joinToString(",") { it.first }

    // Next 48 hours

    suspend fun runs(lat: Double, lon: Double): List<ModelRun> = runCatching {
        val q = Api.ll(lat, lon)
        q["hourly"] = "precipitation,temperature_2m,wind_speed_10m,wind_gusts_10m,relative_humidity_2m,cloud_cover"
        q["models"] = ids; q["forecast_days"] = "3"
        val h = JSONObject(Api.text(Api.url("https://api.open-meteo.com/v1/forecast", q), 30_000)).getJSONObject("hourly")
        val t = h.longs("time"); val now = System.currentTimeMillis() / 1000
        val idx = t.indices.filter { t[it] >= now - 1800 && t[it] <= now + 48 * 3600 }
        val fields = listOf("precip" to "precipitation", "temp" to "temperature_2m", "wind" to "wind_speed_10m", "gust" to "wind_gusts_10m",
            "rh" to "relative_humidity_2m", "cloud" to "cloud_cover")
        Api.catalog.map { (id, name, org) ->
            val series = fields.associate { (key, field) -> val v = h.nums("${field}_$id"); key to idx.map { v.getOrNull(it) } }
            if (series["temp"].orEmpty().any { it != null }) ModelRun(id, name, org, idx.map { t[it] * 1000 }, series) else ModelRun(id, name, org)
        }
    }.getOrDefault(emptyList())

    // Ten days

    suspend fun daily(lat: Double, lon: Double, days: Int = 10): ModelDaily? = runCatching {
        val q = Api.ll(lat, lon)
        q["daily"] = "precipitation_sum,temperature_2m_max"; q["models"] = ids; q["forecast_days"] = "$days"
        val d = JSONObject(Api.text(Api.url("https://api.open-meteo.com/v1/forecast", q), 30_000)).getJSONObject("daily")
        ModelDaily(d.longs("time").map { it * 1000 }, Api.catalog.associate { it.first to d.nums("precipitation_sum_${it.first}") },
            Api.catalog.associate { it.first to d.nums("temperature_2m_max_${it.first}") })
    }.getOrNull()

    /** How many models expect rain tomorrow (for the agreement alert): wet count and total. */
    suspend fun tomorrowWet(lat: Double, lon: Double): Pair<Int, Int>? {
        val d = daily(lat, lon, 2) ?: return null
        val vals = Api.catalog.mapNotNull { d.rain[it.first]?.getOrNull(1) }
        if (vals.size < 4) return null
        return vals.count { it >= 0.5 } to vals.size
    }

    // Grand ensemble (Muzn 1.4): eight systems, each counting equally for the rain chances

    suspend fun ensemble(lat: Double, lon: Double): List<EnsDay> = runCatching {
        val d = Api.ensembleDaily(lat, lon) ?: return@runCatching emptyList()
        val precip = Api.membersBySystem(d, "precipitation_sum"); val tmax = Api.membersBySystem(d, "temperature_2m_max")
        d.longs("time").mapIndexedNotNull { i, t ->
            val groups = precip.map { g -> g.mapNotNull { it.getOrNull(i) } }.filter { it.size >= 5 }
            val rain = groups.flatten(); val hot = tmax.flatMap { g -> g.mapNotNull { it.getOrNull(i) } }
            if (rain.size < 20 || hot.size < 20) null
            else EnsDay(t * 1000, MuznCore.groupedShare(groups, 2.0), MuznCore.groupedShare(groups, 5.0), MuznCore.groupedShare(groups, 10.0),
                MuznCore.quantile(rain, 0.1), MuznCore.quantile(rain, 0.5), MuznCore.quantile(rain, 0.9), MuznCore.quantile(hot, 0.1), MuznCore.quantile(hot, 0.9), rain.size)
        }
    }.getOrDefault(emptyList())

    // Accuracy

    /** Hourly METAR readings of one airport for the last month, keyed by the hour (seconds): temperature and wind in km/h. */
    private suspend fun metarSeries(station: String?): Pair<Map<Long, Double>, Map<Long, Double>> {
        val none: Pair<Map<Long, Double>, Map<Long, Double>> = emptyMap<Long, Double>() to emptyMap<Long, Double>()
        if (station == null) return none
        return runCatching {
            val arr = JSONArray(Api.text("https://aviationweather.gov/api/data/metar?ids=$station&format=json&hours=720", 30_000)).objects()
            val bestDist = HashMap<Long, Double>(); val bestT = HashMap<Long, Double>(); val bestW = HashMap<Long, Double>()
            for (m in arr) {
                val ot = m.num("obsTime") ?: continue
                val t = m.num("temp") ?: continue
                val hr = Math.round(ot / 3600.0) * 3600L
                val dist = abs(ot - hr)
                if (dist > 1200) continue
                val cur = bestDist[hr]
                if (cur == null || dist < cur) {
                    bestDist[hr] = dist; bestT[hr] = t
                    val w = m.num("wspd"); if (w != null) bestW[hr] = w * 1.852 else bestW.remove(hr)
                }
            }
            bestT.toMap() to bestW.toMap()
        }.getOrDefault(none)
    }

    suspend fun scores(lat: Double, lon: Double, station: String?): ModelScores {
        val file = File(Store.cacheDir(), String.format(Locale.US, "scores_%.2f_%.2f.json", lat, lon))
        if (file.exists() && System.currentTimeMillis() - file.lastModified() < 3L * 86_400_000) runCatching { return ModelScores.from(JSONObject(file.readText())) }
        return coroutineScope {
            val f = SimpleDateFormat("yyyy-MM-dd", Locale.US); val now = System.currentTimeMillis()
            val q = Api.ll(lat, lon); q["hourly"] = "temperature_2m,precipitation,wind_speed_10m"
            q["start_date"] = f.format(now - 31 * 86_400_000L); q["end_date"] = f.format(now - 6 * 86_400_000L)
            val p = Api.ll(lat, lon); p["hourly"] = "temperature_2m_previous_day1,precipitation_previous_day1,wind_speed_10m_previous_day1"
            p["past_days"] = "31"; p["forecast_days"] = "1"; p["models"] = ids
            val truthJ = async { runCatching { JSONObject(Api.text(Api.url("https://archive-api.open-meteo.com/v1/archive", q), 30_000)).getJSONObject("hourly") }.getOrNull() }
            val runsJ = async { runCatching { JSONObject(Api.text(Api.url("https://previous-runs-api.open-meteo.com/v1/forecast", p), 40_000)).getJSONObject("hourly") }.getOrNull() }
            val metarJ = async { metarSeries(station) }
            val truth = truthJ.await() ?: return@coroutineScope ModelScores()
            val runs = runsJ.await() ?: return@coroutineScope ModelScores()
            val metar = metarJ.await()
            val tt = truth.longs("time"); val rt = runs.longs("time")

            fun era(k: String): Map<Long, Double> { val v = truth.nums(k); val o = HashMap<Long, Double>(); tt.indices.forEach { i -> v.getOrNull(i)?.let { o[tt[i]] = it } }; return o }
            fun errors(field: String, obs: Map<Long, Double>): Map<String, Double> {
                val ob = rt.map { obs[it] }; val out = HashMap<String, Double>()
                for ((id, _, _) in Api.catalog) {
                    val v = runs.nums("${field}_previous_day1_$id")
                    WxCore.meanAbsError(rt.indices.map { v.getOrNull(it) }, ob, 120)?.let { out[id] = it.first }
                }
                return out
            }

            var src = "METAR"
            var tErr = if (metar.first.size >= 120) errors("temperature_2m", metar.first) else emptyMap()
            if (tErr.isEmpty()) { tErr = errors("temperature_2m", era("temperature_2m")); src = "ERA5" }
            var wErr = if (metar.second.size >= 120) errors("wind_speed_10m", metar.second) else emptyMap()
            if (wErr.isEmpty()) wErr = errors("wind_speed_10m", era("wind_speed_10m"))
            val s = ModelScores(tErr, errors("precipitation", era("precipitation")), wErr, src)
            if (!s.isEmpty) runCatching { file.writeText(s.json().toString()) }
            s
        }
    }

    // Model details

    suspend fun meta(id: String): ModelMeta? = runCatching {
        val domain = facts[id]?.second ?: return@runCatching null
        val o = JSONObject(Api.text("https://api.open-meteo.com/data/$domain/static/meta.json", 15_000))
        val run = o.num("last_run_initialisation_time") ?: o.num("last_run_availability_time")
        val upd = o.num("update_interval_seconds")
        ModelMeta(run?.let { (it * 1000).toLong() }, upd?.takeIf { it > 0 }?.let { (86_400 / it).roundToInt() })
    }.getOrNull()
}
