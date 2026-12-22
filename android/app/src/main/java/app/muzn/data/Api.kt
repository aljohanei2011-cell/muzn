package app.muzn.data

import app.muzn.core.MuznCore
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.util.Calendar
import java.util.Locale

/** Network requests (Open-Meteo, CAMS, aviationweather.gov). Each extra fails quietly. */
object Api {
    private class HttpError(val status: Int) : java.io.IOException("HTTP $status")

    /** A brief failure (dropped connection, busy server) is tried again; being offline, or a long request that timed out, is not. */
    suspend fun bytes(url: String, timeoutMs: Int = 20_000, retry: Boolean = true): ByteArray {
        var attempt = 0
        while (true) {
            try { return once(url, timeoutMs) } catch (e: java.io.IOException) {
                val giveUp = !retry || e is java.net.UnknownHostException || (e is java.net.SocketTimeoutException && timeoutMs > 20_000)
                val wait = if (giveUp) null else MuznCore.retryDelayMs((e as? HttpError)?.status ?: 0, attempt)
                delay(wait ?: throw e)
                attempt++
            }
        }
    }

    private suspend fun once(url: String, timeoutMs: Int): ByteArray = withContext(Dispatchers.IO) {
        val c = URL(url).openConnection() as HttpURLConnection
        c.connectTimeout = timeoutMs; c.readTimeout = timeoutMs
        c.setRequestProperty("User-Agent", "Muzn/1.0 (personal weather app)")
        c.useCaches = false
        try {
            if (c.responseCode !in 200..299) throw HttpError(c.responseCode)
            c.inputStream.use { it.readBytes() }
        } finally { c.disconnect() }
    }

    suspend fun text(url: String, timeoutMs: Int = 20_000) = String(bytes(url, timeoutMs), Charsets.UTF_8)

    fun url(base: String, q: Map<String, String>) = base + "?" + q.entries.sortedBy { it.key }.joinToString("&") { "${it.key}=${URLEncoder.encode(it.value, "UTF-8")}" }

    fun ll(lat: Double, lon: Double) = mutableMapOf("latitude" to String.format(Locale.US, "%.4f", lat), "longitude" to String.format(Locale.US, "%.4f", lon),
        "timezone" to "auto", "timeformat" to "unixtime")

    // Forecast

    suspend fun forecast(lat: Double, lon: Double, days: Int = 10): Forecast {
        val q = ll(lat, lon)
        q["current"] = "temperature_2m,apparent_temperature,relative_humidity_2m,dew_point_2m,weather_code,is_day,wind_speed_10m,wind_gusts_10m,wind_direction_10m,precipitation,uv_index,visibility"
        q["minutely_15"] = "precipitation"; q["forecast_minutely_15"] = "24"
        q["hourly"] = "temperature_2m,apparent_temperature,precipitation_probability,precipitation,weather_code,is_day,wind_speed_10m,wind_gusts_10m,uv_index,relative_humidity_2m,cape,visibility,shortwave_radiation,direct_normal_irradiance,diffuse_radiation,pressure_msl"
        q["daily"] = "weather_code,temperature_2m_max,temperature_2m_min,precipitation_sum,precipitation_probability_max,wind_gusts_10m_max,uv_index_max"
        q["past_days"] = "1"; q["forecast_days"] = "$days"
        return parseForecast(text(url("https://api.open-meteo.com/v1/forecast", q)), System.currentTimeMillis())
    }

