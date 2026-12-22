package app.muzn.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.TimeZone

/** Mirrors muzn/Tests/main.swift so both platforms give the same answers. */
class MuznCoreTest {
    private val M = MuznCore

    @Test fun shared() {
        assertEquals(WxCore.Glyph.SUN, WxCore.glyph(0, true)); assertEquals(WxCore.Glyph.THUNDER, WxCore.glyph(95, true))
        assertEquals(WxCore.RainSpell(30, 45, 6.0), WxCore.rainSpell(listOf(0.0 to 0.0, 15.0 to 0.0, 30.0 to 0.5, 45.0 to 6.0, 60.0 to 3.0, 75.0 to 0.1, 90.0 to 0.0)))
        assertEquals("مطر غزير خلال 35 دقيقة، ويستمر نحو ساعة مع احتمال برق.", WxCore.nowSentence(WxCore.RainSpell(33, 60, 6.0), 2, 20.0, 0, true))
    }

    @Test fun levels() {
        assertEquals(3, M.lightningLevel(95, 2000.0, 0.0, 0.0)); assertEquals(1, M.lightningLevel(3, 900.0, 30.0, 0.0))
        assertEquals(0, M.dustLevel(250.0)); assertEquals(2, M.dustLevel(900.0)); assertEquals(3, M.dustLevel(2500.0))
    }

    @Test fun normals() {
        assertEquals(289, M.dayOfYear(10, 16)); assertEquals(341, M.dayOfYear(12, 7)); assertEquals(59, M.dayOfYear(2, 29))
        val dates = ArrayList<String>(); val hi = ArrayList<Double?>(); val lo = ArrayList<Double?>(); val pr = ArrayList<Double?>()
        for (y in 2000..2005) {
            dates += "$y-11-19"; hi += 30.0; lo += 15.0; pr += if (y % 3 == 0) 2.0 else 0.0
            dates += "$y-11-30"; hi += 40.0; lo += 25.0; pr += 5.0
        }
        val n = M.normal(dates, hi, lo, pr, 11, 19)!!
        assertEquals(30.0, n.tMax, 1e-9); assertEquals(15.0, n.tMin, 1e-9); assertEquals(6, n.years); assertEquals(1.0 / 3, n.rainChance, 1e-9)
        assertNull(M.normal(dates.take(4), hi, lo, pr, 11, 19))
        val table = M.normalsTable(dates, hi, lo, pr)
        assertEquals(365, table.size); assertEquals(n, table[322]); assertNull(table[0])
        assertEquals("أحرّ من المعتاد لهذا اليوم بـ 4°", M.normalSentence(27.6, 24.0))
        assertEquals("قريبة من المعتاد لهذا اليوم", M.normalSentence(24.5, 24.0))
        assertEquals("أبرد من المعتاد لهذا اليوم بـ 4°", M.normalSentence(20.0, 24.0))
        assertEquals("أبرد من أمس بـ 3°", M.yesterdaySentence(21.0, 24.0))
    }

    @Test fun ensembles() {
        assertEquals(3.0, M.quantile(listOf(1.0, 2.0, 3.0, 4.0, 5.0), 0.5), 1e-9); assertEquals(1.3, M.quantile(listOf(1.0, 2.0, 3.0, 4.0), 0.1), 1e-9)
        val o = M.odds(listOf(0.0, 0.0, 2.0, 12.0, 0.5, null), listOf(30.0, 31.0, 32.0, 33.0, 34.0, null))!!
        assertEquals(0.4, o.rain, 1e-9); assertEquals(0.2, o.heavy, 1e-9); assertEquals(30.4, o.tLo, 1e-9); assertEquals(32.0, o.tMid, 1e-9)
        assertEquals(33.6, o.tHi, 1e-9); assertEquals(5, o.members)
        assertEquals(35, M.percent(0.37)); assertEquals(40, M.percent(0.38))
    }

