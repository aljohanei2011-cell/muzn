package app.muzn.core

import kotlin.math.max
import kotlin.math.roundToInt

/** Pure display rules shared by the weather screens; same rules as Shared/WeatherUICore.swift. */
object WxCore {
    private fun t(ar: Boolean, a: String, e: String) = if (ar) a else e

    // Weather symbols

    /** One consistent line-icon set for every weather state the app shows. */
    enum class Glyph { SUN, MOON, PARTLY_DAY, PARTLY_NIGHT, CLOUD, FOG, DRIZZLE, RAIN, HEAVY_RAIN, THUNDER, HAIL, SNOW, DUST }

    /** WMO weather code (Open-Meteo) → symbol. [dusty] swaps a dry sky for the dust symbol. */
    fun glyph(code: Int, day: Boolean, dusty: Boolean = false): Glyph = when (code) {
        0 -> if (dusty) Glyph.DUST else if (day) Glyph.SUN else Glyph.MOON
        1, 2 -> if (dusty) Glyph.DUST else if (day) Glyph.PARTLY_DAY else Glyph.PARTLY_NIGHT
        3 -> Glyph.CLOUD
        45, 48 -> Glyph.FOG
        51, 53, 55, 56, 57 -> Glyph.DRIZZLE
        61, 63, 66, 80, 81 -> Glyph.RAIN
        65, 67, 82 -> Glyph.HEAVY_RAIN
        71, 73, 75, 77, 85, 86 -> Glyph.SNOW
        95 -> Glyph.THUNDER
        96, 99 -> Glyph.HAIL
        else -> Glyph.CLOUD
    }

    // Lightning by age

    /** Colour of a lightning pixel by how long ago it flashed (ARGB): bright yellow under 10 minutes,
     *  orange to 30, faded brown to 90, nothing after that. */
    fun lightningColor(ageMin: Double): Int = when {
        ageMin < 10 -> 0xFFFFE27A.toInt()
        ageMin < 30 -> 0xEBFF8A1F.toInt()
        ageMin <= 90 -> 0xBE8A6A52.toInt()
        else -> 0
    }

    /** MTG lightning frames, oldest first (alpha 0–255 per pixel, [times] in minutes) → for each frame,
     *  ARGB pixels showing every flash seen up to that frame, coloured by its age then. */
    fun lightningHistory(alphas: List<IntArray>, times: List<Double>, threshold: Int = 24): List<IntArray> {
        val n = alphas.firstOrNull()?.size ?: return emptyList()
        if (alphas.size != times.size) return emptyList()
        val last = IntArray(n) { -1 }
        return alphas.indices.map { k ->
            val a = alphas[k]
            for (i in 0 until minOf(n, a.size)) if (a[i] > threshold) last[i] = k
            IntArray(n) { i -> if (last[i] >= 0) lightningColor(times[k] - times[last[i]]) else 0 }
        }
    }

    // Rain spell

    /** [startMin] minutes from now (0 = raining now); [durationMin] null = still raining at window end. */
    data class RainSpell(val startMin: Int, val durationMin: Int?, val peakMMh: Double)

    /** First rain spell in [slots] (minutes from now to mm per hour). A slot counts as wet from 0.2 mm/h. */
    fun rainSpell(slots: List<Pair<Double, Double>>, wet: Double = 0.2): RainSpell? {
        val s = slots.sortedBy { it.first }
        val i = s.indexOfFirst { it.second >= wet && it.first >= -15 }
        if (i < 0) return null
        val start = max(0.0, s[i].first)
        var peak = s[i].second
        var end: Double? = null
        for (j in i + 1 until s.size) {
            if (s[j].second < wet) { end = s[j].first; break }
            peak = max(peak, s[j].second)
        }
        return RainSpell(start.roundToInt(), end?.let { (it - start).roundToInt() }, peak)
    }

    // "What will happen" sentence

    fun rainKind(peak: Double, ar: Boolean) =
        if (peak >= 4) t(ar, "مطر غزير", "Heavy rain") else if (peak >= 1) t(ar, "مطر", "Rain") else t(ar, "مطر خفيف", "Light rain")

    /** "خلال 35 دقيقة" / "خلال ساعة" / "خلال 3 ساعات". */
    fun within(m: Int, ar: Boolean): String {
        if (m < 55) { val v = max(5, (m + 4) / 5 * 5); return if (ar) "خلال $v دقيقة" else "within $v min" }
        val h = (m / 60.0).roundToInt()
        if (!ar) return if (h == 1) "within an hour" else "within $h hours"
        return when (h) { 1 -> "خلال ساعة"; 2 -> "خلال ساعتين"; in 3..10 -> "خلال $h ساعات"; else -> "خلال $h ساعة" }
    }

