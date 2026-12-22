package app.muzn.core

import java.util.Calendar
import java.util.TimeZone
import kotlin.math.abs
import kotlin.math.asin
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt

/** Pure rules behind Muzn's extra weather features; same rules as muzn/Core/MuznCore.swift. */
object MuznCore {

    // Levels

    fun lightningLevel(code: Int, cape: Double, prob: Double, precip: Double): Int = when {
        code >= 95 -> if (cape >= 1500) 3 else 2
        cape >= 1500 && (prob >= 30 || precip > 0.2) -> 2
        cape >= 800 && (prob >= 20 || precip > 0) -> 1
        else -> 0
    }

    fun dustLevel(ugm3: Double): Int = when { ugm3 < 300 -> 0; ugm3 < 800 -> 1; ugm3 < 2000 -> 2; else -> 3 }
    fun dustText(level: Int) = listOf("لا يوجد", "خفيف", "غبار مثار", "عاصفة غبار")[level.coerceIn(0, 3)]

    // Compared with normal

    private val cum = intArrayOf(0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334)
    fun dayOfYear(month: Int, day: Int): Int = cum[month.coerceIn(1, 12) - 1] + min(day, if (month == 2) 28 else 31)
    fun circularGap(a: Int, b: Int): Int { val d = abs(a - b); return min(d, 365 - d) }

    data class Normal(val tMax: Double, val tMin: Double, val rainChance: Double, val years: Int)

    fun normal(dates: List<String>, tMax: List<Double?>, tMin: List<Double?>, precip: List<Double?>, month: Int, day: Int, window: Int = 7): Normal? {
        val target = dayOfYear(month, day)
        var hi = 0.0; var lo = 0.0; var nT = 0; var wet = 0; var nP = 0
        val years = HashSet<String>()
        dates.forEachIndexed { i, d ->
            val p = d.split("-")
            if (p.size != 3) return@forEachIndexed
            val m = p[1].toIntOrNull() ?: return@forEachIndexed
            val dd = p[2].toIntOrNull() ?: return@forEachIndexed
            if (circularGap(dayOfYear(m, dd), target) > window) return@forEachIndexed
            years.add(p[0])
            val a = tMax.getOrNull(i); val b = tMin.getOrNull(i)
            if (a != null && b != null) { hi += a; lo += b; nT++ }
            precip.getOrNull(i)?.let { nP++; if (it >= 1) wet++ }
        }
        if (years.size < 5 || nT == 0) return null
        return Normal(hi / nT, lo / nT, if (nP > 0) wet.toDouble() / nP else 0.0, years.size)
    }

    /** Normals for every day of the year (index 0 = 1 January) in one pass over the history. */
    fun normalsTable(dates: List<String>, tMax: List<Double?>, tMin: List<Double?>, precip: List<Double?>, window: Int = 7): List<Normal?> {
        val hi = DoubleArray(365); val lo = DoubleArray(365); val nT = IntArray(365); val wet = IntArray(365); val nP = IntArray(365)
        val years = Array(365) { HashSet<Int>() }
        dates.forEachIndexed { i, d ->
            val p = d.split("-")
            if (p.size != 3) return@forEachIndexed
            val y = p[0].toIntOrNull() ?: return@forEachIndexed
            val m = p[1].toIntOrNull() ?: return@forEachIndexed
            val dd = p[2].toIntOrNull() ?: return@forEachIndexed
            val doy = dayOfYear(m, dd)
            val a = tMax.getOrNull(i); val b = tMin.getOrNull(i); val r = precip.getOrNull(i)
            for (k in -window..window) {
                val j = ((doy - 1 + k) % 365 + 365) % 365
                years[j].add(y)
                if (a != null && b != null) { hi[j] += a; lo[j] += b; nT[j]++ }
                if (r != null) { nP[j]++; if (r >= 1) wet[j]++ }
            }
        }
        return (0 until 365).map { j ->
            if (years[j].size < 5 || nT[j] == 0) null
            else Normal(hi[j] / nT[j], lo[j] / nT[j], if (nP[j] > 0) wet[j].toDouble() / nP[j] else 0.0, years[j].size)
        }
    }

    fun normalSentence(value: Double, normal: Double): String {
        val d = value - normal
        if (abs(d) < 1.5) return "قريبة من المعتاد لهذا اليوم"
        val n = abs(d).roundToInt()
        return if (d > 0) "أحرّ من المعتاد لهذا اليوم بـ $n°" else "أبرد من المعتاد لهذا اليوم بـ $n°"
    }

    fun yesterdaySentence(today: Double, yesterday: Double): String {
        val d = today - yesterday
        if (abs(d) < 1) return "مثل أمس تقريباً"
        val n = abs(d).roundToInt()
        return if (d > 0) "أحرّ من أمس بـ $n°" else "أبرد من أمس بـ $n°"
    }

    // Odds from ensembles

    fun quantile(v: List<Double>, q: Double): Double {
        val s = v.sorted()
        if (s.isEmpty()) return Double.NaN
        val x = q * (s.size - 1)
        val i = kotlin.math.floor(x).toInt(); val f = x - i
        return if (i + 1 < s.size) s[i] + (s[i + 1] - s[i]) * f else s[i]
    }

    fun share(v: List<Double>, atLeast: Double): Double = if (v.isEmpty()) 0.0 else v.count { it >= atLeast }.toDouble() / v.size

    data class DayOdds(val rain: Double, val heavy: Double, val tLo: Double, val tMid: Double, val tHi: Double, val members: Int)

    fun odds(precip: List<Double?>, tMax: List<Double?>): DayOdds? {
        val p = precip.filterNotNull(); val t = tMax.filterNotNull()
        if (p.size < 5 || t.size < 5) return null
        return DayOdds(share(p, 1.0), share(p, 10.0), quantile(t, 0.1), quantile(t, 0.5), quantile(t, 0.9), min(p.size, t.size))
    }

    fun percent(f: Double): Int = (f * 20).roundToInt() * 5

    // Popular seasons (Najdi calendar, approximate: sources differ by a day)

    data class Season(val name: String, val month: Int, val day: Int, val days: Int, val note: String)

    val seasons = listOf(
        Season("الوسم", 10, 16, 52, "موسم أمطار الخريف ونبات الأرض"),
        Season("المربعانية", 12, 7, 39, "بداية شدة البرد وطول الليل"),
        Season("الشبط", 1, 15, 26, "برد قارس ورياح باردة"),
        Season("العقارب", 2, 10, 39, "انتقال من البرد إلى الاعتدال، مع تقلبات"),
        Season("الحميمين", 3, 21, 26, "اعتدال الربيع وبداية الدفء"),
        Season("الذراعين", 4, 16, 26, "دفء متزايد وأمطار رعدية أحياناً"),
        Season("الثريا", 5, 12, 39, "التحول نحو الصيف"),
        Season("التويبع", 6, 20, 13, "ارتفاع الحرارة"),
        Season("الجوزاء", 7, 3, 26, "اشتداد الحر"),
        Season("المرزم", 7, 29, 13, "حر شديد"),
        Season("الكليبين", 8, 11, 13, "آخر شدة الحر"),
        Season("سهيل", 8, 24, 53, "انكسار الحر تدريجياً وبرودة الليل"),
    )

    data class SeasonNow(val season: Season, val dayIndex: Int, val next: Season, val daysToNext: Int)

    fun season(month: Int, day: Int): SeasonNow {
        val doy = dayOfYear(month, day)
        var best = 0; var bestAgo = Int.MAX_VALUE
        seasons.forEachIndexed { i, s ->
            val ago = (doy - dayOfYear(s.month, s.day) + 365) % 365
            if (ago < bestAgo) { bestAgo = ago; best = i }
        }
        val s = seasons[best]; val n = seasons[(best + 1) % seasons.size]
        return SeasonNow(s, bestAgo + 1, n, s.days - bestAgo)
    }

    // Nearest observing station

    fun distanceKm(lat1: Double, lon1: Double, lat2: Double, lon2: Double): Double {
        val p = Math.PI / 180
        val a = sin((lat2 - lat1) * p / 2); val b = sin((lon2 - lon1) * p / 2)
        val h = a * a + cos(lat1 * p) * cos(lat2 * p) * b * b
        return 2 * 6371.0 * asin(min(1.0, sqrt(h)))
    }

    data class Station(val id: String, val name: String, val lat: Double, val lon: Double)

    fun nearest(stations: List<Station>, lat: Double, lon: Double, maxKm: Double = 80.0): Pair<Station, Double>? =
        stations.map { it to distanceKm(lat, lon, it.lat, it.lon) }.filter { it.second <= maxKm }.minByOrNull { it.second }