    @Test fun seasons() {
        val s = M.season(11, 19)
        assertEquals("الوسم", s.season.name); assertEquals(35, s.dayIndex); assertEquals("المربعانية", s.next.name); assertEquals(18, s.daysToNext)
        val j = M.season(1, 1)
        assertEquals("المربعانية", j.season.name); assertEquals(26, j.dayIndex); assertEquals(14, j.daysToNext)
        assertEquals("سهيل", M.season(8, 24).season.name); assertEquals(1, M.season(8, 24).dayIndex)
        assertEquals(365, M.seasons.sumOf { it.days })
    }

    @Test fun stations() {
        val st = listOf(MuznCore.Station("OERK", "الرياض", 24.945, 46.702), MuznCore.Station("OEJN", "جدة", 21.685, 39.166))
        val n = M.nearest(st, 24.71, 46.67)!!
        assertEquals("OERK", n.first.id); assertTrue(n.second > 25 && n.second < 28)
        assertNull(M.nearest(st, 24.71, 46.67, maxKm = 20.0))
        assertEquals(21.53, M.humidity(22.0, -1.0), 0.01)
    }

    @Test fun heat() {
        assertEquals(25.0, M.heatIndex(25.0, 50.0), 0.0); assertEquals(45.05, M.heatIndex(35.0, 60.0), 0.01); assertEquals(39.38, M.heatIndex(40.0, 20.0), 0.01)
        assertEquals(3, M.heatLevel(45.0)); assertEquals(1, M.heatLevel(29.0)); assertEquals("حذر شديد", M.heatText(2))
    }

    @Test fun alerts() {
        val tz = TimeZone.getTimeZone("GMT+03:00")
        val t0 = 1_795_104_000L
        fun ah(h: Int, temp: Double = 24.0, gust: Double = 20.0, precip: Double = 0.0, prob: Double = 0.0, lightning: Int = 0) =
            MuznCore.AlertHour(t0 + h * 3600L, temp, temp, gust, precip, prob, lightning, 0, null)
        val al = M.alerts(listOf(ah(1, prob = 10.0), ah(2, precip = 1.2, prob = 70.0, lightning = 2), ah(3, gust = 55.0), ah(13, temp = 1.0)), t0, MuznCore.Thresholds(), tz = tz)
        assertEquals(listOf("rain-2026-11-19", "lightning-2026-11-19", "wind-2026-11-19"), al.map { it.key })
        assertEquals("يُتوقع مطر قرابة 9 م بنسبة 70%.", al[0].body); assertEquals("هبّات حتى 55 كم/س قرابة 10 م.", al[2].body)
    }

    @Test fun brief() {
        assertEquals("العظمى 29° والصغرى 17°، أحرّ من المعتاد، ومطر محتمل (70%).", M.brief(29.4, 17.0, 70.0, 3.0, 30.0, 0, 25.0))
        assertEquals("العظمى 20° والصغرى 10°، وغبار مثار، ورياح نشطة حتى 50 كم/س.", M.brief(20.0, 10.0, 0.0, 0.0, 50.0, 2, null))
    }

    @Test fun agreement() {
        val a1 = M.agreement(listOf(0.0, 0.6, 1.0, 2.0, 0.1))!!; val a2 = M.agreement(listOf(0.0, 0.0, 0.0, 1.0))!!
        assertTrue(a1.second); assertEquals(0.6, a1.first, 1e-9); assertTrue(!a2.second); assertEquals(0.75, a2.first, 1e-9)
        assertEquals("عالية", M.confidenceText(0.85))
    }