    /** "نحو 40 دقيقة" / "نحو ساعة" / "نحو ساعتين". */
    fun span(m: Int, ar: Boolean): String {
        if (m < 50) { val v = max(10, (m + 5) / 10 * 10); return if (ar) "نحو $v دقيقة" else "about $v min" }
        val h = (m / 60.0).roundToInt()
        if (!ar) return if (h == 1) "about an hour" else "about $h hours"
        return when (h) { 1 -> "نحو ساعة"; 2 -> "نحو ساعتين"; in 3..10 -> "نحو $h ساعات"; else -> "نحو $h ساعة" }
    }

    /** One sentence for the top of the weather screen.
     *  [lightning]: 0 none … 3 high over the next 3 hours; [dust]: 0 none … 3 high now. */
    fun nowSentence(spell: RainSpell?, lightning: Int, gustKmh: Double, dust: Int, ar: Boolean): String {
        val parts = mutableListOf<String>()
        if (spell != null) {
            val kind = rainKind(spell.peakMMh, ar)
            var p: String
            if (spell.startMin <= 5) {
                p = if (ar) "$kind الآن" else "$kind now"
                spell.durationMin?.let { d -> p += if (ar) "، ويتوقف بعد ${span(d, true)}" else ", easing in ${span(d, false)}" }
            } else {
                p = "$kind ${within(spell.startMin, ar)}"
                spell.durationMin?.let { d -> p += if (ar) "، ويستمر ${span(d, true)}" else ", lasting ${span(d, false)}" }
            }
            if (lightning >= 2) p += t(ar, " مع احتمال برق", " with possible lightning")
            parts += p
        } else {
            parts += t(ar, "لا مطر متوقع خلال الساعات الست القادمة", "No rain expected in the next six hours")
            if (lightning >= 2) parts += t(ar, "مع احتمال برق قريب", "though lightning is possible nearby")
        }
        if (gustKmh >= 50) parts += if (ar) "هبّات رياح حتى ${gustKmh.roundToInt()} كم/س" else "gusts up to ${gustKmh.roundToInt()} km/h"
        if (dust >= 3) parts += t(ar, "وعاصفة غبار", "and a dust storm")
        else if (dust >= 2) parts += t(ar, "وغبار مثار", "and blowing dust")
        return parts.joinToString(t(ar, "، ", ", ")) + "."
    }

    // Best window to go out

    /** One forecast hour, reduced to what decides whether it is pleasant to be outside. */
    data class OutingHour(val time: Long /* ms */, val day: Int, val feels: Double, val wind: Double, val gust: Double,
                          val prob: Double, val precip: Double, val lightning: Int, val dust: Int)

    /** 0–10: how pleasant the hour is outdoors (rain, lightning, heat or cold, wind, dust). */
    fun outingScore(h: OutingHour): Double {
        var s = 10.0
        if (h.precip >= 0.1) s -= minOf(6.0, 2 + h.precip * 2)
        s -= minOf(3.0, h.prob / 25)
        if (h.lightning >= 2) s -= 4 else if (h.lightning == 1) s -= 1
        if (h.feels < 18) s -= minOf(6.0, (18 - h.feels) / 2.5)
        if (h.feels > 30) s -= minOf(6.0, (h.feels - 30) / 1.5)
        if (h.wind > 20) s -= minOf(4.0, (h.wind - 20) / 5)
        if (h.gust > 45) s -= 1
        s -= listOf(0, 1, 3, 6)[h.dust.coerceIn(0, 3)]
        return s.coerceIn(0.0, 10.0)
    }

    data class OutingWindow(val start: Int, val end: Int, val score: Double)

    /** Best run of 2–4 consecutive hours on one day; null when no run is at least [floor] on average
     *  (and no hour in it is far below that). Longer runs win small ties. */
    fun bestWindow(hs: List<OutingHour>, minLen: Int = 2, maxLen: Int = 4, floor: Double = 5.0): OutingWindow? {
        val scores = hs.map { outingScore(it) }
        var bestValue = Double.NEGATIVE_INFINITY; var best: OutingWindow? = null
        for (i in hs.indices) {
            for (len in minLen..maxLen) {
                if (i + len > hs.size) continue
                val r = i until i + len
                if (!r.drop(1).all { hs[it].day == hs[i].day && kotlin.math.abs(hs[it].time - hs[it - 1].time - 3_600_000) < 60_000 }) break
                val avg = r.sumOf { scores[it] } / len
                if (avg < floor || !r.all { scores[it] >= floor - 1 }) continue
                val value = avg + 0.15 * (len - minLen)
                if (value > bestValue + 1e-9) { bestValue = value; best = OutingWindow(i, i + len - 1, avg) }
            }
        }
        return best
    }

    /** Label and level (2 excellent, 1 good, 0 fair) for a window score. */
    fun windowLabel(score: Double, ar: Boolean): Pair<String, Int> =
        if (score >= 8) t(ar, "ممتازة", "Excellent") to 2 else if (score >= 6.5) t(ar, "جيدة", "Good") to 1 else t(ar, "مقبولة", "Fair") to 0

