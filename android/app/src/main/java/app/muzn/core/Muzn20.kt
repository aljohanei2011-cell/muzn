package app.muzn.core

import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.asin
import kotlin.math.atan
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.floor
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.tan

/** Muzn 2.0: prayer times (Umm al-Qura), moon, heat stress, activities, garden and solar. Mirrors Core/Muzn20.swift. */
object Muzn20 {
    val prayerNames = listOf("الفجر", "الشروق", "الظهر", "العصر", "المغرب", "العشاء")

    private const val D2R = Math.PI / 180
    private fun fix(a: Double, b: Double) = a - b * floor(a / b)

    fun julian(y0: Int, m0: Int, d: Int): Double {
        var y = y0; var m = m0
        if (m <= 2) { y -= 1; m += 12 }
        val a = y / 100; val b = 2 - a + a / 4
        return floor(365.25 * (y + 4716)) + floor(30.6001 * (m + 1)) + d + b - 1524.5
    }

    /** Declination (°) and equation of time (hours). */
    fun sun(jd: Double): Pair<Double, Double> {
        val d = jd - 2451545.0
        val g = fix(357.529 + 0.98560028 * d, 360.0); val q = fix(280.459 + 0.98564736 * d, 360.0)
        val l = fix(q + 1.915 * sin(g * D2R) + 0.020 * sin(2 * g * D2R), 360.0); val e = 23.439 - 0.00000036 * d
        val ra = atan2(cos(e * D2R) * sin(l * D2R), cos(l * D2R)) / D2R / 15
        return asin(sin(e * D2R) * sin(l * D2R)) / D2R to q / 15 - fix(ra, 24.0)
    }

    /** Minutes after local midnight: Fajr, sunrise, Dhuhr, Asr, Maghrib, Isha. */
    fun prayerTimes(year: Int, month: Int, day: Int, lat: Double, lon: Double, tz: Double, ramadan: Boolean = false): List<Int> {
        val jd = julian(year, month, day) - lon / (15 * 24)
        fun mid(t: Double) = fix(12 - sun(jd + t).second, 24.0)
        fun angle(a: Double, t: Double, before: Boolean): Double {
            val decl = sun(jd + t).first
            val c = (-sin(a * D2R) - sin(decl * D2R) * sin(lat * D2R)) / (cos(decl * D2R) * cos(lat * D2R))
            val h = acos(c.coerceIn(-1.0, 1.0)) / D2R / 15
            return mid(t) + if (before) -h else h
        }
        fun asr(t: Double): Double {
            val decl = sun(jd + t).first
            return angle(-atan(1 / (1 + tan(abs(lat - decl) * D2R))) / D2R, t, false)
        }
        val raw = listOf(angle(18.5, 5.0 / 24, true), angle(0.833, 6.0 / 24, true), mid(12.0 / 24), asr(13.0 / 24), angle(0.833, 18.0 / 24, false))
        val m = raw.map { ((it + tz - lon / 15) * 60).roundToInt() }.toMutableList()
        m.add(m[4] + if (ramadan) 120 else 90)
        return m
    }

    /** Phase 0…1 (0 new, 0.5 full) and lit fraction 0…1. */
    fun moon(jd: Double): Pair<Double, Double> {
        val p = fix((jd - 2451550.1) / 29.530588853, 1.0)
        return p to (1 - cos(2 * Math.PI * p)) / 2
    }

    fun moonName(p: Double): String = when {
        p < 0.03 || p >= 0.97 -> "محاق"
        p < 0.22 -> "هلال متزايد"
        p < 0.28 -> "تربيع أول"
        p < 0.47 -> "أحدب متزايد"
        p < 0.53 -> "بدر"
        p < 0.72 -> "أحدب متناقص"
        p < 0.78 -> "تربيع أخير"
        else -> "هلال متناقص"
    }

    /** Shade WBGT estimate (°C) from temperature and humidity (Australian BoM approximation). */
    fun wbgt(temp: Double, rh: Double): Double {
        val e = rh / 100 * 6.105 * exp(17.27 * temp / (237.7 + temp))
        return 0.567 * temp + 0.393 * e + 3.94
    }

    fun wbgtLevel(w: Double) = if (w < 28) 0 else if (w < 30) 1 else if (w < 32) 2 else 3
    val wbgtNames = listOf("مريح", "انتبه", "مرتفع", "خطر")

    data class ActHour(val hour: Int, val temp: Double, val rh: Double, val precip: Double, val prob: Double, val wind: Double,
                       val gust: Double, val code: Int, val dust: Int, val isDay: Boolean)

    data class Activity(val key: String, val name: String, val level: Int, val reason: String)