    @Test fun v12() {
        assertEquals(42.4705, M.saturationVapourPressure(303.15), 0.001)
        assertEquals(28.276, M.utciPolynomial(30.0, 30.0, 2.0, 42.4705 * 0.3 / 10), 0.01)
        assertEquals(45.365, M.utci(40.0, 15.0, 5.4, 65.0), 0.01)
        assertEquals(3, M.utciLevel(45.4)); assertEquals(0, M.utciLevel(20.0)); assertEquals("إجهاد حراري قوي", M.utciText(2))
        val mrt = M.meanRadiantTemperature(40.0, 900.0, 100.0, 1000.0, 60.0)
        assertTrue(mrt > 68 && mrt < 75); assertEquals(20.0, M.meanRadiantTemperature(20.0, 0.0, 0.0, 0.0, -10.0), 1e-9)
        val noon = M.sunElevation(1_795_082_400.0, 24.71, 46.67); assertTrue(noon > 40 && noon < 46)
        assertEquals(1, M.warningLevel("الإنذار أصفر, أمطار خفيفة", "Moderate")); assertEquals(2, M.warningLevel("", "Severe")); assertEquals(3, M.warningLevel("الإنذار أحمر", ""))
        val poly = M.capPolygon("24,46 24,47 25,47 25,46")
        assertEquals(4, poly.size); assertTrue(M.inside(24.5, 46.5, poly)); assertTrue(!M.inside(25.5, 46.5, poly))
        assertEquals(61, M.stormArrival(24.71, 46.17, 90.0, 50.0, 24.71, 46.67)); assertNull(M.stormArrival(24.71, 46.17, 270.0, 50.0, 24.71, 46.67))
        assertEquals(0, M.wadiLevel(2.0)); assertEquals(2, M.wadiLevel(10.0))
        assertEquals("أدفأ من المعتاد بـ 2°، وأمطار أقل من المعتاد", M.weekSentence(2.2, -3.0))
        assertEquals("متوسط الموج", M.seaState(1.8))
    }