    fun humidity(temp: Double, dew: Double): Double {
        val a = 17.625; val b = 243.04
        return min(100.0, 100 * exp(a * dew / (b + dew) - a * temp / (b + temp)))
    }

    fun knotsToKmh(kt: Double) = kt * 1.852

    // Heat stress

    fun heatIndex(temp: Double, rh: Double): Double {
        if (temp < 27) return temp
        val t = temp * 9 / 5 + 32
        var hi = 0.5 * (t + 61 + (t - 68) * 1.2 + rh * 0.094)
        if ((hi + t) / 2 >= 80) {
            hi = -42.379 + 2.04901523 * t + 10.14333127 * rh - 0.22475541 * t * rh - 0.00683783 * t * t -
                0.05481717 * rh * rh + 0.00122874 * t * t * rh + 0.00085282 * t * rh * rh - 0.00000199 * t * t * rh * rh
            if (rh < 13 && t in 80.0..112.0) hi -= (13 - rh) / 4 * sqrt((17 - abs(t - 95)) / 17)
            if (rh > 85 && t in 80.0..87.0) hi += (rh - 85) / 10 * (87 - t) / 5
        }
        return (hi - 32) * 5 / 9
    }

    fun heatLevel(hi: Double): Int = when { hi < 27 -> 0; hi < 32 -> 1; hi < 41 -> 2; hi < 54 -> 3; else -> 4 }
    fun heatText(level: Int) = listOf("لا إجهاد", "حذر", "حذر شديد", "خطر", "خطر شديد")[level.coerceIn(0, 4)]

    // Alerts

    data class AlertHour(val time: Long, val temp: Double, val feels: Double, val gust: Double, val precip: Double,
                         val prob: Double, val lightning: Int, val dust: Int, val visibility: Double?)

    data class Thresholds(val heat: Double = 45.0, val gust: Double = 50.0, val rain: Boolean = true, val dust: Boolean = true,
                          val lightning: Boolean = true, val frost: Boolean = true, val fog: Boolean = true)

    data class Alert(val key: String, val title: String, val body: String)

    private fun cal(t: Long, tz: TimeZone) = Calendar.getInstance(tz).apply { timeInMillis = t * 1000 }

    private fun clock(t: Long, tz: TimeZone): String {
        val h = cal(t, tz).get(Calendar.HOUR_OF_DAY)
        val h12 = if (h % 12 == 0) 12 else h % 12
        return "$h12 ${if (h < 12) "ص" else "م"}"
    }

    private fun dayKey(t: Long, tz: TimeZone): String {
        val c = cal(t, tz)
        return "${c.get(Calendar.YEAR)}-${c.get(Calendar.MONTH) + 1}-${c.get(Calendar.DAY_OF_MONTH)}"
    }

    /** [time] and [now] in seconds since 1970. */
    fun alerts(hs: List<AlertHour>, now: Long, th: Thresholds, hours: Double = 12.0, tz: TimeZone = TimeZone.getDefault()): List<Alert> {
        val w = hs.filter { it.time >= now - 1800 && it.time <= now + (hours * 3600).toLong() }
        val out = ArrayList<Alert>()
        if (th.rain) w.firstOrNull { it.precip >= 0.5 && it.prob >= 50 }?.let {
            out += Alert("rain-" + dayKey(it.time, tz), "مطر قادم", "يُتوقع مطر قرابة ${clock(it.time, tz)} بنسبة ${it.prob.toInt()}%.")
        }
        if (th.lightning) w.firstOrNull { it.lightning >= 2 }?.let {
            out += Alert("lightning-" + dayKey(it.time, tz), "احتمال برق", "عواصف رعدية محتملة قرابة ${clock(it.time, tz)}.")
        }
        w.firstOrNull { it.temp >= th.heat }?.let {
            out += Alert("heat-" + dayKey(it.time, tz), "حرارة عالية", "تصل الحرارة ${it.temp.roundToInt()}° قرابة ${clock(it.time, tz)}.")
        }
        w.firstOrNull { it.gust >= th.gust }?.let {
            out += Alert("wind-" + dayKey(it.time, tz), "رياح شديدة", "هبّات حتى ${it.gust.roundToInt()} كم/س قرابة ${clock(it.time, tz)}.")
        }
        if (th.dust) w.firstOrNull { it.dust >= 2 }?.let {
            out += Alert("dust-" + dayKey(it.time, tz), if (it.dust >= 3) "عاصفة غبار" else "غبار مثار",
                "يُتوقع غبار قرابة ${clock(it.time, tz)}. أغلق النوافذ وانتبه على الطرق.")
        }
        if (th.frost) w.firstOrNull { it.temp <= 2 }?.let {
            out += Alert("frost-" + dayKey(it.time, tz), "احتمال صقيع", "تنخفض الحرارة إلى ${it.temp.roundToInt()}° قرابة ${clock(it.time, tz)}.")
        }
        if (th.fog) w.firstOrNull { (it.visibility ?: 99_999.0) < 1000 }?.let {
            out += Alert("fog-" + dayKey(it.time, tz), "ضباب", "مدى الرؤية أقل من كيلومتر قرابة ${clock(it.time, tz)}. تمهّل على الطرق.")
        }
        return out
    }

    // Morning brief

    fun brief(tMax: Double, tMin: Double, rainProb: Double, rainSum: Double, gustMax: Double, dust: Int, normalMax: Double?): String {
        var s = "العظمى ${tMax.roundToInt()}° والصغرى ${tMin.roundToInt()}°"
        if (normalMax != null && abs(tMax - normalMax) >= 1.5) s += if (tMax > normalMax) "، أحرّ من المعتاد" else "، أبرد من المعتاد"
        val extra = ArrayList<String>()
        if (rainProb >= 50 && rainSum >= 0.5) extra += "مطر محتمل (${rainProb.toInt()}%)"
        else if (rainProb >= 25 && rainSum >= 0.2) extra += "فرصة مطر خفيف"
        if (dust >= 2) extra += dustText(dust)
        if (gustMax >= 45) extra += "رياح نشطة حتى ${gustMax.roundToInt()} كم/س"
        return s + if (extra.isEmpty()) "." else "، و" + extra.joinToString("، و") + "."
    }

    // Models agree?

    fun agreement(totals: List<Double>): Pair<Double, Boolean>? {
        if (totals.isEmpty()) return null
        val wet = totals.count { it >= 0.5 }
        val majorityWet = wet * 2 >= totals.size
        return (if (majorityWet) wet else totals.size - wet).toDouble() / totals.size to majorityWet
    }

    fun confidenceText(share: Double) = if (share >= 0.8) "عالية" else if (share >= 0.6) "متوسطة" else "منخفضة"

    // Muzn 1.2: thermal comfort, official warnings, storms, wadis, weeks ahead, sea