    fun parseForecast(raw: String, fetchedAt: Long): Forecast {
        val o = JSONObject(raw)
        val c = o.getJSONObject("current")
        val cur = Current(c.optLong("time") * 1000, c.num("temperature_2m") ?: 0.0, c.num("apparent_temperature") ?: c.num("temperature_2m") ?: 0.0,
            c.num("relative_humidity_2m") ?: 0.0, c.num("dew_point_2m") ?: 0.0, (c.num("weather_code") ?: 0.0).toInt(), (c.num("is_day") ?: 1.0) > 0,
            c.num("wind_speed_10m") ?: 0.0, c.num("wind_gusts_10m") ?: 0.0, c.num("wind_direction_10m") ?: 0.0, c.num("precipitation") ?: 0.0,
            c.num("uv_index") ?: 0.0, c.num("visibility"))
        val h = o.getJSONObject("hourly")
        val ht = h.longs("time"); val temp = h.nums("temperature_2m"); val feels = h.nums("apparent_temperature"); val prob = h.nums("precipitation_probability")
        val pr = h.nums("precipitation"); val code = h.nums("weather_code"); val day = h.nums("is_day"); val wind = h.nums("wind_speed_10m")
        val gust = h.nums("wind_gusts_10m"); val uv = h.nums("uv_index"); val rh = h.nums("relative_humidity_2m"); val cape = h.nums("cape"); val vis = h.nums("visibility")
        val sw = h.nums("shortwave_radiation"); val dni = h.nums("direct_normal_irradiance"); val dhi = h.nums("diffuse_radiation"); val pres = h.nums("pressure_msl")
        val hours = ht.indices.mapNotNull { i ->
            val tv = temp.getOrNull(i) ?: return@mapNotNull null
            Hour(ht[i] * 1000, tv, feels.getOrNull(i) ?: tv, pr.getOrNull(i) ?: 0.0, prob.getOrNull(i) ?: 0.0, (code.getOrNull(i) ?: 0.0).toInt(),
                (day.getOrNull(i) ?: 1.0) > 0, wind.getOrNull(i) ?: 0.0, gust.getOrNull(i) ?: 0.0, uv.getOrNull(i) ?: 0.0, rh.getOrNull(i) ?: 0.0,
                cape.getOrNull(i) ?: 0.0, vis.getOrNull(i), sw.getOrNull(i), dni.getOrNull(i), dhi.getOrNull(i), pres.getOrNull(i))
        }
        val quarters = o.optJSONObject("minutely_15")?.let { m ->
            val mt = m.longs("time"); val mp = m.nums("precipitation")
            mt.indices.map { Quarter(mt[it] * 1000, mp.getOrNull(it) ?: 0.0) }
        } ?: emptyList()
        val d = o.getJSONObject("daily")
        val dt = d.longs("time"); val dc = d.nums("weather_code"); val mx = d.nums("temperature_2m_max"); val mn = d.nums("temperature_2m_min")
        val ps = d.nums("precipitation_sum"); val pp = d.nums("precipitation_probability_max"); val dg = d.nums("wind_gusts_10m_max"); val du = d.nums("uv_index_max")
        val days = dt.indices.mapNotNull { i ->
            val a = mx.getOrNull(i) ?: return@mapNotNull null; val b = mn.getOrNull(i) ?: return@mapNotNull null
            Day(dt[i] * 1000, (dc.getOrNull(i) ?: 0.0).toInt(), a, b, ps.getOrNull(i) ?: 0.0, pp.getOrNull(i) ?: 0.0, dg.getOrNull(i) ?: 0.0, du.getOrNull(i) ?: 0.0)
        }
        require(hours.isNotEmpty() && days.isNotEmpty())
        return Forecast(cur, hours, quarters, days, fetchedAt, raw, o.optString("timezone"))
    }

    /** Air quality now (CAMS, European index). */
    suspend fun air(lat: Double, lon: Double): AirNow? = runCatching {
        val q = ll(lat, lon); q["current"] = "european_aqi,pm2_5,pm10,dust"
        val c = JSONObject(text(url("https://air-quality-api.open-meteo.com/v1/air-quality", q))).getJSONObject("current")
        c.num("european_aqi")?.let { AirNow(it, c.num("pm2_5"), c.num("pm10"), c.num("dust")) }
    }.getOrNull()

    suspend fun yanbuWind(): Double? = runCatching {
        val q = ll(24.09, 38.06); q["current"] = "wind_speed_10m,wind_gusts_10m"
        val c = JSONObject(text(url("https://api.open-meteo.com/v1/forecast", q))).getJSONObject("current")
        c.num("wind_gusts_10m") ?: c.num("wind_speed_10m")
    }.getOrNull()

    /** Weather now at Yanbu, mid-road and Madinah as one driving verdict; null when any point is missing. */
    suspend fun roadYanbuMadinah(): MuznCore.Verdict? = runCatching {
        val q = mapOf("latitude" to "24.09,24.35,24.47", "longitude" to "38.06,38.90,39.61", "current" to "precipitation,wind_gusts_10m,visibility", "timezone" to "GMT")
        val list = JSONArray(text(url("https://api.open-meteo.com/v1/forecast", q))).objects().map { it.getJSONObject("current") }
        MuznCore.roadVerdict(listOf("ينبع", "منتصف الطريق", "المدينة"), list.map { it.num("precipitation") }, list.map { it.num("wind_gusts_10m") }, list.map { it.num("visibility") })
    }.getOrNull()

