package app.muzn.notify

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Bundle
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import app.muzn.MainActivity
import app.muzn.R
import app.muzn.core.WxCore
import app.muzn.data.Fmt
import app.muzn.data.Forecast
import app.muzn.data.Place
import app.muzn.data.Read
import kotlin.math.roundToInt

/**
 * Muzn 1.4: two ongoing notifications.
 * - Rain countdown: "مطر عند 4:15" with a live countdown and a bar, shown when rain is due within two hours
 *   (or counting down to its end while it rains). On Android 16 it asks to be promoted to a Live Update.
 * - Weather now: temperature and condition kept in the status bar, if the user wants it.
 */
object LiveRain {
    private const val RAIN_CHANNEL = "live-rain"
    private const val NOW_CHANNEL = "weather-now"
    const val RAIN_ID = 41
    const val NOW_ID = 42
    private const val WINDOW_MIN = 120

    private fun channels(ctx: Context) {
        val nm = ctx.getSystemService(NotificationManager::class.java)
        if (nm.getNotificationChannel(RAIN_CHANNEL) == null)
            nm.createNotificationChannel(NotificationChannel(RAIN_CHANNEL, "تتبّع المطر المباشر", NotificationManager.IMPORTANCE_DEFAULT).apply { setSound(null, null) })
        if (nm.getNotificationChannel(NOW_CHANNEL) == null)
            nm.createNotificationChannel(NotificationChannel(NOW_CHANNEL, "الطقس الآن", NotificationManager.IMPORTANCE_LOW))
    }

    private fun open(ctx: Context) = PendingIntent.getActivity(ctx, 1, Intent(ctx, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)

    /** Shows, updates or clears the rain countdown for [p]. */
    fun rain(ctx: Context, f: Forecast, p: Place, enabled: Boolean, now: Long = System.currentTimeMillis()) {
        val nm = NotificationManagerCompat.from(ctx)
        val sp = if (enabled && Alerts.canNotify(ctx)) Read.spell(f, now) else null
        if (sp == null || sp.startMin > WINDOW_MIN) { nm.cancel(RAIN_ID); return }
        channels(ctx)
        val raining = sp.startMin <= 5
        val start = now + sp.startMin * 60_000L
        val end = sp.durationMin?.let { start + it * 60_000L }
        val kind = WxCore.rainKind(sp.peakMMh, true)
        val target = if (raining) end else start
        val title = (if (raining) "$kind الآن" else "$kind عند ${app.muzn.data.DevFmt.clock(start)}") + " · " + p.name
        val body = when {
            raining && end != null -> "يتوقف نحو ${app.muzn.data.DevFmt.clock(end)}"
            raining -> "يستمر أكثر من ساعتين"
            sp.durationMin != null -> "يستمر ${WxCore.span(sp.durationMin, true)} · ذروته ${String.format(java.util.Locale.US, "%.1f", sp.peakMMh)} مم/س"
            else -> "ذروته ${String.format(java.util.Locale.US, "%.1f", sp.peakMMh)} مم/س"
        }
        // The bar fills as the rain gets closer (or as the spell runs out).
        val progress = if (raining && end != null && sp.durationMin != null && sp.durationMin > 0)
            (100 - (end - now) * 100 / (sp.durationMin * 60_000L)).toInt().coerceIn(0, 100)
        else ((WINDOW_MIN - sp.startMin) * 100 / WINDOW_MIN).coerceIn(0, 100)
        val minutesLeft = target?.let { ((it - now) / 60_000.0).roundToInt().coerceAtLeast(0) }
        val extras = Bundle().apply {
            putBoolean("android.requestPromotedOngoing", true)
            minutesLeft?.let { putString("android.shortCriticalText", "$it د") }
        }
        val b = NotificationCompat.Builder(ctx, RAIN_CHANNEL)
            .setSmallIcon(R.drawable.ic_stat).setContentTitle(title).setContentText(body)
            .setOngoing(true).setOnlyAlertOnce(true).setSilent(true)
            .setCategory(NotificationCompat.CATEGORY_STATUS)
            .setContentIntent(open(ctx))
            .setProgress(100, progress, false)
            .setTimeoutAfter(((end ?: (start + 2 * 3_600_000L)) - now + 30 * 60_000L).coerceAtLeast(10 * 60_000L))
            .addExtras(extras)
        if (target != null) b.setShowWhen(true).setWhen(target).setUsesChronometer(true).setChronometerCountDown(true)
        runCatching { nm.notify(RAIN_ID, b.build()) }
    }

    /** Temperature and condition kept in the status bar, or cleared. */
    fun current(ctx: Context, f: Forecast, p: Place, enabled: Boolean, sentence: String?) {
        val nm = NotificationManagerCompat.from(ctx)
        if (!enabled || !Alerts.canNotify(ctx)) { nm.cancel(NOW_ID); return }
        channels(ctx)
        val c = f.current
        val today = f.today
        val title = Fmt.t(c.temp) + " · " + Fmt.condition(c.code) + " · " + p.name
        val line = listOfNotNull(today?.let { "ع ${Fmt.t(it.tMax)} ص ${Fmt.t(it.tMin)}" }, "المحسوسة ${Fmt.t(c.feels)}").joinToString(" · ")
        val body = if (sentence.isNullOrBlank()) line else "$line\n$sentence"
        val n = NotificationCompat.Builder(ctx, NOW_CHANNEL)
            .setSmallIcon(R.drawable.ic_stat).setContentTitle(title).setContentText(line)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setOngoing(true).setOnlyAlertOnce(true).setSilent(true).setShowWhen(false)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setContentIntent(open(ctx))
            .build()
        runCatching { nm.notify(NOW_ID, n) }
    }
}