    /** UTCI (°C) from air temperature (°C), mean radiant temperature (°C), 10 m wind (m/s) and vapour pressure (kPa).
     *  Polynomial of Bröde et al. (2012), coefficients from ECMWF thermofeel (Apache-2.0). Generated; do not edit by hand. */
    fun utciPolynomial(t2m: Double, mrt: Double, va: Double, wvp: Double): Double {
        val e_mrt: Double = mrt - t2m
        val t2m2: Double = t2m * t2m
        val t2m3: Double = t2m2 * t2m
        val t2m4: Double = t2m3 * t2m
        val t2m5: Double = t2m4 * t2m
        val t2m6: Double = t2m5 * t2m
        val va2: Double = va * va
        val va3: Double = va2 * va
        val va4: Double = va3 * va
        val va5: Double = va4 * va
        val va6: Double = va5 * va
        val e_mrt2: Double = e_mrt * e_mrt
        val e_mrt3: Double = e_mrt2 * e_mrt
        val e_mrt4: Double = e_mrt3 * e_mrt
        val e_mrt5: Double = e_mrt4 * e_mrt
        val e_mrt6: Double = e_mrt5 * e_mrt
        val wvp2: Double = wvp * wvp
        val wvp3: Double = wvp2 * wvp
        val wvp4: Double = wvp3 * wvp
        val wvp5: Double = wvp4 * wvp
        val wvp6: Double = wvp5 * wvp
        val varh2: Double = va * wvp2
        val va2_rh: Double = va2 * wvp
        val va2_e_mrt: Double = va2 * e_mrt
        val e_mrt_rh: Double = e_mrt * wvp
        val e_mrt_rh2: Double = e_mrt * wvp2
        val e_mrt2_rh: Double = e_mrt2 * wvp
        val e_mrt2_rh2: Double = e_mrt2 * wvp2
        val e_mrt_rh3: Double = e_mrt * wvp3
        val va_e_mrt: Double = va * e_mrt
        val va_e_mrt2: Double = va * e_mrt2
        val va_rh: Double = va * wvp
        val t2m_va: Double = t2m * va
        val e_mrt3_rh: Double = e_mrt3 * wvp
        val e_mrt4_rh: Double = e_mrt4 * wvp
        var u = 0.0
        u += t2m
        u += 6.07562052e-01
        u += -2.27712343e-02 * t2m
        u += 8.06470249e-04 * t2m2
        u += -1.54271372e-04 * t2m3
        u += -3.24651735e-06 * t2m4
        u += 7.32602852e-08 * t2m5
        u += 1.35959073e-09 * t2m6
        u += -2.25836520e00 * va
        u += 8.80326035e-02 * t2m * va
        u += 2.16844454e-03 * t2m2 * va
        u += -1.53347087e-05 * t2m3 * va
        u += -5.72983704e-07 * t2m4 * va
        u += -2.55090145e-09 * t2m5 * va
        u += -7.51269505e-01 * va2
        u += -4.08350271e-03 * t2m * va2
        u += -5.21670675e-05 * t2m2 * va2
        u += 1.94544667e-06 * t2m3 * va2
        u += 1.14099531e-08 * t2m4 * va2
        u += 1.58137256e-01 * va3
        u += -6.57263143e-05 * t2m * va3
        u += 2.22697524e-07 * t2m2 * va3
        u += -4.16117031e-08 * t2m3 * va3
        u += -1.27762753e-02 * va4
        u += 9.66891875e-06 * t2m * va4
        u += 2.52785852e-09 * t2m2 * va4
        u += 4.56306672e-04 * va5
        u += -1.74202546e-07 * t2m * va5
        u += -5.91491269e-06 * va6
        u += 3.98374029e-01 * e_mrt
        u += 1.83945314e-04 * t2m * e_mrt
        u += -1.73754510e-04 * t2m2 * e_mrt
        u += -7.60781159e-07 * t2m3 * e_mrt
        u += 3.77830287e-08 * t2m4 * e_mrt
        u += 5.43079673e-10 * t2m5 * e_mrt
        u += -2.00518269e-02 * va_e_mrt
        u += 8.92859837e-04 * t2m * va_e_mrt
        u += 3.45433048e-06 * t2m2 * va_e_mrt
        u += -3.77925774e-07 * t2m3 * va_e_mrt
        u += -1.69699377e-09 * t2m4 * va_e_mrt
        u += 1.69992415e-04 * va2_e_mrt
        u += -4.99204314e-05 * t2m * va2_e_mrt
        u += 2.47417178e-07 * t2m2 * va2_e_mrt
        u += 1.07596466e-08 * t2m3 * va2_e_mrt
        u += 8.49242932e-05 * va3 * e_mrt
        u += 1.35191328e-06 * t2m * va3 * e_mrt
        u += -6.21531254e-09 * t2m2 * va3 * e_mrt
        u += -4.99410301e-06 * va4 * e_mrt
        u += -1.89489258e-08 * t2m * va4 * e_mrt
        u += 8.15300114e-08 * va5 * e_mrt
        u += 7.55043090e-04 * e_mrt2
        u += -5.65095215e-05 * t2m * e_mrt2
        u += -4.52166564e-07 * t2m2 * e_mrt2
        u += 2.46688878e-08 * t2m3 * e_mrt2
        u += 2.42674348e-10 * t2m4 * e_mrt2
        u += 1.54547250e-04 * va_e_mrt2
        u += 5.24110970e-06 * t2m * va_e_mrt2
        u += -8.75874982e-08 * t2m2 * va_e_mrt2
        u += -1.50743064e-09 * t2m3 * va_e_mrt2
        u += -1.56236307e-05 * va2 * e_mrt2
        u += -1.33895614e-07 * t2m * va2 * e_mrt2
        u += 2.49709824e-09 * t2m2 * va2 * e_mrt2
        u += 6.51711721e-07 * va3 * e_mrt2
        u += 1.94960053e-09 * t2m * va3 * e_mrt2
        u += -1.00361113e-08 * va4 * e_mrt2
        u += -1.21206673e-05 * e_mrt3
        u += -2.18203660e-07 * t2m * e_mrt3
        u += 7.51269482e-09 * t2m2 * e_mrt3
        u += 9.79063848e-11 * t2m3 * e_mrt3
        u += 1.25006734e-06 * va * e_mrt3
        u += -1.81584736e-09 * t2m_va * e_mrt3
        u += -3.52197671e-10 * t2m2 * va * e_mrt3
        u += -3.36514630e-08 * va2 * e_mrt3
        u += 1.35908359e-10 * t2m * va2 * e_mrt3
        u += 4.17032620e-10 * va3 * e_mrt3
        u += -1.30369025e-09 * e_mrt4
        u += 4.13908461e-10 * t2m * e_mrt4
        u += 9.22652254e-12 * t2m2 * e_mrt4
        u += -5.08220384e-09 * va * e_mrt4
        u += -2.24730961e-11 * t2m_va * e_mrt4
        u += 1.17139133e-10 * va2 * e_mrt4
        u += 6.62154879e-10 * e_mrt5
        u += 4.03863260e-13 * t2m * e_mrt5
        u += 1.95087203e-12 * va * e_mrt5
        u += -4.73602469e-12 * e_mrt6
        u += 5.12733497e00 * wvp
        u += -3.12788561e-01 * t2m * wvp
        u += -1.96701861e-02 * t2m2 * wvp
        u += 9.99690870e-04 * t2m3 * wvp
        u += 9.51738512e-06 * t2m4 * wvp
        u += -4.66426341e-07 * t2m5 * wvp
        u += 5.48050612e-01 * va_rh
        u += -3.30552823e-03 * t2m * va_rh
        u += -1.64119440e-03 * t2m2 * va_rh
        u += -5.16670694e-06 * t2m3 * va_rh
        u += 9.52692432e-07 * t2m4 * va_rh
        u += -4.29223622e-02 * va2_rh
        u += 5.00845667e-03 * t2m * va2_rh
        u += 1.00601257e-06 * t2m2 * va2_rh
        u += -1.81748644e-06 * t2m3 * va2_rh
        u += -1.25813502e-03 * va3 * wvp
        u += -1.79330391e-04 * t2m * va3 * wvp
        u += 2.34994441e-06 * t2m2 * va3 * wvp
        u += 1.29735808e-04 * va4 * wvp
        u += 1.29064870e-06 * t2m * va4 * wvp
        u += -2.28558686e-06 * va5 * wvp
        u += -3.69476348e-02 * e_mrt_rh
        u += 1.62325322e-03 * t2m * e_mrt_rh
        u += -3.14279680e-05 * t2m2 * e_mrt_rh
        u += 2.59835559e-06 * t2m3 * e_mrt_rh
        u += -4.77136523e-08 * t2m4 * e_mrt_rh
        u += 8.64203390e-03 * va * e_mrt_rh
        u += -6.87405181e-04 * t2m_va * e_mrt_rh
        u += -9.13863872e-06 * t2m2 * va * e_mrt_rh
        u += 5.15916806e-07 * t2m3 * va * e_mrt_rh
        u += -3.59217476e-05 * va2 * e_mrt_rh
        u += 3.28696511e-05 * t2m * va2 * e_mrt_rh
        u += -7.10542454e-07 * t2m2 * va2 * e_mrt_rh
        u += -1.24382300e-05 * va3 * e_mrt_rh
        u += -7.38584400e-09 * t2m * va3 * e_mrt_rh
        u += 2.20609296e-07 * va4 * e_mrt_rh
        u += -7.32469180e-04 * e_mrt2_rh
        u += -1.87381964e-05 * t2m * e_mrt2_rh
        u += 4.80925239e-06 * t2m2 * e_mrt2_rh
        u += -8.75492040e-08 * t2m3 * e_mrt2_rh
        u += 2.77862930e-05 * va * e_mrt2_rh
        u += -5.06004592e-06 * t2m_va * e_mrt2_rh
        u += 1.14325367e-07 * t2m2 * va * e_mrt2_rh
        u += 2.53016723e-06 * va2 * e_mrt2_rh
        u += -1.72857035e-08 * t2m * va2 * e_mrt2_rh
        u += -3.95079398e-08 * va3 * e_mrt2_rh
        u += -3.59413173e-07 * e_mrt3_rh
        u += 7.04388046e-07 * t2m * e_mrt3_rh
        u += -1.89309167e-08 * t2m2 * e_mrt3_rh
        u += -4.79768731e-07 * va * e_mrt3_rh
        u += 7.96079978e-09 * t2m_va * e_mrt3_rh
        u += 1.62897058e-09 * va2 * e_mrt3_rh
        u += 3.94367674e-08 * e_mrt4_rh
        u += -1.18566247e-09 * t2m * e_mrt4_rh
        u += 3.34678041e-10 * va * e_mrt4_rh
        u += -1.15606447e-10 * e_mrt5 * wvp
        u += -2.80626406e00 * wvp2
        u += 5.48712484e-01 * t2m * wvp2
        u += -3.99428410e-03 * t2m2 * wvp2
        u += -9.54009191e-04 * t2m3 * wvp2
        u += 1.93090978e-05 * t2m4 * wvp2
        u += -3.08806365e-01 * varh2
        u += 1.16952364e-02 * t2m * varh2
        u += 4.95271903e-04 * t2m2 * varh2
        u += -1.90710882e-05 * t2m3 * varh2
        u += 2.10787756e-03 * va2 * wvp2
        u += -6.98445738e-04 * t2m * va2 * wvp2
        u += 2.30109073e-05 * t2m2 * va2 * wvp2
        u += 4.17856590e-04 * va3 * wvp2
        u += -1.27043871e-05 * t2m * va3 * wvp2
        u += -3.04620472e-06 * va4 * wvp2
        u += 5.14507424e-02 * e_mrt_rh2
        u += -4.32510997e-03 * t2m * e_mrt_rh2
        u += 8.99281156e-05 * t2m2 * e_mrt_rh2
        u += -7.14663943e-07 * t2m3 * e_mrt_rh2
        u += -2.66016305e-04 * va * e_mrt_rh2
        u += 2.63789586e-04 * t2m_va * e_mrt_rh2
        u += -7.01199003e-06 * t2m2 * va * e_mrt_rh2
        u += -1.06823306e-04 * va2 * e_mrt_rh2
        u += 3.61341136e-06 * t2m * va2 * e_mrt_rh2
        u += 2.29748967e-07 * va3 * e_mrt_rh2
        u += 3.04788893e-04 * e_mrt2_rh2
        u += -6.42070836e-05 * t2m * e_mrt2_rh2
        u += 1.16257971e-06 * t2m2 * e_mrt2_rh2
        u += 7.68023384e-06 * va * e_mrt2_rh2
        u += -5.47446896e-07 * t2m_va * e_mrt2_rh2
        u += -3.59937910e-08 * va2 * e_mrt2_rh2
        u += -4.36497725e-06 * e_mrt3 * wvp2
        u += 1.68737969e-07 * t2m * e_mrt3 * wvp2
        u += 2.67489271e-08 * va * e_mrt3 * wvp2
        u += 3.23926897e-09 * e_mrt4 * wvp2
        u += -3.53874123e-02 * wvp3
        u += -2.21201190e-01 * t2m * wvp3
        u += 1.55126038e-02 * t2m2 * wvp3
        u += -2.63917279e-04 * t2m3 * wvp3
        u += 4.53433455e-02 * va * wvp3
        u += -4.32943862e-03 * t2m_va * wvp3
        u += 1.45389826e-04 * t2m2 * va * wvp3
        u += 2.17508610e-04 * va2 * wvp3
        u += -6.66724702e-05 * t2m * va2 * wvp3
        u += 3.33217140e-05 * va3 * wvp3
        u += -2.26921615e-03 * e_mrt_rh3
        u += 3.80261982e-04 * t2m * e_mrt_rh3
        u += -5.45314314e-09 * t2m2 * e_mrt_rh3
        u += -7.96355448e-04 * va * e_mrt_rh3
        u += 2.53458034e-05 * t2m_va * e_mrt_rh3
        u += -6.31223658e-06 * va2 * e_mrt_rh3
        u += 3.02122035e-04 * e_mrt2 * wvp3
        u += -4.77403547e-06 * t2m * e_mrt2 * wvp3
        u += 1.73825715e-06 * va * e_mrt2 * wvp3
        u += -4.09087898e-07 * e_mrt3 * wvp3
        u += 6.14155345e-01 * wvp4
        u += -6.16755931e-02 * t2m * wvp4
        u += 1.33374846e-03 * t2m2 * wvp4
        u += 3.55375387e-03 * va * wvp4
        u += -5.13027851e-04 * t2m_va * wvp4
        u += 1.02449757e-04 * va2 * wvp4
        u += -1.48526421e-03 * e_mrt * wvp4
        u += -4.11469183e-05 * t2m * e_mrt * wvp4
        u += -6.80434415e-06 * va * e_mrt * wvp4
        u += -9.77675906e-06 * e_mrt2 * wvp4
        u += 8.82773108e-02 * wvp5
        u += -3.01859306e-03 * t2m * wvp5
        u += 1.04452989e-03 * va * wvp5
        u += 2.47090539e-04 * e_mrt * wvp5
        u += 1.48348065e-03 * wvp6
        return u
    }