    // Dust (CAMS)

    suspend fun dust(lat: Double, lon: Double): List<DustHour> = runCatching {
        val q = ll(lat, lon); q["hourly"] = "dust"; q["forecast_days"] = "4"
        val h = JSONObject(text(url("https://air-quality-api.open-meteo.com/v1/air-quality", q))).getJSONObject("hourly")
        val t = h.longs("time"); val v = h.nums("dust")
        t.indices.mapNotNull { i -> v.getOrNull(i)?.let { DustHour(t[i] * 1000, it) } }
    }.getOrDefault(emptyList())

    // Normals (ERA5 1991–last year), one value per day of the year

    suspend fun normals(lat: Double, lon: Double): List<NormalDay>? = runCatching {
        val q = ll(lat, lon); q["timeformat"] = "iso8601"
        q["start_date"] = "1991-01-01"; q["end_date"] = "${Calendar.getInstance().get(Calendar.YEAR) - 1}-12-31"
        q["daily"] = "temperature_2m_max,temperature_2m_min,precipitation_sum"
        val d = JSONObject(text(url("https://archive-api.open-meteo.com/v1/archive", q), 45_000)).getJSONObject("daily")
        val ta = d.getJSONArray("time"); val dates = List(ta.length()) { ta.getString(it) }
        val table = withContext(Dispatchers.Default) { MuznCore.normalsTable(dates, d.nums("temperature_2m_max"), d.nums("temperature_2m_min"), d.nums("precipitation_sum")) }
        table.map { n -> NormalDay(n?.tMax ?: Double.NaN, n?.tMin ?: Double.NaN, n?.rainChance ?: 0.0) }.takeIf { l -> l.any { !it.tMax.isNaN() } }
    }.getOrNull()

    // Nearest airport station (METAR)

    private val stationNames = mapOf(
        "OERK" to "مطار الملك خالد، الرياض", "OEJN" to "مطار الملك عبدالعزيز، جدة", "OEDF" to "مطار الملك فهد، الدمام", "OEDR" to "الظهران",
        "OEMA" to "مطار المدينة المنورة", "OEAB" to "مطار أبها", "OETF" to "مطار الطائف", "OETB" to "مطار تبوك", "OEHL" to "مطار حائل",
        "OEGS" to "مطار القصيم", "OEAH" to "مطار الأحساء", "OEPA" to "القيصومة، حفر الباطن", "OEGN" to "مطار جازان", "OENG" to "مطار نجران",
        "OEBH" to "مطار بيشة", "OEBA" to "مطار الباحة", "OEKM" to "خميس مشيط", "OEWD" to "وادي الدواسر", "OESH" to "مطار شرورة",
        "OEDM" to "مطار الدوادمي", "OERF" to "مطار رفحاء", "OERR" to "مطار عرعر", "OETR" to "مطار طريف", "OEGT" to "مطار القريات",
        "OESK" to "مطار الجوف", "OEAO" to "مطار العلا", "OEYN" to "مطار ينبع", "OEWJ" to "مطار الوجه", "OEPS" to "الخرج", "OEMK" to "مطار مكة",
    )

    fun metarWeather(s: String?): String? {
        if (s.isNullOrBlank()) return null
        return when {
            "TS" in s -> "عاصفة رعدية"
            "RA" in s -> if ("+" in s) "مطر غزير" else if ("-" in s) "مطر خفيف" else "مطر"
            "DZ" in s -> "رذاذ"
            "SS" in s || "DS" in s -> "عاصفة ترابية"
            "BLDU" in s || "BLSA" in s -> "غبار مثار"
            "DU" in s || "SA" in s -> "غبار عالق"
            "HZ" in s -> "غبار خفيف (عتمة)"
            "FG" in s -> "ضباب"
            "BR" in s -> "شبورة"
            else -> null
        }
    }

