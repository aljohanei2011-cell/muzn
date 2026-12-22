package app.muzn.widget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.widget.RemoteViews
import app.muzn.MainActivity
import app.muzn.R
import app.muzn.data.Api
import app.muzn.data.Fmt
import app.muzn.data.Forecast
import app.muzn.data.Place
import app.muzn.data.Read
import app.muzn.data.Store
import app.muzn.notify.Alerts
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlin.math.max
import kotlin.math.min

/** Home-screen widget: temperature, the next-six-hours sentence, high/low and the next two hours of rain. */
class WeatherWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(ctx: Context, mgr: AppWidgetManager, ids: IntArray) {
        Alerts.schedule(ctx)
        val pending = goAsync()
        CoroutineScope(Dispatchers.IO).launch {
            try {
                val p = Store.savedPlace(ctx)
                runCatching { Api.forecast(p.lat, p.lon, 3) }.getOrNull()?.let { WeatherWidget.update(ctx, it, p) }
            } finally { pending.finish() }
        }
    }
}

/** Home-screen widget: the next five days. */
class DaysWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(ctx: Context, mgr: AppWidgetManager, ids: IntArray) {
        Alerts.schedule(ctx)
        val pending = goAsync()
        CoroutineScope(Dispatchers.IO).launch {
            try {
                val p = Store.savedPlace(ctx)
                runCatching { Api.forecast(p.lat, p.lon, 6) }.getOrNull()?.let { WeatherWidget.update(ctx, it, p) }
            } finally { pending.finish() }
        }
    }
}

object WeatherWidget {
    fun refreshAll(ctx: Context) {
        val f = Store.forecast ?: return
        update(ctx, f, Store.selected)
    }