    fun saturationVapourPressure(tK: Double): Double {
        val g = doubleArrayOf(-2.8365744e3, -6.028076559e3, 1.954263612e1, -2.737830188e-2, 1.6261698e-5, 7.0229056e-10, -1.8680009e-13, 2.7150305)
        var e = g[7] * kotlin.math.ln(tK)
        for (i in 0 until 7) e += g[i] * Math.pow(tK, (i - 2).toDouble())
        return exp(e) * 0.01
    }

    fun sunElevation(time: Double, lat: Double, lon: Double): Double {
        val d = time / 86_400 + 2_440_587.5 - 2_451_545.0
        val g = Math.toRadians(357.529 + 0.98560028 * d)
        val q = 280.459 + 0.98564736 * d
        val l = Math.toRadians(q + 1.915 * sin(g) + 0.020 * sin(2 * g))
        val e = Math.toRadians(23.439 - 0.00000036 * d)
        val ra = kotlin.math.atan2(cos(e) * sin(l), cos(l))
        val dec = asin(sin(e) * sin(l))
        val gmst = (18.697374558 + 24.06570982441908 * d) % 24
        val ha = Math.toRadians(gmst * 15 + lon) - ra
        val la = Math.toRadians(lat)
        return Math.toDegrees(asin(sin(la) * sin(dec) + cos(la) * cos(dec) * cos(ha)))
    }

    fun meanRadiantTemperature(tC: Double, dni: Double, diffuse: Double, global: Double, sunElevation: Double): Double {
        val sigma = 5.67e-8; val absorb = 0.7; val emiss = 0.97; val h = sunElevation
        val fp = if (h > 0) 0.308 * cos(Math.toRadians(h * (0.998 - h * h / 50_000))) else 0.0
        val s = absorb * (fp * maxOf(0.0, dni) + 0.5 * maxOf(0.0, diffuse) + 0.5 * 0.3 * maxOf(0.0, global))
        val tk = tC + 273.15
        return Math.pow(tk * tk * tk * tk + s / (emiss * sigma), 0.25) - 273.15
    }

    fun utci(tC: Double, rh: Double, windKmh: Double, mrtC: Double): Double {
        val va = (windKmh / 3.6).coerceIn(0.5, 17.0)
        val wvp = saturationVapourPressure(tC + 273.15) * rh / 100 / 10
        return utciPolynomial(tC, mrtC, va, wvp)
    }

    fun utciLevel(u: Double): Int = when { u > 46 -> 4; u > 38 -> 3; u > 32 -> 2; u > 26 -> 1; u >= 9 -> 0; u >= 0 -> -1; u >= -13 -> -2; else -> -3 }

    fun utciText(level: Int) = when (level) {
        4 -> "إجهاد حراري شديد جداً"; 3 -> "إجهاد حراري قوي جداً"; 2 -> "إجهاد حراري قوي"; 1 -> "إجهاد حراري معتدل"
        0 -> "مريح"; -1 -> "برودة خفيفة"; -2 -> "برد معتدل"; else -> "برد قوي"
    }

    fun warningLevel(headline: String, severity: String): Int = when {
        "أحمر" in headline || "red" in headline.lowercase() -> 3
        "برتقالي" in headline || "orange" in headline.lowercase() -> 2
        "أصفر" in headline || "yellow" in headline.lowercase() -> 1
        severity == "Extreme" -> 3; severity == "Severe" -> 2; else -> 1
    }

    fun capPolygon(s: String): List<Pair<Double, Double>> = s.split(' ', '\n').mapNotNull { p ->
        val v = p.split(","); if (v.size != 2) null else { val a = v[0].toDoubleOrNull(); val b = v[1].toDoubleOrNull(); if (a != null && b != null) a to b else null }
    }

    fun inside(lat: Double, lon: Double, poly: List<Pair<Double, Double>>): Boolean {
        if (poly.size < 3) return false
        var c = false; var j = poly.size - 1
        for (i in poly.indices) {
            val (alat, alon) = poly[i]; val (blat, blon) = poly[j]
            if ((alat > lat) != (blat > lat) && lon < (blon - alon) * (lat - alat) / (blat - alat) + alon) c = !c
            j = i
        }
        return c
    }