    suspend fun observation(lat: Double, lon: Double): Observation? = runCatching {
        val b = String.format(Locale.US, "%.2f,%.2f,%.2f,%.2f", lat - 1, lon - 1.1, lat + 1, lon + 1.1)
        val arr = JSONArray(text("https://aviationweather.gov/api/data/metar?bbox=$b&format=json")).objects()
        val rows = arr.mapNotNull { m ->
            val id = m.optString("icaoId").ifEmpty { return@mapNotNull null }
            val la = m.num("lat") ?: return@mapNotNull null; val lo = m.num("lon") ?: return@mapNotNull null
            MuznCore.Station(id, stationNames[id] ?: m.optString("name", id), la, lo) to m
        }
        val near = MuznCore.nearest(rows.map { it.first }, lat, lon, 90.0) ?: return@runCatching null
        val m = rows.first { it.first == near.first }.second
        val vis = when (val v = m.opt("visib")) {
            is String -> if (v == "6+") "أكثر من 10 كم" else "$v ميل"
            is Number -> if (v.toDouble() >= 6) "أكثر من 10 كم" else String.format(Locale.US, "%.1f كم", v.toDouble() * 1.609)
            else -> null
        }
        Observation(near.first.id, near.first.name, near.second, (m.num("obsTime") ?: (System.currentTimeMillis() / 1000.0)).toLong() * 1000,
            m.num("temp"), m.num("dewp"), m.num("wdir"), m.num("wspd")?.let(MuznCore::knotsToKmh), vis, metarWeather(m.optString("wxString")))
    }.getOrNull()

    // Odds from a grand ensemble: eight systems from six centres, each counting equally for the rain chance (Muzn 1.4)

    val ensembles = listOf("ecmwf_ifs025_ensemble", "ecmwf_aifs025_ensemble", "google_weathernext2_ensemble", "ncep_gefs025",
        "ncep_aigefs025", "icon_seamless_eps", "gem_global_ensemble", "ukmo_global_ensemble_20km")

    /** Daily member series of one variable, grouped by ensemble system (keys end with the model id). */
    fun membersBySystem(d: JSONObject, variable: String): List<List<List<Double?>>> {
        val out = ensembles.associateWith { ArrayList<List<Double?>>() }
        for (k in d.keys()) {
            if (!k.startsWith(variable)) continue
            val id = ensembles.filter { k.endsWith("_$it") }.maxByOrNull { it.length } ?: continue
            out.getValue(id).add(d.nums(k))
        }
        return out.values.filter { it.isNotEmpty() }
    }

    suspend fun ensembleDaily(lat: Double, lon: Double): JSONObject? = runCatching {
        val q = ll(lat, lon)
        q["daily"] = "precipitation_sum,temperature_2m_max"; q["models"] = ensembles.joinToString(","); q["forecast_days"] = "10"
        JSONObject(text(url("https://ensemble-api.open-meteo.com/v1/ensemble", q), 40_000)).getJSONObject("daily")
    }.getOrNull()

    suspend fun odds(lat: Double, lon: Double): List<OddsDay> = runCatching {
        val d = ensembleDaily(lat, lon) ?: return@runCatching emptyList()
        val times = d.longs("time")
        val precip = membersBySystem(d, "precipitation_sum"); val tmax = membersBySystem(d, "temperature_2m_max")
        times.indices.mapNotNull { i ->
            val od = MuznCore.groupedOdds(precip.map { g -> g.map { it.getOrNull(i) } }, tmax.map { g -> g.map { it.getOrNull(i) } }) ?: return@mapNotNull null
            OddsDay(times[i] * 1000, od.rain, od.heavy, od.tLo, od.tMid, od.tHi, od.members)
        }
    }.getOrDefault(emptyList())

    // Places

    suspend fun search(text: String): List<Place> = runCatching {
        val t = text.trim(); if (t.length < 2) return@runCatching emptyList()
        val r = JSONObject(text(url("https://geocoding-api.open-meteo.com/v1/search", mapOf("name" to t, "language" to "ar", "count" to "10")))).optJSONArray("results") ?: return@runCatching emptyList()
        r.objects().map { p ->
            val region = listOf(p.optString("admin1"), p.optString("country")).filter { it.isNotBlank() }.joinToString("، ")
            val n = p.getString("name")
            Place("geo-${p.optLong("id")}", if (region.isEmpty()) n else "$n · $region", p.getDouble("latitude"), p.getDouble("longitude"))
        }
    }.getOrDefault(emptyList())