    /** The four reasons shown under a window: temperature, wind, dust, rain. */
    fun windowReasons(hs: List<OutingHour>, ar: Boolean): List<Pair<String, String>> {
        if (hs.isEmpty()) return emptyList()
        val feels = hs.sumOf { it.feels } / hs.size
        val wind = hs.maxOf { it.wind }; val dust = hs.maxOf { it.dust }
        val mm = hs.sumOf { it.precip }; val prob = hs.maxOf { it.prob }
        val tWord = if (feels < 18) t(ar, "باردة", "cool") else if (feels > 32) t(ar, "حارة", "hot") else t(ar, "معتدلة", "mild")
        val wWord = if (wind < 15) t(ar, "خفيفة", "light") else if (wind < 30) t(ar, "معتدلة", "moderate") else t(ar, "قوية", "strong")
        val dWords = if (ar) listOf("لا يوجد", "خفيف", "مثار", "عاصفة") else listOf("None", "Light", "Blowing", "Storm")
        val rain = if (mm >= 0.1) String.format(java.util.Locale.US, "%.1f", mm) + t(ar, " ملم", " mm")
            else if (prob >= 20) (if (ar) "احتمال ${prob.toInt()}%" else "${prob.toInt()}% chance") else t(ar, "غير متوقع", "Not expected")
        return listOf(
            t(ar, "الحرارة", "Temperature") to "${feels.roundToInt()}° $tWord",
            t(ar, "الرياح", "Wind") to (if (ar) "${wind.roundToInt()} كم/س " else "${wind.roundToInt()} km/h ") + wWord,
            t(ar, "الغبار", "Dust") to dWords[dust.coerceIn(0, 3)],
            t(ar, "المطر", "Rain") to rain,
        )
    }

    // Models: spread, revisions, accuracy

    /** Per hour across models: lowest, median and highest value (models may have fewer hours). */
    fun spread(series: List<List<Double>>): List<Triple<Double, Double, Double>> {
        val n = series.maxOfOrNull { it.size } ?: 0
        return (0 until n).mapNotNull { i ->
            val v = series.mapNotNull { it.getOrNull(i) }.sorted()
            if (v.isEmpty()) null else {
                val m = if (v.size % 2 == 1) v[v.size / 2] else (v[v.size / 2 - 1] + v[v.size / 2]) / 2
                Triple(v.first(), m, v.last())
            }
        }
    }

    enum class Trend { RISING, FALLING, STEADY }

    /** Oldest first. Steady unless the newest differs from the oldest by [minDelta] (and, when [relative],
     *  by a quarter of the larger value too — right for rain, not for temperature). */
    fun trend(v: List<Double>, minDelta: Double, relative: Boolean = true): Trend {
        if (v.size < 2) return Trend.STEADY
        val f = v.first(); val l = v.last(); val d = l - f
        val need = if (relative) maxOf(minDelta, 0.25 * maxOf(kotlin.math.abs(f), kotlin.math.abs(l))) else minDelta
        return if (kotlin.math.abs(d) < need) Trend.STEADY else if (d > 0) Trend.RISING else Trend.FALLING
    }

    /** "Why did the forecast change": the next 24 h as forecast 3, 2, 1 and 0 days ago (oldest first). */
    fun revisionSentence(rain: List<Double>, tmax: List<Double>, ar: Boolean): String {
        if ((rain.maxOrNull() ?: 0.0) >= 0.5) return when (trend(rain, 1.0)) {
            Trend.FALLING -> t(ar, "التوقع يتراجع منذ ثلاثة أيام: ثقة أقل في المطر.", "The forecast has been dropping for three days: less confidence in rain.")
            Trend.RISING -> t(ar, "التوقع يزداد منذ ثلاثة أيام: المطر أرجح.", "The forecast has been rising for three days: rain is more likely.")
            Trend.STEADY -> t(ar, "التوقع ثابت منذ ثلاثة أيام: ثقة أعلى.", "The forecast has held for three days: more confidence.")
        }
        return when (trend(tmax, 1.5, relative = false)) {
            Trend.RISING -> t(ar, "توقع الحرارة يرتفع منذ ثلاثة أيام.", "The temperature forecast has been rising for three days.")
            Trend.FALLING -> t(ar, "توقع الحرارة ينخفض منذ ثلاثة أيام.", "The temperature forecast has been falling for three days.")
            Trend.STEADY -> t(ar, "التوقع ثابت منذ ثلاثة أيام: ثقة أعلى.", "The forecast has held for three days: more confidence.")
        }
    }

    /** Mean absolute error where both exist; null with fewer than [minPairs] pairs. */
    fun meanAbsError(forecast: List<Double?>, truth: List<Double?>, minPairs: Int = 48): Pair<Double, Int>? {
        var sum = 0.0; var n = 0
        for (i in 0 until minOf(forecast.size, truth.size)) { val f = forecast[i]; val o = truth[i]; if (f != null && o != null) { sum += kotlin.math.abs(f - o); n++ } }
        return if (n >= minPairs) sum / n to n else null
    }

}