    @Test fun v13() {
        val wts = M.modelWeights(listOf(1.0, 2.0, null))
        assertEquals(1.0, wts[0], 1e-9); assertEquals(0.25, wts[1], 1e-9); assertEquals(1.0, wts[2], 1e-9)
        val bl = M.blend(listOf(listOf(10.0, null, 20.0), listOf(20.0, 30.0, null)), listOf(3.0, 1.0))
        assertEquals(12.5, bl[0]!!, 1e-9); assertEquals(30.0, bl[1]!!, 1e-9); assertEquals(20.0, bl[2]!!, 1e-9)
        val mr = M.meanRank(listOf(listOf(1.0, 2.0, 3.0), listOf(3.0, 2.0, null), listOf(null, 1.0, 2.0)))
        assertEquals(1.5, mr[0]!!, 1e-9); assertEquals(4.0 / 3, mr[1]!!, 1e-9); assertEquals(2.5, mr[2]!!, 1e-9)
        val dc = M.dayConfidence(listOf(listOf(0.0, 5.0), listOf(0.0, 3.0), listOf(0.2, 4.0), listOf(null, 0.1)), listOf(listOf(40.0, 41.0), listOf(42.0, 43.0), listOf(null, 44.0)), 1)!!
        assertTrue(dc.wet); assertEquals(0.75, dc.share, 1e-9); assertEquals(4, dc.models); assertEquals(41.0, dc.tMaxLo, 0.0); assertEquals(44.0, dc.tMaxHi, 0.0)
        assertNull(M.dayConfidence(listOf(listOf(1.0), listOf(1.0)), listOf(listOf(1.0)), 0))
        assertEquals("صار 8 من 10 نماذج تتوقع مطراً غداً.", M.agreementAlert(0.2, 8, 10)); assertNull(M.agreementAlert(0.8, 9, 10)); assertNull(M.agreementAlert(null, 3, 10))
        val pt = listOf(0.0, 3600.0, 7200.0, 10800.0, 14400.0)
        assertEquals(-4.0, M.pressureChange(pt, listOf(1012.0, 1011.0, 1010.0, 1008.0, 1005.0), 0.0, 10800.0)!!, 1e-9)
        assertTrue(M.pressureAlert(pt, listOf(1012.0, 1011.0, 1010.0, 1008.0, 1005.0), 0.0) != null)
        assertNull(M.pressureAlert(pt, listOf(1012.0, 1012.0, 1011.5, 1011.0, 1011.0), 0.0))
        assertEquals("يهبط بسرعة", M.pressureTrendText(-4.0)); assertEquals("مستقر", M.pressureTrendText(0.2)); assertEquals("يرتفع", M.pressureTrendText(2.0))
        val tides = M.tideExtremes(listOf(0.0, 1.0, 2.0, 3.0, 4.0, 5.0, 6.0), listOf(0.1, 0.3, 0.5, 0.4, 0.2, 0.3, null))
        assertEquals(2, tides.size); assertTrue(tides[0].high); assertEquals(0.5, tides[0].level, 0.0); assertTrue(!tides[1].high); assertEquals(0.2, tides[1].level, 0.0)
        val dates = (2000..2024).map { "$it-11-22" }
        val rec = M.dayRecords(dates, dates.map { if (it.startsWith("2010")) 38.0 else 30.0 }, dates.map { if (it.startsWith("2003")) 2.0 else 10.0 },
            (2000..2024).map { if (it % 8 == 0) 3.0 else 0.0 }, 11, 22)!!
        assertEquals(38.0, rec.tMax, 0.0); assertEquals(2010, rec.tMaxYear); assertEquals(2.0, rec.tMin, 0.0); assertEquals(2003, rec.tMinYear); assertEquals(4, rec.wetYears); assertEquals(25, rec.years)
        assertNull(M.dayRecords(listOf("2020-11-22"), listOf(30.0), listOf(10.0), listOf(0.0), 11, 22))
        val rp = M.routePoints(listOf(0.0 to 0.0, 1.0 to 0.0), 3600.0, 50.0)
        assertEquals(3, rp.size); assertEquals(0.0, rp[0].km, 0.0); assertEquals(111.19, rp[2].km, 0.1); assertEquals(3600.0, rp[2].etaSec, 1e-9); assertEquals(0.45, rp[1].lat, 0.01)
        assertEquals(3, M.routeLevel(5.0, 20.0, null, 0, 0).first)
        assertEquals(listOf("رياح قوية", "رؤية ضعيفة"), M.routeLevel(0.0, 55.0, 2000.0, 0, 0).second)
        assertEquals(0, M.routeLevel(0.0, 10.0, 9000.0, 0, 0).first)
        assertEquals("أصعب نقطة عند الكيلو 200 (بعد 2 ساعة): رياح شديدة. وتقلبات في 2 نقطة أخرى.",
            M.routeSummary(listOf(0, 2, 3, 1), listOf(emptyList(), listOf("مطر"), listOf("رياح شديدة"), emptyList()), listOf(0.0, 100.0, 200.0, 300.0), listOf(0.0, 3600.0, 7200.0, 10800.0)))
        assertEquals("الطريق خالٍ من التقلبات المتوقعة.", M.routeSummary(listOf(0, 0), listOf(emptyList(), emptyList()), listOf(0.0, 1.0), listOf(0.0, 1.0)))
        val t0 = 1_795_104_000L
        fun apH(h: Long, precip: Double = 0.0, prob: Double = 0.0) = MuznCore.AlertHour(t0 + h * 3600, 30.0, 30.0, 10.0, precip, prob, 0, 0, null)
        val av1 = M.appointmentVerdict(listOf(apH(4), apH(5), apH(6)), (t0 + 5 * 3600).toDouble(), MuznCore.Thresholds())!!
        val av2 = M.appointmentVerdict(listOf(apH(4), apH(5, 2.0, 80.0), apH(6)), (t0 + 5 * 3600).toDouble(), MuznCore.Thresholds())!!
        assertEquals(0, av1.first); assertEquals("طقس مناسب · 30°", av1.second); assertEquals(2, av2.first); assertEquals("مطر محتمل (80%) · 30°", av2.second)
        assertNull(M.appointmentVerdict(listOf(apH(40)), t0.toDouble(), MuznCore.Thresholds()))
        assertEquals(1, M.appointmentChange(0, 2)); assertEquals(-1, M.appointmentChange(2, 0)); assertEquals(0, M.appointmentChange(2, 2)); assertEquals(1, M.appointmentChange(null, 3)); assertEquals(0, M.appointmentChange(null, 1))
        assertEquals("أمس: توقعنا عظمى 43° وسجّلت المحطة 41° — قريب", M.verifySentence(43.2, 41.0))
        assertEquals("طقس الرياض الآن: صافٍ، الحرارة 30 درجة. العظمى اليوم 35 والصغرى 20. لا مطر. تنبيه: أمطار.", M.speech("الرياض", 30.2, "صافٍ", 35.0, 20.0, "لا مطر.", listOf("أمطار")))
        val nf = M.nearestFlashKm(listOf(0 to 0, 5 to 5), 10, 10, 25.0, 24.0, 47.0, 46.0, 24.5, 46.5)!!
        assertTrue(nf > 0 && nf < 10)
        val sq1 = listOf(0.0 to 0.0, 0.0 to 1.0, 1.0 to 1.0, 1.0 to 0.0, 0.0 to 0.0); val sq2 = listOf(0.0 to 1.0, 0.0 to 2.0, 1.0 to 2.0, 1.0 to 1.0, 0.0 to 1.0)
        assertEquals(6, M.boundaryEdges(listOf(sq1, sq2)).size); assertEquals(4, M.boundaryEdges(listOf(sq1, sq1)).size); assertEquals(4, M.boundaryEdges(listOf(sq1)).size)
    }