    fun bearing(lat1: Double, lon1: Double, lat2: Double, lon2: Double): Double {
        val p = Math.PI / 180
        val y = sin((lon2 - lon1) * p) * cos(lat2 * p)
        val x = cos(lat1 * p) * sin(lat2 * p) - sin(lat1 * p) * cos(lat2 * p) * cos((lon2 - lon1) * p)
        return (kotlin.math.atan2(y, x) / p + 360) % 360
    }

    fun stormArrival(cellLat: Double, cellLon: Double, dirDeg: Double, speedKmh: Double, lat: Double, lon: Double, maxHours: Double = 3.0): Int? {
        val km = distanceKm(cellLat, cellLon, lat, lon)
        if (km < 8) return 0
        if (speedKmh < 5) return null
        var diff = abs(bearing(cellLat, cellLon, lat, lon) - dirDeg) % 360
        if (diff > 180) diff = 360 - diff
        if (diff > 35) return null
        val h = km / speedKmh
        return if (h <= maxHours) (h * 60).roundToInt() else null
    }

    fun wadiLevel(rain24: Double): Int = if (rain24 < 3) 0 else if (rain24 < 8) 1 else if (rain24 < 15) 2 else 3

    fun weekSentence(tempAnomaly: Double, rainAnomaly: Double): String {
        val t = if (abs(tempAnomaly) < 1) "حرارة قريبة من المعتاد" else (if (tempAnomaly > 0) "أدفأ" else "أبرد") + " من المعتاد بـ ${abs(tempAnomaly).roundToInt()}°"
        val r = if (rainAnomaly >= 2) "وأمطار أكثر من المعتاد" else if (rainAnomaly <= -2) "وأمطار أقل من المعتاد" else "والأمطار قريبة من المعتاد"
        return "$t، $r"
    }

    fun seaState(waveM: Double) = if (waveM < 0.5) "هادئ" else if (waveM < 1.25) "خفيف الموج" else if (waveM < 2.5) "متوسط الموج" else if (waveM < 4) "مرتفع الموج" else "هائج"

    // Muzn 1.3: model blend and ranking, daily confidence, pressure, tide, records, road, appointments

    fun modelWeights(errors: List<Double?>): List<Double> {
        val known = errors.filterNotNull().filter { it.isFinite() }
        if (known.isEmpty()) return errors.map { 1.0 }
        val ws = known.map { 1 / Math.pow(maxOf(it, 0.1), 2.0) }.sorted()
        val median = ws[ws.size / 2]
        return errors.map { e -> if (e == null || !e.isFinite()) median else 1 / Math.pow(maxOf(e, 0.1), 2.0) }
    }

    fun blend(values: List<List<Double?>>, weights: List<Double>): List<Double?> {
        val n = values.maxOfOrNull { it.size } ?: return emptyList()
        return (0 until n).map { i ->
            var s = 0.0; var w = 0.0
            values.forEachIndexed { k, v ->
                val x = v.getOrNull(i)
                if (x != null && x.isFinite()) { val wk = weights.getOrElse(k) { 1.0 }; s += x * wk; w += wk }
            }
            if (w > 0) s / w else null
        }
    }

    fun meanRank(errors: List<List<Double?>>): List<Double?> {
        val n = errors.maxOfOrNull { it.size } ?: return emptyList()
        if (n == 0) return emptyList()
        val sum = DoubleArray(n); val cnt = IntArray(n)
        for (row in errors) {
            val order = row.withIndex().filter { it.value != null && it.value!!.isFinite() }.sortedBy { it.value!! }
            order.forEachIndexed { rank, item -> sum[item.index] += (rank + 1).toDouble(); cnt[item.index]++ }
        }
        return (0 until n).map { if (cnt[it] > 0) sum[it] / cnt[it] else null }
    }

    data class DayConfidence(val wet: Boolean, val share: Double, val models: Int, val tMaxLo: Double, val tMaxHi: Double, val rain: Double)

    fun dayConfidence(rain: List<List<Double?>>, tMax: List<List<Double?>>, day: Int): DayConfidence? {
        val totals = rain.mapNotNull { it.getOrNull(day) }
        val temps = tMax.mapNotNull { it.getOrNull(day) }
        if (totals.size < 3) return null
        val a = agreement(totals) ?: return null
        val lo = temps.minOrNull() ?: return null; val hi = temps.maxOrNull() ?: return null
        return DayConfidence(a.second, a.first, totals.size, lo, hi, quantile(totals, 0.5))
    }

    fun agreementAlert(prevWetShare: Double?, wetCount: Int, total: Int): String? {
        if (total < 4) return null
        val share = wetCount.toDouble() / total
        if (share < 0.7 || (prevWetShare ?: 0.0) >= 0.6) return null
        return "صار $wetCount من $total نماذج تتوقع مطراً غداً."
    }

    fun pressureChange(times: List<Double>, values: List<Double?>, from: Double, to: Double): Double? {
        fun at(t: Double): Double? {
            var bd = Double.MAX_VALUE; var bv: Double? = null
            times.forEachIndexed { i, x ->
                val v = values.getOrNull(i) ?: return@forEachIndexed
                val d = abs(x - t)
                if (d <= 2400 && d < bd) { bd = d; bv = v }
            }
            return bv
        }
        val a = at(from) ?: return null; val b = at(to) ?: return null
        return b - a
    }

    fun pressureTrendText(d: Double) = if (d <= -3) "يهبط بسرعة" else if (d <= -1) "يهبط" else if (d >= 1) "يرتفع" else "مستقر"

    fun pressureAlert(times: List<Double>, values: List<Double?>, now: Double): Alert? {
        val d = pressureChange(times, values, now, now + 3 * 3600) ?: return null
        if (d > -3) return null
        return Alert("pressure-" + (now / 86_400).toLong(), "هبوط سريع في الضغط", "ينخفض الضغط نحو ${abs(d).roundToInt()} هـ.ب خلال ٣ ساعات؛ توقّع تقلباً في الطقس.")
    }

    data class TideExtreme(val time: Double, val level: Double, val high: Boolean)

    fun tideExtremes(times: List<Double>, levels: List<Double?>): List<TideExtreme> {
        val pts = times.indices.mapNotNull { i -> levels.getOrNull(i)?.let { times[i] to it } }
        if (pts.size < 3) return emptyList()
        val out = mutableListOf<TideExtreme>()
        for (i in 1 until pts.size - 1) {
            val a = pts[i - 1].second; val b = pts[i].second; val c = pts[i + 1].second
            if (b >= a && b > c) out += TideExtreme(pts[i].first, b, true)
            else if (b <= a && b < c) out += TideExtreme(pts[i].first, b, false)
        }
        return out
    }

    data class DayRecords(val tMax: Double, val tMaxYear: Int, val tMin: Double, val tMinYear: Int, val wetYears: Int, val years: Int)

    fun dayRecords(dates: List<String>, tMax: List<Double?>, tMin: List<Double?>, precip: List<Double?>, month: Int, day: Int): DayRecords? {
        var hi = Double.NEGATIVE_INFINITY; var hiY = 0; var lo = Double.POSITIVE_INFINITY; var loY = 0; var wet = 0; var years = 0
        val suffix = "-" + month.toString().padStart(2, '0') + "-" + day.toString().padStart(2, '0')
        dates.forEachIndexed { i, d ->
            if (!d.endsWith(suffix)) return@forEachIndexed
            val y = d.take(4).toIntOrNull() ?: return@forEachIndexed
            var seen = false
            tMax.getOrNull(i)?.let { seen = true; if (it > hi) { hi = it; hiY = y } }
            tMin.getOrNull(i)?.let { seen = true; if (it < lo) { lo = it; loY = y } }
            precip.getOrNull(i)?.let { seen = true; if (it >= 1) wet++ }
            if (seen) years++
        }
        if (years < 10 || hi.isInfinite() || lo.isInfinite()) return null
        return DayRecords(hi, hiY, lo, loY, wet, years)
    }

    fun recordsSentence(r: DayRecords) =
        "في مثل هذا اليوم: أعلى حرارة ${r.tMax.roundToInt()}° عام ${r.tMaxYear}، وأدنى ${r.tMin.roundToInt()}° عام ${r.tMinYear}. أمطر في ${r.wetYears} من آخر ${r.years} عاماً."

    data class RoutePoint(val lat: Double, val lon: Double, val km: Double, val etaSec: Double)

