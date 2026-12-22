package app.muzn.data

import java.util.Calendar
import java.util.Locale
import java.util.TimeZone
import kotlin.math.abs
import kotlin.math.roundToInt

/** Days and hours on one clock. */
open class Clock(private val z: () -> TimeZone) {
    val zone: TimeZone get() = z()
    fun cal(t: Long): Calendar = Calendar.getInstance(zone).apply { timeInMillis = t }
    fun startOfDay(t: Long): Long = cal(t).apply { set(Calendar.HOUR_OF_DAY, 0); set(Calendar.MINUTE, 0); set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0) }.timeInMillis
    fun sameDay(a: Long, b: Long) = startOfDay(a) == startOfDay(b)
    fun dayDiff(t: Long): Int = ((startOfDay(t) - startOfDay(System.currentTimeMillis())) / 86_400_000.0).roundToInt()
    fun hourOf(t: Long) = cal(t).get(Calendar.HOUR_OF_DAY)
}

/** 3.4: the selected place's own clock, for the weather screens. */
object Time : Clock({ Store.forecast?.zone ?: TimeZone.getDefault() }) {
    val isAway: Boolean get() { val n = System.currentTimeMillis(); return zone.getOffset(n) != TimeZone.getDefault().getOffset(n) }
}

/** The phone's clock, for trips, appointments, notifications and the widget. */
object DevTime : Clock({ TimeZone.getDefault() })

open class ClockFmt(private val time: Clock) {
    fun hour(t: Long): String {
        val h = time.hourOf(t); val h12 = if (h % 12 == 0) 12 else h % 12
        return "$h12 ${if (h < 12) "ص" else "م"}"
    }

    fun clock(t: Long): String {
        val c = time.cal(t); val h = c.get(Calendar.HOUR_OF_DAY); val m = c.get(Calendar.MINUTE)
        val h12 = if (h % 12 == 0) 12 else h % 12
        return String.format(Locale.US, "%d:%02d", h12, m) + if (h < 12) " ص" else " م"
    }

    private val days = listOf("الأحد", "الإثنين", "الثلاثاء", "الأربعاء", "الخميس", "الجمعة", "السبت")

    fun weekday(t: Long): String = when (time.dayDiff(t)) {
        0 -> "اليوم"; 1 -> "غداً"; -1 -> "أمس"
        else -> days[time.cal(t).get(Calendar.DAY_OF_WEEK) - 1]
    }
}

object DevFmt : ClockFmt(DevTime)

object Fmt : ClockFmt(Time) {
    fun t(v: Double) = "${v.roundToInt()}°"

    /** Arabic, with Western digits (123) when the user chose them (1.5). */
    val ar: Locale get() = if (Store.settings.westernDigits) Locale.forLanguageTag("ar-u-nu-latn") else Locale("ar")
    private fun icu(cal: Boolean) = android.icu.util.ULocale("ar@" + (if (cal) "calendar=islamic-umalqura;" else "") + "numbers=" + (if (Store.settings.westernDigits) "latn" else "arab"))

    private fun icuFormat(p: String, hijri: Boolean) = android.icu.text.SimpleDateFormat(p, icu(hijri)).apply { timeZone = android.icu.util.TimeZone.getTimeZone(Time.zone.id) }

    /** "١٤ جمادى الآخرة ١٤٤٨ هـ" (Umm al-Qura, the official Saudi calendar). */
    fun hijri(t: Long): String = runCatching { icuFormat("d MMMM y", true).format(java.util.Date(t)) + " هـ" }.getOrDefault("")

    /** "١٥ جمادى الآخرة" for the 10-day list. */
    fun hijriShort(t: Long): String = runCatching { icuFormat("d MMMM", true).format(java.util.Date(t)) }.getOrDefault("")

    /** "الثلاثاء ٢٤ نوفمبر". */
    fun longDate(t: Long): String = runCatching { icuFormat("EEEE d MMMM", false).format(java.util.Date(t)) }.getOrDefault("")

    fun ago(t: Long): String {
        val m = ((System.currentTimeMillis() - t) / 60_000).toInt()
        if (m < 2) return "الآن"
        if (m < 60) return "قبل $m دقيقة"
        val h = m / 60
        return when (h) { 1 -> "قبل ساعة"; 2 -> "قبل ساعتين"; else -> "قبل $h ساعات" }
    }

    fun dir(deg: Double): String {
        val names = listOf("شمالية", "شمالية شرقية", "شرقية", "جنوبية شرقية", "جنوبية", "جنوبية غربية", "غربية", "شمالية غربية")
        return names[(((deg % 360 + 360 + 22.5) / 45).toInt()) % 8]
    }

    fun condition(code: Int): String = when (code) {
        0 -> "صافٍ"; 1 -> "صافٍ غالباً"; 2 -> "غائم جزئياً"; 3 -> "غائم"
        45, 48 -> "ضباب"; 51, 53, 55, 56, 57 -> "رذاذ"; 61, 80 -> "مطر خفيف"; 63, 81 -> "مطر"; 65, 82 -> "مطر غزير"
        66, 67 -> "مطر متجمد"; 71, 73, 75, 77, 85, 86 -> "ثلج"; 95 -> "عاصفة رعدية"; 96, 99 -> "عاصفة رعدية مع بَرَد"
        else -> "—"
    }

    fun dayMonth(t: Long): String = java.text.SimpleDateFormat("d MMM", ar).apply { timeZone = Time.zone }.format(t)

    /** "قبل ٣ أيام" style age for things that can be old (model run times). */
    fun agoLong(t: Long): String {
        val h = ((System.currentTimeMillis() - t) / 3_600_000).toInt()
        return if (h < 48) ago(t) else "قبل ${h / 24} يوماً"
    }

    fun mm(v: Double) = String.format(Locale.US, "%.1f مم", v)
    fun pct(v: Double) = "${v.roundToInt()}%"
    fun closeTo(a: Double, b: Double) = abs(a - b) < 0.01
}