    @Test fun muzn14() {
        val go = M.groupedOdds(listOf(listOf(0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 2.0), listOf(2.0, 2.0, 2.0, 2.0, 2.0)), listOf(listOf(30.0, 31.0), listOf(32.0, 33.0, 34.0, null)))!!
        assertEquals(0.55, go.rain, 1e-9); assertEquals(0.0, go.heavy, 1e-9); assertEquals(15, go.members); assertEquals(32.0, go.tMid, 1e-9)
        assertNull(M.groupedOdds(listOf(listOf(1.0, 2.0)), listOf(listOf(30.0, 31.0, 32.0, 33.0, 34.0))))
        fun sh(h: Int, t: Double, precip: Double = 0.0, gust: Double = 20.0, code: Int = 0) = MuznCore.SummaryHour(h, t, precip, 0.0, gust, code)
        val clear = (6..23).map { sh(it, if (it == 15) 37.6 else 30.0) }
        assertEquals("صحو، والعظمى 38° عصراً.", M.daySummary(clear))
        val busy = (6..23).map { sh(it, if (it == 15) 37.6 else 30.0, if (it == 18) 3.0 else 0.0, if (it == 12) 55.0 else 20.0, if (it == 18) 95 else 0) }
        assertEquals("صحو، والعظمى 38° عصراً، ومطر مع رعد محتمل مساءً، ورياح نشطة ظهراً، وغبار يحدّ من الرؤية.", M.daySummary(busy, 2))
        assertNull(M.daySummary(clear.take(3))); assertEquals("ليلاً", M.dayPart(2)); assertEquals("صباحاً", M.dayPart(9))
    }

    @Test fun muzn15() {
        assertEquals("rain", M.skyScene(61, 0.0, true)); assertEquals("rain", M.skyScene(0, 0.2, false))
        assertEquals("snow", M.skyScene(73, 1.0, false)); assertEquals("dust", M.skyScene(1, 0.0, true))
        assertEquals("cloud", M.skyScene(3, 0.0, false)); assertEquals("clear", M.skyScene(0, 0.0, false))
    }

    @Test fun muzn21() {
        assertEquals("تتفق جميع النماذج (12) على عدم هطول أمطار خلال ٢٤ ساعة، وتوقعاتها للحرارة متقاربة.", M.consensusSummary(0, 12, 0.0, 2.0))
        assertEquals("توافق مرتفع: 9 من 12 نماذج تتوقع مطراً يصل إلى 4.0 مم، مع فرق 5° بين توقعاتها للعظمى.", M.consensusSummary(9, 12, 4.04, 5.0))
        val road = listOf(24.0 to 46.0, 24.0 to 46.1, 24.0 to 46.2)
        val xs = M.routeWadiCrossings(road, listOf("وادي حنيفة" to listOf(24.005 to 46.1, 24.2 to 46.1), "وادي بعيد" to listOf(25.0 to 47.0), "وادي نمار" to listOf(24.001 to 46.0)))
        assertEquals(listOf("وادي نمار", "وادي حنيفة"), xs.map { it.name }); assertEquals(M.distanceKm(24.0, 46.0, 24.0, 46.1), xs[1].km, 1e-9)
        assertTrue(M.routeWadiCrossings(listOf(24.0 to 46.0), listOf("x" to listOf(24.0 to 46.0))).isEmpty())
        assertTrue(M.dewAlert(10.0, 9.0).startsWith("ندى غزير")); assertEquals("ليلة جافة، لا ندى متوقع.", M.dewAlert(10.0, 0.0))
    }