    fun routePoints(line: List<Pair<Double, Double>>, durationSec: Double, spacingKm: Double = 100.0): List<RoutePoint> {
        if (line.size < 2) return emptyList()
        val cum = mutableListOf(0.0)
        for (i in 1 until line.size) cum += cum[i - 1] + distanceKm(line[i - 1].first, line[i - 1].second, line[i].first, line[i].second)
        val total = cum.last()
        if (total <= 1) return emptyList()
        val targets = mutableListOf<Double>()
        var d = 0.0
        while (d < total - spacingKm * 0.3) { targets += d; d += spacingKm }
        targets += total
        val out = mutableListOf<RoutePoint>()
        var seg = 1
        for (t in targets) {
            while (seg < cum.size - 1 && cum[seg] < t) seg++
            val span = cum[seg] - cum[seg - 1]
            val f = if (span > 0) minOf(1.0, maxOf(0.0, (t - cum[seg - 1]) / span)) else 0.0
            val la = line[seg - 1].first + (line[seg].first - line[seg - 1].first) * f
            val lo = line[seg - 1].second + (line[seg].second - line[seg - 1].second) * f
            out += RoutePoint(la, lo, t, durationSec * t / total)
        }
        return out
    }

    fun routeLevel(precip: Double, gust: Double, visibility: Double?, dust: Int, lightning: Int): Pair<Int, List<String>> {
        var level = 0
        val reasons = mutableListOf<String>()
        fun add(l: Int, t: String) { level = maxOf(level, l); reasons += t }
        if (precip >= 4) add(3, "مطر غزير") else if (precip >= 1) add(2, "مطر") else if (precip >= 0.2) add(1, "مطر خفيف")
        if (lightning >= 2) add(3, "رعد وبرق")
        if (gust >= 70) add(3, "رياح شديدة") else if (gust >= 50) add(2, "رياح قوية")
        if (visibility != null) { if (visibility < 1000) add(3, "ضباب كثيف") else if (visibility < 3000) add(2, "رؤية ضعيفة") }
        if (dust >= 3) add(3, "عاصفة غبار") else if (dust >= 2) add(2, "غبار مثار")
        return level to reasons
    }

    fun routeSummary(levels: List<Int>, reasons: List<List<String>>, kms: List<Double>, etaSec: List<Double>): String {
        val worst = levels.maxOrNull() ?: 0
        if (worst <= 0) return "الطريق خالٍ من التقلبات المتوقعة."
        val i = levels.indexOf(worst)
        val km = (kms.getOrElse(i) { 0.0 }).roundToInt()
        val h = etaSec.getOrElse(i) { 0.0 } / 3600
        val whenText = if (h < 0.75) "الآن تقريباً" else "بعد ${h.roundToInt()} ساعة"
        val why = reasons.getOrElse(i) { emptyList() }.joinToString(" و")
        val n = levels.count { it > 0 }
        return "أصعب نقطة عند الكيلو $km ($whenText): $why." + (if (n > 1) " وتقلبات في ${n - 1} نقطة أخرى." else "")
    }

    fun appointmentVerdict(hs: List<AlertHour>, at: Double, th: Thresholds): Pair<Int, String>? {
        val w = hs.filter { abs(it.time.toDouble() - at) <= 5400 }
        if (w.isEmpty()) return null
        val temp = w.sumOf { it.temp } / w.size
        var level = 0
        val parts = mutableListOf<String>()
        if (w.any { it.lightning >= 2 }) { level = 3; parts += "احتمال رعد وبرق" }
        val prob = w.maxOf { it.prob }; val rain = w.sumOf { it.precip }
        if (rain >= 1 || (prob >= 60 && rain >= 0.3)) { level = maxOf(level, 2); parts += "مطر محتمل (${prob.toInt()}%)" }
        else if (prob >= 40 && rain >= 0.2) { level = maxOf(level, 1); parts += "فرصة مطر خفيف" }
        val gust = w.maxOf { it.gust }
        if (gust >= th.gust) { level = maxOf(level, 2); parts += "رياح حتى ${gust.roundToInt()} كم/س" }
        if (w.any { it.dust >= 2 }) { level = maxOf(level, 2); parts += "غبار" }
        if (w.maxOf { it.feels } >= th.heat) { level = maxOf(level, 2); parts += "حر شديد" }
        val v = w.mapNotNull { it.visibility }.minOrNull()
        if (v != null && v < 1000) { level = maxOf(level, 2); parts += "ضباب" }
        val t = "${temp.roundToInt()}°"
        return if (level == 0) 0 to "طقس مناسب · $t" else level to (parts.joinToString("، ") + " · " + t)
    }

    fun appointmentChange(prev: Int?, now: Int): Int {
        if (prev == null) return if (now >= 2) 1 else 0
        if (now >= 2 && now > prev) return 1
        if (prev >= 2 && now == 0) return -1
        return 0
    }

    fun speech(place: String, temp: Double, condition: String, tMax: Double, tMin: Double, nowSentence: String, warnings: List<String>): String {
        var s = "طقس $place الآن: $condition، الحرارة ${temp.roundToInt()} درجة. العظمى اليوم ${tMax.roundToInt()} والصغرى ${tMin.roundToInt()}. $nowSentence"
        if (warnings.isNotEmpty()) s += " تنبيه: " + warnings.joinToString("، ") + "."
        return s
    }

    fun verifySentence(fcMax: Double, obsMax: Double): String {
        val d = abs(fcMax - obsMax)
        val how = if (d <= 1) "دقيق" else if (d <= 2.5) "قريب" else "اختلف"
        return "أمس: توقعنا عظمى ${fcMax.roundToInt()}° وسجّلت المحطة ${obsMax.roundToInt()}° — $how"
    }

    fun nearestFlashKm(lit: List<Pair<Int, Int>>, width: Int, height: Int, north: Double, south: Double, east: Double, west: Double, lat: Double, lon: Double): Double? {
        var best: Double? = null
        for (p in lit) {
            val la = north - (p.second + 0.5) / height * (north - south)
            val lo = west + (p.first + 0.5) / width * (east - west)
            val d = distanceKm(lat, lon, la, lo)
            if (best == null || d < best) best = d
        }
        return best
    }

    fun boundaryEdges(polys: List<List<Pair<Double, Double>>>): List<List<Pair<Double, Double>>> {
        fun key(p: Pair<Double, Double>) = "${Math.round(p.first * 10_000)},${Math.round(p.second * 10_000)}"
        val seen = HashSet<String>()
        val uniq = mutableListOf<List<Pair<Double, Double>>>()
        for (poly in polys) {
            if (poly.size < 3) continue
            if (seen.add(poly.map { key(it) }.sorted().joinToString(";"))) uniq += poly
        }
        val count = HashMap<String, Int>()
        class Edge(val k: String, val a: Pair<Double, Double>, val b: Pair<Double, Double>)
        val edges = mutableListOf<Edge>()
        for (poly in uniq) for (i in poly.indices) {
            val a = poly[i]; val b = poly[(i + 1) % poly.size]
            val ka = key(a); val kb = key(b)
            if (ka == kb) continue
            val k = if (ka < kb) "$ka|$kb" else "$kb|$ka"
            count[k] = (count[k] ?: 0) + 1
            edges += Edge(k, a, b)
        }
        return edges.filter { count[it.k] == 1 }.map { listOf(it.a, it.b) }
    }

    // Muzn 1.4: grand ensemble and the day in one sentence

    /** Share of members at or above a threshold, with every system (ECMWF, AIFS, GFS, …) counting equally however many members it has. */
    fun groupedShare(groups: List<List<Double>>, atLeast: Double): Double {
        val g = groups.filter { it.isNotEmpty() }
        return if (g.isEmpty()) 0.0 else g.sumOf { share(it, atLeast) } / g.size
    }

    /** One day across several ensemble systems: rain chances balanced per system, the temperature range from every member. */
    fun groupedOdds(precip: List<List<Double?>>, tMax: List<List<Double?>>): DayOdds? {
        val groups = precip.map { it.filterNotNull() }.filter { it.size >= 5 }
        val t = tMax.flatMap { it.filterNotNull() }
        if (groups.isEmpty() || t.size < 5) return null
        return DayOdds(groupedShare(groups, 1.0), groupedShare(groups, 10.0), quantile(t, 0.1), quantile(t, 0.5), quantile(t, 0.9), groups.sumOf { it.size })
    }

    data class SummaryHour(val hour: Int, val temp: Double, val precip: Double, val prob: Double, val gust: Double, val code: Int)

    /** "صباحاً", "ظهراً", "عصراً", "مساءً" or "ليلاً" for a local hour. */
    fun dayPart(h: Int): String = when (h) {
        in 4 until 11 -> "صباحاً"
        in 11 until 14 -> "ظهراً"
        in 14 until 17 -> "عصراً"
        in 17 until 20 -> "مساءً"
        else -> "ليلاً"
    }

