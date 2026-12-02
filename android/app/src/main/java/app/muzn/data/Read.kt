package app.muzn.data

import app.muzn.core.WxCore
import kotlin.math.max

/** Sentences and series built from a forecast (shared by the app, the widget and alerts). */
object Read {
    private fun slots(f: Forecast, now: Long): List<Pair<Double, Double>> {
        val end = now + 6 * 3_600_000L
        val qs = f.quarters.filter { it.time >= now - 900_000 && it.time <= end }
        val out = qs.map { (it.time - now) / 60_000.0 to it.precip * 4 }.toMutableList()
        val lastQ = qs.lastOrNull()?.time ?: now
        out += f.hours.filter { it.time > lastQ && it.time <= end }.map { (it.time - now) / 60_000.0 to it.precip }
        if (f.current.precip >= 0.1) out += 0.0 to max(f.current.precip, 0.2)
        return out
    }

    fun spell(f: Forecast, now: Long = System.currentTimeMillis()): WxCore.RainSpell? = WxCore.rainSpell(slots(f, now))

    fun now(f: Forecast, dustLevel: Int, now: Long = System.currentTimeMillis()): String {
        val next3 = f.futureHours.take(3)
        return WxCore.nowSentence(spell(f, now), next3.maxOfOrNull { it.lightning } ?: 0, next3.maxOfOrNull { it.gust } ?: f.current.gust, dustLevel, true)
    }

    /** Next two hours, 15-minute steps, mm per hour. */
    fun nextTwoHours(f: Forecast, now: Long = System.currentTimeMillis()): List<Double> {
        val q = f.quarters.filter { it.time >= now - 450_000 }.take(8).map { it.precip * 4 }
        if (q.size == 8) return q
        val h = f.hours.filter { it.time >= now - 1_800_000 }.take(2).map { it.precip }
        return List(8) { h.getOrElse(it / 4) { 0.0 } }
    }
}