    fun update(ctx: Context, f: Forecast, p: Place) {
        val mgr = AppWidgetManager.getInstance(ctx)
        updateDays(ctx, mgr, f, p)
        val ids = mgr.getAppWidgetIds(ComponentName(ctx, WeatherWidgetProvider::class.java))
        if (ids.isEmpty()) return
        val v = RemoteViews(ctx.packageName, R.layout.widget_weather)
        v.setInt(R.id.w_root, "setBackgroundResource", skyBg(f.current.code, f.current.isDay))
        v.setTextViewText(R.id.w_place, p.name)
        v.setTextViewText(R.id.w_temp, Fmt.t(f.current.temp))
        v.setTextViewText(R.id.w_cond, Fmt.condition(f.current.code))
        v.setTextViewText(R.id.w_sentence, Read.now(f, 0))
        f.today?.let { v.setTextViewText(R.id.w_range, "ع ${Fmt.t(it.tMax)} · ص ${Fmt.t(it.tMin)}") }
        v.setImageViewBitmap(R.id.w_bars, bars(Read.nextTwoHours(f)))
        // 1.5: live countdown to rain due within two hours (runs by itself between updates).
        val now = System.currentTimeMillis()
        val sp = Read.spell(f, now)?.takeIf { it.startMin in 6..120 }
        if (sp != null) {
            v.setViewVisibility(R.id.w_rain_row, android.view.View.VISIBLE)
            v.setTextViewText(R.id.w_rain_label, app.muzn.core.WxCore.rainKind(sp.peakMMh, true) + " بعد")
            v.setChronometer(R.id.w_rain_timer, android.os.SystemClock.elapsedRealtime() + sp.startMin * 60_000L, null, true)
            v.setChronometerCountDown(R.id.w_rain_timer, true)
        } else {
            v.setViewVisibility(R.id.w_rain_row, android.view.View.GONE)
            v.setChronometer(R.id.w_rain_timer, android.os.SystemClock.elapsedRealtime(), null, false)
        }
        v.setOnClickPendingIntent(R.id.w_root, PendingIntent.getActivity(ctx, 1, Intent(ctx, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE))
        mgr.updateAppWidget(ids, v)
    }

    private val dayIds = listOf(
        intArrayOf(R.id.d0_name, R.id.d0_icon, R.id.d0_max, R.id.d0_min, R.id.d0_rain),
        intArrayOf(R.id.d1_name, R.id.d1_icon, R.id.d1_max, R.id.d1_min, R.id.d1_rain),
        intArrayOf(R.id.d2_name, R.id.d2_icon, R.id.d2_max, R.id.d2_min, R.id.d2_rain),
        intArrayOf(R.id.d3_name, R.id.d3_icon, R.id.d3_max, R.id.d3_min, R.id.d3_rain),
        intArrayOf(R.id.d4_name, R.id.d4_icon, R.id.d4_max, R.id.d4_min, R.id.d4_rain),
    )

    /** «سماء حية» widget surface by condition — same stops as iOS skyGradient. */
    private fun skyBg(code: Int, isDay: Boolean): Int = when {
        code in 95..99 -> R.drawable.widget_bg_storm
        code in 51..67 || code in 80..82 -> R.drawable.widget_bg
        code in 71..77 || code == 85 || code == 86 -> R.drawable.widget_bg_snow
        code == 45 || code == 48 -> R.drawable.widget_bg_fog
        code == 0 || code == 1 -> if (isDay) R.drawable.widget_bg_clear_day else R.drawable.widget_bg_clear_night
        else -> if (isDay) R.drawable.widget_bg_cloud_day else R.drawable.widget_bg_cloud_night
    }

    private fun emoji(code: Int) = when (code) {
        0, 1 -> "☀️"; 2 -> "⛅"; 3 -> "☁️"; 45, 48 -> "🌫️"; in 51..67, in 80..82 -> "🌧️"; in 71..77, 85, 86 -> "❄️"; in 95..99 -> "⛈️"; else -> "🌤️"
    }

    private fun updateDays(ctx: Context, mgr: AppWidgetManager, f: Forecast, p: Place) {
        val ids = mgr.getAppWidgetIds(ComponentName(ctx, DaysWidgetProvider::class.java))
        if (ids.isEmpty()) return
        val v = RemoteViews(ctx.packageName, R.layout.widget_days)
        v.setInt(R.id.w5_root, "setBackgroundResource", skyBg(f.current.code, f.current.isDay))
        v.setTextViewText(R.id.w5_place, p.name)
        v.setTextViewText(R.id.w5_now, Fmt.t(f.current.temp) + " " + Fmt.condition(f.current.code))
        val ds = f.futureDays.take(5)
        dayIds.forEachIndexed { i, id ->
            val d = ds.getOrNull(i)
            v.setTextViewText(id[0], d?.let { app.muzn.data.DevFmt.weekday(it.date) } ?: "")
            v.setTextViewText(id[1], d?.let { emoji(it.code) } ?: "")
            v.setTextViewText(id[2], d?.let { Fmt.t(it.tMax) } ?: "")
            v.setTextViewText(id[3], d?.let { Fmt.t(it.tMin) } ?: "")
            v.setTextViewText(id[4], d?.takeIf { it.prob >= 20 }?.let { "${it.prob.toInt()}%" } ?: "")
            v.setContentDescription(id[1], d?.let { Fmt.condition(it.code) } ?: "")
        }
        v.setOnClickPendingIntent(R.id.w5_root, PendingIntent.getActivity(ctx, 2, Intent(ctx, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE))
        mgr.updateAppWidget(ids, v)
    }

    /** Eight bars, oldest on the left, light blue where it rains. */
    private fun bars(values: List<Double>): Bitmap {
        val w = 320; val h = 64
        val bm = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val c = Canvas(bm)
        val wet = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0x8C4DA3FF.toInt() }
        val peakPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFF4DA3FF.toInt() }
        val dry = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0x1AFFFFFF }
        val peak = values.indices.maxByOrNull { values[it] }?.takeIf { values[it] > 0.05 }
        val top = max(2.0, values.maxOrNull() ?: 0.0)
        val gap = 8f; val bw = (w - gap * (values.size - 1)) / values.size
        values.forEachIndexed { i, v ->
            val bh = max(6f, (h * min(1.0, v / top)).toFloat())
            val x = i * (bw + gap)
            c.drawRoundRect(RectF(x, 0f, x + bw, h.toFloat()), bw / 2, bw / 2, dry)
            if (v > 0.02) c.drawRoundRect(RectF(x, h - bh, x + bw, h.toFloat()), bw / 2, bw / 2, if (i == peak) peakPaint else wet)
        }
        return bm
    }
}