    /** The rest of the day in one sentence: "صحو، والعظمى 38° عصراً، ومطر محتمل مساءً، ورياح نشطة ظهراً." */
    fun daySummary(hs: List<SummaryHour>, dust: Int = 0): String? {
        if (hs.size < 6) return null
        val hot = hs.maxByOrNull { it.temp } ?: return null
        val codes = hs.filter { it.hour in 8..18 }.map { it.code }
        fun part(f: (Int) -> Boolean) = if (codes.isEmpty()) 0.0 else codes.count(f).toDouble() / codes.size
        val sky = if (part { it >= 3 } >= 0.6) "غائم" else if (part { it >= 2 } >= 0.4) "غائم جزئياً" else "صحو"
        val sb = StringBuilder("$sky، والعظمى ${hot.temp.roundToInt()}° ${dayPart(hot.hour)}")
        hs.firstOrNull { it.precip >= 0.3 || it.prob >= 60 }?.let { w ->
            val total = hs.sumOf { it.precip }
            val kind = if (total >= 10) "مطر غزير" else if (total >= 2) "مطر" else "زخات خفيفة"
            sb.append("، و$kind${if (hs.any { it.code >= 95 }) " مع رعد" else ""} محتمل ${dayPart(w.hour)}")
        }
        hs.firstOrNull { it.gust >= 50 }?.let { sb.append("، ورياح نشطة ${dayPart(it.hour)}") }
        if (dust >= 2) sb.append("، وغبار يحدّ من الرؤية")
        return sb.append(".").toString()
    }

    // Muzn 1.5

    /** The animated sky behind «الآن»: "rain", "snow", "dust", "cloud" or "clear". */
    fun skyScene(code: Int, precip: Double, dusty: Boolean): String = when {
        code in 71..77 || code == 85 || code == 86 -> "snow"
        code in 51..67 || code in 80..82 || code in 95..99 || precip >= 0.1 -> "rain"
        dusty -> "dust"
        code in listOf(2, 3, 45, 48) -> "cloud"
        else -> "clear"
    }

    // Muzn 2.1: model consensus sentence, wadis crossed by a route, dawn dew

    /** One sentence on how far the models agree about rain in 24 hours and the spread of their highs. */
    fun consensusSummary(wetCount: Int, totalModels: Int, maxRainMm: Double, tempSpread: Double): String {
        if (totalModels <= 0) return "جاري تحليل مخرجات النماذج..."
        val pct = (wetCount.toDouble() / totalModels * 100).roundToInt()
        val rain = when {
            wetCount == 0 -> "تتفق جميع النماذج ($totalModels) على عدم هطول أمطار خلال ٢٤ ساعة"
            pct >= 75 -> "توافق مرتفع: $wetCount من $totalModels نماذج تتوقع مطراً يصل إلى ${String.format(java.util.Locale.US, "%.1f", maxRainMm)} مم"
            pct >= 40 -> "تباين بين النماذج: $wetCount من $totalModels تتوقع مطراً"
            else -> "فرص مطر محدودة: $wetCount من $totalModels فقط تتوقع هطولاً خفيفاً"
        }
        return rain + if (tempSpread >= 4) "، مع فرق ${tempSpread.roundToInt()}° بين توقعاتها للعظمى." else "، وتوقعاتها للحرارة متقاربة."
    }

    data class WadiCrossing(val name: String, val km: Double, val lat: Double, val lon: Double)

    /** Wadis that a route passes within [bufferKm] of, once each, at the closest point, ordered along the route. */
    fun routeWadiCrossings(route: List<Pair<Double, Double>>, wadis: List<Pair<String, List<Pair<Double, Double>>>>, bufferKm: Double = 1.0): List<WadiCrossing> {
        if (route.size < 2) return emptyList()
        val cum = DoubleArray(route.size)
        for (i in 1 until route.size) cum[i] = cum[i - 1] + distanceKm(route[i - 1].first, route[i - 1].second, route[i].first, route[i].second)
        val best = HashMap<String, Pair<Double, WadiCrossing>>()
        for ((name, pts) in wadis) for (i in route.indices) for (p in pts) {
            val d = distanceKm(route[i].first, route[i].second, p.first, p.second)
            if (d <= bufferKm && d < (best[name]?.first ?: Double.MAX_VALUE)) best[name] = d to WadiCrossing(name, cum[i], route[i].first, route[i].second)
        }
        return best.values.map { it.second }.sortedBy { it.km }
    }

    /** Dew on tents and gear by dawn, from the night's lowest temperature and the dew point. */
    fun dewAlert(minTemp: Double, dewPoint: Double): String {
        val spread = minTemp - dewPoint
        return if (spread <= 2) "ندى غزير متوقع قبيل الفجر على الخيام والأغراض." else if (spread <= 4) "ندى خفيف محتمل قبيل الفجر." else "ليلة جافة، لا ندى متوقع."
    }

    // Muzn 3.3: focused «الآن», smart card order, today's highlights, onboarding interests

    data class CardContext(val rainSoon: Boolean = false, val warnings: Boolean = false, val storm: Boolean = false, val lightning: Boolean = false,
                           val heat: Boolean = false, val wadiRisk: Boolean = false, val cyclones: Boolean = false, val badAir: Boolean = false)

    /** Cards always on the main page of «الآن». */
    val essentialCards = setOf("warnings", "hero", "summary", "barr", "prayer", "tools", "hourly", "rainwind", "days")
    /** Cards that only mean something while their event is happening; hidden entirely otherwise. */
    val eventCards = setOf("warnings", "storm", "lightning", "cyclones")

    private fun activeCards(c: CardContext) = buildList {
        if (c.warnings) add("warnings"); if (c.storm) add("storm"); if (c.lightning) add("lightning"); if (c.rainSoon) add("rain")
        if (c.wadiRisk) add("wadis"); if (c.cyclones) add("cyclones"); if (c.heat) add("activities"); if (c.badAir) add("air")
    }

    /** Splits the user's visible cards into the main page and «المزيد»; with [smart], active cards move up under the hero. */
    fun arrangeCards(order: List<String>, c: CardContext, smart: Boolean): Pair<List<String>, List<String>> {
        val active = activeCards(c)
        val shown = order.filter { it !in eventCards || it in active }
        var main = shown.filter { it in essentialCards || it in active }
        val more = shown.filter { it !in main }
        if (smart) {
            val boosted = active.filter { it in main && it != "warnings" }
            val rest = main.filter { it !in boosted && it != "warnings" && it != "hero" }
            main = (if ("warnings" in main) listOf("warnings") else emptyList()) + (if ("hero" in main) listOf("hero") else emptyList()) + boosted + rest
        }
        return main to more
    }

    data class HighlightHour(val hour: Int, val temp: Double, val precip: Double, val prob: Double, val gust: Double, val uv: Double)

    fun hourName(h: Int) = when { h == 0 -> "منتصف الليل"; h == 12 -> "الظهر"; h < 12 -> "$h صباحاً"; else -> "${h - 12} مساءً" }

    /** «أبرز اليوم»: up to three short lines (rain, temperatures, the one thing to watch). */
    fun highlights(hs: List<HighlightHour>, dust: Int, warning: String?): List<String> {
        if (hs.isEmpty()) return emptyList()
        val out = mutableListOf<String>()
        val w = hs.firstOrNull { it.precip >= 0.2 || it.prob >= 50 }
        if (w != null) {
            val sum = hs.sumOf { it.precip }
            out += if (sum >= 0.1) "مطر متوقع نحو ${hourName(w.hour)} (${String.format(java.util.Locale.US, "%.1f", sum)} مم)" else "فرصة مطر نحو ${hourName(w.hour)} (${w.prob.roundToInt()}٪)"
        } else out += "لا مطر متوقع"
        val tMax = hs.maxOf { it.temp }; val tMin = hs.minOf { it.temp }
        out += "العظمى ${tMax.roundToInt()}° والصغرى ${tMin.roundToInt()}°"
        val gMax = hs.maxOf { it.gust }; val uvMax = hs.maxOf { it.uv }
        when {
            !warning.isNullOrEmpty() -> out += "إنذار: $warning"
            dust >= 2 -> out += "غبار متوقع يحد من الرؤية"
            gMax >= 45 -> out += "هبات رياح تصل ${gMax.roundToInt()} كم/س"
            tMax >= 44 -> out += "حر شديد، تجنب الشمس وقت الظهر"
            uvMax >= 8 -> out += "أشعة شمس شديدة قرب الظهر"
        }
        return out
    }

    data class Interest(val key: String, val name: String, val cards: List<String>)

