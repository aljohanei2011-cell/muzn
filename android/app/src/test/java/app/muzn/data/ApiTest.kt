package app.muzn.data

import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.net.InetAddress
import java.net.ServerSocket
import java.util.TimeZone
import java.util.concurrent.atomic.AtomicInteger
import kotlin.concurrent.thread

/** 3.4: what the app does when a source fails, against a real local server. */
class ApiTest {
    /** Answers each request with the next status in [statuses] and counts them. */
    private fun serve(vararg statuses: Int, block: suspend (String) -> Unit): Int {
        val hits = AtomicInteger()
        ServerSocket(0, 10, InetAddress.getByName("127.0.0.1")).use { s ->
            thread(isDaemon = true) {
                runCatching {
                    while (true) s.accept().use { c ->
                        val r = c.getInputStream().bufferedReader()
                        while (!r.readLine().isNullOrEmpty()) { /* headers */ }
                        val status = statuses[hits.getAndIncrement().coerceAtMost(statuses.size - 1)]
                        c.getOutputStream().apply { write("HTTP/1.1 $status X\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok".toByteArray()); flush() }
                    }
                }
            }
            runBlocking { block("http://127.0.0.1:${s.localPort}/") }
        }
        return hits.get()
    }

    @Test fun busyServerIsTriedAgain() {
        assertEquals(2, serve(503, 200) { assertEquals("ok", Api.text(it)) })
    }

    @Test fun missingPageIsNot() {
        assertEquals(1, serve(404) { u -> assertTrue(runCatching { Api.text(u) }.isFailure) })
    }

    @Test fun givesUpAfterThree() {
        assertEquals(3, serve(500) { u -> assertTrue(runCatching { Api.text(u) }.isFailure) })
    }

    @Test fun noRetryWhenAskedNotTo() {
        assertEquals(1, serve(503) { u -> assertTrue(runCatching { Api.bytes(u, retry = false) }.isFailure) })
    }

    @Test fun endedWarningIsNotLive() {
        val now = System.currentTimeMillis()
        fun w(id: String, end: Long) = Warning(id, "أمطار", "", 2, "", "", now - 7_200_000, end, emptyList())
        assertEquals(listOf("on"), Extras(warnings = listOf(w("off", now - 1000), w("on", now + 3_600_000))).liveWarnings.map { it.id })
    }

    @Test fun hoursFollowTheClock() {
        val t = 1_782_172_800_000 // 2026-06-23 00:00 UTC
        val riyadh = Clock { TimeZone.getTimeZone("Asia/Riyadh") }; val london = Clock { TimeZone.getTimeZone("Europe/London") }
        assertEquals(3, riyadh.hourOf(t)); assertEquals(1, london.hourOf(t))
        assertEquals("3 ص", ClockFmt(riyadh).hour(t)); assertEquals("1:00 ص", ClockFmt(london).clock(t))
    }
}