    suspend fun briefs(places: List<Place>): Map<String, Brief> = runCatching {
        if (places.isEmpty()) return@runCatching emptyMap()
        val q = mapOf("latitude" to places.joinToString(",") { String.format(Locale.US, "%.3f", it.lat) },
            "longitude" to places.joinToString(",") { String.format(Locale.US, "%.3f", it.lon) },
            "current" to "temperature_2m,weather_code,is_day", "hourly" to "temperature_2m,precipitation", "daily" to "temperature_2m_max,temperature_2m_min",
            "past_days" to "1", "forecast_days" to "2", "timezone" to "auto", "timeformat" to "unixtime")
        val raw = text(url("https://api.open-meteo.com/v1/forecast", q)).trim()
        val list = if (raw.startsWith("[")) JSONArray(raw).objects() else listOf(JSONObject(raw))
        val now = System.currentTimeMillis() / 1000
        places.zip(list).associate { (p, o) ->
            val c = o.getJSONObject("current"); val h = o.getJSONObject("hourly"); val d = o.getJSONObject("daily")
            val ht = h.longs("time"); val tv = h.nums("temperature_2m"); val pv = h.nums("precipitation")
            val idx = ht.indices.filter { ht[it] >= now - 1800 }.take(24)
            val mx = d.nums("temperature_2m_max")
            p.id to Brief(c.num("temperature_2m") ?: 0.0, (c.num("weather_code") ?: 0.0).toInt(), (c.num("is_day") ?: 1.0) > 0,
                idx.mapNotNull { tv.getOrNull(it) }, idx.take(6).any { (pv.getOrNull(it) ?: 0.0) >= 0.2 }, mx.getOrNull(1) ?: 0.0, mx.getOrNull(0), d.nums("temperature_2m_min").getOrNull(1) ?: 0.0)
        }
    }.getOrDefault(emptyMap())

    // Models

    val catalog = listOf(
        Triple("ecmwf_ifs", "ECMWF IFS", "المركز الأوروبي"), Triple("ecmwf_aifs025_single", "ECMWF AIFS", "الأوروبي · ذكاء اصطناعي"),
        Triple("gfs_seamless", "GFS", "NOAA الأمريكية"), Triple("icon_seamless", "ICON", "الأرصاد الألمانية"),
        Triple("ukmo_seamless", "UKMO", "الأرصاد البريطانية"), Triple("meteofrance_seamless", "ARPEGE", "الأرصاد الفرنسية"),
        Triple("gem_seamless", "GEM", "الأرصاد الكندية"), Triple("jma_seamless", "JMA", "الأرصاد اليابانية"),
        Triple("cma_grapes_global", "GRAPES", "الأرصاد الصينية"),
        Triple("ncep_aigfs025", "AIGFS", "NOAA · ذكاء اصطناعي"), Triple("dwd_aicon_global_native", "AICON", "الألمانية · ذكاء اصطناعي"),
        Triple("ncep_hgefs025_ensemble_mean", "HGEFS", "NOAA · مزيج ٦٢ سيناريو"),
    )

    /** The next 24 hours as forecast 3, 2, 1 and 0 days ago (oldest first): rain total and highest temperature. */
    suspend fun revisions(lat: Double, lon: Double): Pair<List<Double>, List<Double>>? = runCatching {
        val leads = listOf("_previous_day3", "_previous_day2", "_previous_day1", "")
        val q = ll(lat, lon); q["hourly"] = leads.flatMap { listOf("precipitation$it", "temperature_2m$it") }.joinToString(","); q["forecast_days"] = "2"
        val h = JSONObject(text(url("https://previous-runs-api.open-meteo.com/v1/forecast", q), 25_000)).getJSONObject("hourly")
        val t = h.longs("time"); val now = System.currentTimeMillis() / 1000
        val idx = t.indices.filter { t[it] >= now - 1800 && t[it] < now + 86_400 }
        if (idx.size < 12) return@runCatching null
        val rain = leads.map { l -> val p = h.nums("precipitation$l"); idx.sumOf { p.getOrNull(it) ?: 0.0 } }
        val tmax = leads.map { l -> val tv = h.nums("temperature_2m$l"); idx.mapNotNull { tv.getOrNull(it) }.maxOrNull() ?: return@runCatching null }
        rain to tmax
    }.getOrNull()
}