    /** First-run interests: the cards each one adds. Cards not covered by any interest stay as they are. */
    val interestCards = listOf(
        Interest("barr", "البر والكشتات", listOf("barr", "activities", "best", "wadis")),
        Interest("sea", "البحر", listOf("sea", "tide", "yanbuSea")),
        Interest("garden", "الحديقة والزراعة", listOf("garden")),
        Interest("solar", "الطاقة الشمسية", listOf("solar")),
        Interest("prayer", "مواقيت الصلاة", listOf("prayer", "moon")),
        Interest("road", "السفر والطرق", listOf("tools", "roadYM")),
        Interest("science", "تفاصيل الأرصاد", listOf("confidence", "odds", "weeks", "station", "facts", "models", "season")),
    )

    /** Cards to hide for the interests the user did not pick. */
    fun hiddenForInterests(picked: Set<String>): List<String> {
        val keep = interestCards.filter { it.key in picked }.flatMap { it.cards }.toSet()
        return interestCards.filter { it.key !in picked }.flatMap { it.cards }.filter { it !in keep }
    }

    // Muzn 3.4: retries, radar budget, camping and road verdicts that know about warnings and failed requests

    /** Milliseconds to wait before trying a failed request again, or null to give up. [status] 0 = no answer. */
    fun retryDelayMs(status: Int, attempt: Int): Long? = when (status) {
        0, in 500..599 -> listOf(800L, 2500L)
        429 -> listOf(4000L)
        else -> emptyList()
    }.getOrNull(attempt)

    /** How many radar frames fit in the per-minute limit. [costs]: tiles still to download per frame, newest first. The newest is always loaded. */
    fun radarFrames(costs: List<Int>, remaining: Int): Int {
        var left = remaining; var n = 0
        for (c in costs) { if (n > 0 && c > left) break; left -= c; n++ }
        return n
    }

    /** Roughly the kingdom: where a missing official warning feed matters. */
    fun inKingdom(lat: Double, lon: Double) = lat in 16.0..32.4 && lon in 34.4..55.8

    /** European air quality index in words, and the value from which the air card moves up. */
    fun airLabel(aqi: Double) = if (aqi <= 20) "جيدة" else if (aqi <= 40) "مقبولة" else if (aqi <= 60) "متوسطة" else if (aqi <= 80) "سيئة" else if (aqi <= 100) "سيئة جداً" else "بالغة السوء"
    const val badAirIndex = 100.0

    data class Verdict(val level: Int, val title: String, val why: String)

    /** «قرار البر اليوم»: the next 12 hours, official warnings, wadis and storms. level 0 fine, 1 careful, 2 no. */
    fun barrVerdict(prob: Double, gust: Double, temp: Double, dust: Int, warningLevel: Int, wadiLevel: Int, storm: Boolean): Verdict {
        val no = mutableListOf<String>(); val careful = mutableListOf<String>()
        if (warningLevel >= 2) no += "إنذار رسمي" else if (warningLevel == 1) careful += "إنذار رسمي أصفر"
        if (wadiLevel >= 2) no += "جريان أودية متوقع" else if (wadiLevel == 1) careful += "جريان أودية محتمل"
        if (storm) no += "عاصفة رعدية قريبة"
        if (prob >= 50) no += "مطر متوقع" else if (prob >= 25) careful += "فرصة مطر"
        if (gust >= 45) no += "هبات قوية" else if (gust >= 32) careful += "هبات نشطة"
        if (dust >= 3) no += "غبار كثيف" else if (dust == 2) careful += "غبار"
        if (temp >= 45) no += "حر شديد"
        val level = if (no.isNotEmpty()) 2 else if (careful.isNotEmpty()) 1 else 0
        return Verdict(level, listOf("البر مناسب اليوم", "البر بحذر وقريب", "لا تطلع للبر اليوم")[level],
            (no + careful).joinToString("، ").ifEmpty { "لا شيء يمنع خلال ١٢ ساعة" })
    }

    /** Driving verdict from the weather now at each point; null when any point is missing, so a failed request never reads as a clear road. */
    fun roadVerdict(names: List<String>, precip: List<Double?>, gust: List<Double?>, visibility: List<Double?>): Verdict? {
        var worst = 0; val notes = mutableListOf<String>()
        names.forEachIndexed { i, name ->
            val p = precip.getOrNull(i) ?: return null; val g = gust.getOrNull(i) ?: return null
            val v = visibility.getOrNull(i) ?: 99_999.0
            val level = if (p >= 2 || g >= 60 || v < 1000) 2 else if (p > 0.1 || g >= 40 || v < 4000) 1 else 0
            worst = maxOf(worst, level)
            if (level > 0) notes += name + (if (p > 0.1) " مطر" else if (g >= 40) " رياح قوية" else " رؤية منخفضة")
        }
        return Verdict(worst, listOf("الطريق صافٍ", "امشِ بحذر", "الأفضل تأجيل السفر")[worst],
            notes.joinToString(" · ").ifEmpty { "لا مطر ولا رياح قوية على ينبع والمدينة ومنتصف الطريق الآن." })
    }

    // Muzn 3.5: a sky for every hour, swiping between places, quiet hours

    /** "dawn", "day", "sunset" or "night", from whether the sun is up an hour before, now and an hour later. */
    fun skyPhase(prev: Boolean, now: Boolean, next: Boolean) = if (now) (if (!prev) "dawn" else if (!next) "sunset" else "day") else if (next) "dawn" else if (prev) "sunset" else "night"

    /** Page background (ARGB), top to bottom. [scene] as in [skyScene]; [dark] when the app shows light text. */
    fun skyColors(phase: String, scene: String, dark: Boolean): List<Long> {
        if (scene == "clear" || scene == "cloud") {
            if (phase == "dawn") return if (dark) listOf(0xFF14204A, 0xFF4A2F5E, 0xFF5C3226) else listOf(0xFFFBD9B8, 0xFFFBE8D3, 0xFFDCEFF8)
            if (phase == "sunset") return if (dark) listOf(0xFF1B1E4B, 0xFF5A2D4E, 0xFF6A3A24) else listOf(0xFFF6C9A4, 0xFFF8DCC6, 0xFFE3DDF0)
        }
        val day = phase != "night"
        return if (dark) when (scene) {
            "rain" -> if (day) listOf(0xFF0E2236, 0xFF17344E, 0xFF1F4460) else listOf(0xFF050B1A, 0xFF0B1A33, 0xFF10233F)
            "dust" -> if (day) listOf(0xFF3A2813, 0xFF4A3318, 0xFF35260F) else listOf(0xFF1A120A, 0xFF2B1D10, 0xFF1A130C)
            "snow" -> if (day) listOf(0xFF1E3A52, 0xFF264660, 0xFF223E55) else listOf(0xFF0C1626, 0xFF16263D, 0xFF1C3049)
            "cloud" -> if (day) listOf(0xFF15293D, 0xFF1D3B54, 0xFF25465F) else listOf(0xFF080D1C, 0xFF121A2E, 0xFF1A2540)
            else -> if (day) listOf(0xFF0A2B4D, 0xFF10406B, 0xFF1A4E75) else listOf(0xFF050818, 0xFF0C1636, 0xFF141B45)
        } else when (scene) {
            "rain" -> if (day) listOf(0xFFC9D6E2, 0xFFDCE5EC, 0xFFEDF1F4) else listOf(0xFFC8D1E0, 0xFFD3DAE6, 0xFFE6EAF0)
            "dust" -> if (day) listOf(0xFFE9D3AE, 0xFFF2E3C8, 0xFFF7EEDD) else listOf(0xFFE2D0B2, 0xFFE8D9C0, 0xFFF1E8D9)
            "snow" -> if (day) listOf(0xFFDCE8F2, 0xFFEAF2F8, 0xFFF7FAFC) else listOf(0xFFCBD6E6, 0xFFDDE5F0, 0xFFECF0F6)
            "cloud" -> if (day) listOf(0xFFCFDDE9, 0xFFE1EAF1, 0xFFF1F5F8) else listOf(0xFFCCD3E4, 0xFFD6DCEA, 0xFFE8EBF3)
            else -> if (day) listOf(0xFFA9D3F2, 0xFFCFE7F8, 0xFFF0F7FC) else listOf(0xFFCDD3EA, 0xFFD8DDEF, 0xFFEBEBF6)
        }
    }

    /** The place to show after a sideways swipe of [dx] dp (right is positive), or null to stay. In Arabic the next place is on the left. */
    fun swipeTarget(index: Int, count: Int, dx: Double, dy: Double): Int? {
        if (kotlin.math.abs(dx) < 70 || kotlin.math.abs(dx) <= kotlin.math.abs(dy) * 2) return null
        return (index + if (dx > 0) 1 else -1).takeIf { it in 0 until count }
    }

    /** Whether [hour] falls in the quiet hours; they may pass midnight. Equal ends mean none. */
    fun inQuiet(hour: Int, from: Int, to: Int) = if (from == to) false else if (from < to) hour in from until to else hour >= from || hour < to
}