    val levelNames = listOf("غير مناسب", "مقبول", "جيد", "ممتاز")

    fun hourText(h: Int) = "${if (h % 12 == 0) 12 else h % 12} ${if (h < 12) "ص" else "م"}"

    /** Next 48 hours from now (index 0 = this hour) and the moon's lit fraction tonight. */
    fun activities(hs: List<ActHour>, moonLit: Double): List<Activity> {
        if (hs.size < 12) return emptyList()
        val day = hs.take(24); val light = day.filter { it.isDay }; val dark = day.filter { !it.isDay }
        val out = ArrayList<Activity>()

        val lt = light.ifEmpty { day }
        val kashta = when {
            lt.any { it.prob >= 50 || it.precip >= 0.5 } -> 0 to "مطر متوقع"
            lt.maxOf { it.dust } >= 2 -> 0 to "غبار يحدّ من الرؤية"
            lt.maxOf { it.gust } >= 45 -> 0 to "رياح قوية"
            lt.maxOf { it.temp } >= 40 -> 1 to "حار، الأفضل بعد العصر"
            lt.minOf { it.temp } <= 5 -> 1 to "برد شديد، جهّز الحطب"
            lt.maxOf { it.gust } < 30 && lt.maxOf { it.temp } <= 32 -> 3 to "جو مناسب وهادئ"
            else -> 2 to "مقبول مع بعض الرياح أو الحرارة"
        }
        out += Activity("kashta", "الكشتة والبر", kashta.first, kashta.second)

        val h48 = hs.take(48)
        val wash = when {
            h48.sumOf { it.precip } >= 1 -> 0 to "مطر متوقع خلال يومين"
            h48.maxOf { it.dust } >= 2 -> 0 to "غبار متوقع خلال يومين"
            h48.maxOf { it.gust } >= 50 -> 1 to "رياح قد تثير الأتربة"
            else -> 3 to "لا مطر ولا غبار ليومين"
        }
        out += Activity("wash", "غسيل السيارة", wash.first, wash.second)

        val best = day.filter { it.precip < 0.2 && it.dust < 2 }.minByOrNull { wbgt(it.temp, it.rh) }
        out += if (best != null) {
            val w = wbgt(best.temp, best.rh)
            Activity("run", "الجري والمشي", if (w < 25) 3 else if (w < 28) 2 else if (w < 31) 1 else 0,
                "أفضل وقت ${hourText(best.hour)} · ${best.temp.roundToInt()}°")
        } else Activity("run", "الجري والمشي", 0, "مطر أو غبار طوال اليوم")

        val calm = lt.filter { it.gust < 25 && it.prob < 30 && it.dust < 2 }.minByOrNull { it.gust }
        out += if (calm != null) Activity("drone", "طيران الدرون", if (calm.gust < 15) 3 else if (calm.gust < 20) 2 else 1,
            "أهدأ وقت ${hourText(calm.hour)} · هبّات ${calm.gust.roundToInt()} كم/س")
        else Activity("drone", "طيران الدرون", 0, "رياح أو مطر أو غبار")

        val nt = dark.ifEmpty { day }
        val clear = nt.count { it.code <= 1 }.toDouble() / nt.size
        val stars = when {
            clear < 0.5 -> 0 to "سحب الليلة"
            nt.maxOf { it.dust } >= 2 -> 0 to "غبار الليلة"
            moonLit < 0.3 -> 3 to "سماء صافية والقمر خافت"
            moonLit < 0.7 -> 2 to "صافية والقمر متوسط الإضاءة"
            else -> 1 to "صافية لكن القمر ساطع"
        }
        out += Activity("stars", "رصد النجوم", stars.first, stars.second)
        return out
    }

    /** One line of watering advice from rain due in 48 hours (mm), today's evaporation (mm) and topsoil moisture (m³/m³). */
    fun garden(rain48: Double, et0: Double, soil: Double?): String {
        if (rain48 >= 5) return "لا تسقِ، المطر قادم (${rain48.roundToInt()} مم خلال يومين)"
        if (soil != null && soil >= 0.25) return "التربة رطبة، أجّل السقي"
        val e = String.format(java.util.Locale.US, "%.1f", et0)
        return when {
            et0 >= 5 -> "اسقِ اليوم، التبخر عالٍ ($e مم)"
            et0 >= 3 -> "سقي معتدل يكفي (التبخر $e مم)"
            else -> "سقي خفيف يكفي (التبخر $e مم)"
        }
    }

    /** Expected output (kWh) of a system of kWp from hourly shortwave radiation (W/m²), with 80% performance. */
    fun solarKWh(sw: List<Double>, kWp: Double) = sw.sumOf { maxOf(0.0, it) } / 1000 * kWp * 0.8
}