    @Test fun muzn33() {
        val order = listOf("warnings", "hero", "summary", "storm", "rain", "hourly", "wadis", "days", "garden", "activities")
        val calm = M.arrangeCards(order, MuznCore.CardContext(), true)
        assertEquals(listOf("hero", "summary", "hourly", "days"), calm.first); assertEquals(listOf("rain", "wadis", "garden", "activities"), calm.second)
        val wet = M.arrangeCards(order, MuznCore.CardContext(rainSoon = true, warnings = true, storm = true, heat = true), true)
        assertEquals(listOf("warnings", "hero", "storm", "rain", "activities", "summary", "hourly", "days"), wet.first)
        val hl = M.highlights(listOf(MuznCore.HighlightHour(9, 20.0, 0.0, 10.0, 20.0, 3.0), MuznCore.HighlightHour(15, 28.4, 1.2, 70.0, 50.0, 9.0)), 0, null)
        assertEquals(listOf("مطر متوقع نحو 3 مساءً (1.2 مم)", "العظمى 28° والصغرى 20°", "هبات رياح تصل 50 كم/س"), hl)
        assertTrue(M.hiddenForInterests(M.interestCards.map { it.key }.toSet()).isEmpty())
        assertEquals(setOf("sea", "tide", "yanbuSea", "garden", "solar", "tools", "roadYM", "confidence", "odds", "weeks", "station", "facts", "models", "season"), M.hiddenForInterests(setOf("barr", "prayer")).toSet())
    }

    @Test fun muzn34() {
        assertEquals(800L, M.retryDelayMs(503, 0)); assertEquals(null, M.retryDelayMs(0, 2)); assertEquals(null, M.retryDelayMs(404, 0)); assertEquals(null, M.retryDelayMs(429, 1))
        assertEquals(5, M.radarFrames(List(12) { 16 }, 90)); assertEquals(12, M.radarFrames(List(12) { 0 }, 0)); assertEquals(1, M.radarFrames(listOf(16, 16), 0))
        assertTrue(M.inKingdom(24.7, 46.7)); assertTrue(!M.inKingdom(41.0, 29.0))
        assertEquals(MuznCore.Verdict(2, "لا تطلع للبر اليوم", "إنذار رسمي، جريان أودية محتمل"), M.barrVerdict(0.0, 10.0, 25.0, 0, 3, 1, false))
        assertEquals(0, M.barrVerdict(0.0, 10.0, 25.0, 0, 0, 0, false).level)
        val n = listOf("ينبع", "منتصف الطريق", "المدينة")
        assertEquals(null, M.roadVerdict(n, listOf(0.0, 0.0, null), listOf(1.0, 1.0, 1.0), emptyList()))
        assertEquals("منتصف الطريق مطر · المدينة رياح قوية", M.roadVerdict(n, listOf(0.0, 3.0, 0.0), listOf(10.0, 10.0, 45.0), listOf(null, 9000.0, 9000.0))!!.why)
    }

    @Test fun muzn35() {
        assertEquals(listOf("day", "sunset", "dawn", "night"), listOf(M.skyPhase(true, true, true), M.skyPhase(true, true, false), M.skyPhase(false, false, true), M.skyPhase(false, false, false)))
        assertEquals(3, M.skyColors("day", "clear", true).size); assertTrue(M.skyColors("day", "rain", true) != M.skyColors("night", "rain", true))
        assertEquals(1, M.swipeTarget(0, 3, 90.0, 5.0)); assertNull(M.swipeTarget(0, 3, -90.0, 5.0)); assertNull(M.swipeTarget(1, 3, 90.0, 60.0))
        assertTrue(M.inQuiet(2, 23, 6)); assertTrue(!M.inQuiet(6, 23, 6)); assertTrue(!M.inQuiet(3, 5, 5))
    }
}
