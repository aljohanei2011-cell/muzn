package app.muzn.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs

class Muzn20Test {
    private val P = Muzn20
    private fun near(a: List<Int>, b: List<Int>) = a.size == b.size && a.zip(b).all { abs(it.first - it.second) <= 1 }

    @Test fun prayer() {
        assertTrue(near(P.prayerTimes(2026, 12, 2, 24.7136, 46.6753, 3.0), listOf(298, 381, 703, 884, 1024, 1114)))
        assertTrue(near(P.prayerTimes(2026, 6, 21, 21.4225, 39.8262, 3.0), listOf(251, 339, 742, 942, 1146, 1236)))
        val r = P.prayerTimes(2026, 3, 1, 24.7, 46.7, 3.0, true); assertEquals(120, r[5] - r[4])
    }

    @Test fun moonAndHeat() {
        val (p, lit) = P.moon(2461043.5)
        assertTrue(abs(p - 0.5) < 0.04 && lit > 0.98); assertEquals("بدر", P.moonName(p))
        assertEquals("محاق", P.moonName(0.01)); assertEquals("هلال متزايد", P.moonName(0.1)); assertEquals("هلال متناقص", P.moonName(0.9))
        assertEquals(32.5, P.wbgt(40.0, 20.0), 0.6); assertEquals(0, P.wbgtLevel(26.0)); assertEquals(3, P.wbgtLevel(33.0))
    }

    private fun ah(h: Int, t: Double = 24.0, p: Double = 0.0, g: Double = 15.0, c: Int = 0, d: Int = 0) =
        Muzn20.ActHour(h % 24, t, 30.0, p, if (p > 0) 70.0 else 0.0, g / 2, g, c, d, h % 24 in 6 until 18)

    @Test fun activities() {
        val nice = P.activities((8 until 56).map { ah(it, t = if (it % 24 == 7) 18.0 else 24.0, g = if (it % 24 == 9) 8.0 else 15.0) }, 0.1)
        assertEquals(listOf(3, 3, 3, 3, 3), nice.map { it.level })
        assertTrue(nice[2].reason.startsWith("أفضل وقت 7 ص")); assertTrue(nice[3].reason.startsWith("أهدأ وقت 9 ص"))
        val wet = P.activities((8 until 56).map { ah(it, p = if (it == 30) 3.0 else 0.0, d = if (it == 12) 2 else 0) }, 0.9)
        assertEquals(0, wet[0].level); assertEquals("مطر متوقع خلال يومين", wet[1].reason); assertEquals(1, wet[4].level)
        assertTrue(P.activities(emptyList(), 0.0).isEmpty())
    }

    @Test fun gardenAndSolar() {
        assertTrue(P.garden(6.0, 6.0, null).startsWith("لا تسقِ"))
        assertEquals("التربة رطبة، أجّل السقي", P.garden(0.0, 6.0, 0.3))
        assertEquals("اسقِ اليوم، التبخر عالٍ (6.2 مم)", P.garden(0.0, 6.2, 0.1))
        assertEquals(8.0, P.solarKWh(listOf(0.0, 500.0, 1000.0, 500.0, -5.0), 5.0), 1e-9)
    }
}
