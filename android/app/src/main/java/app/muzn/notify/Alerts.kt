package app.muzn.notify

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import app.muzn.MainActivity
import app.muzn.R
import app.muzn.core.MuznCore
import app.muzn.data.Api
import app.muzn.data.Api12
import app.muzn.data.Api13
import app.muzn.data.Appointments
import app.muzn.data.Extras
import app.muzn.data.Fmt
import app.muzn.data.Forecast
import app.muzn.data.ModelsApi
import app.muzn.data.Place
import app.muzn.data.Settings
import app.muzn.data.Store
import app.muzn.data.Time
import app.muzn.widget.WeatherWidget
import org.json.JSONObject
import java.util.concurrent.TimeUnit
import kotlin.math.roundToInt

/** Background check every 30 minutes: weather alerts (once per kind per day), the morning brief, and the widget. */
object Alerts {
    private const val CHANNEL = "weather"
    private const val WORK = "muzn-check"

    fun schedule(ctx: Context) {
        val req = PeriodicWorkRequestBuilder<CheckWorker>(30, TimeUnit.MINUTES)
            .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build()).build()
        WorkManager.getInstance(ctx).enqueueUniquePeriodicWork(WORK, ExistingPeriodicWorkPolicy.KEEP, req)
    }

    fun canNotify(ctx: Context) = Build.VERSION.SDK_INT < 33 ||
        ContextCompat.checkSelfPermission(ctx, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED

    private fun channel(ctx: Context) {
        val nm = ctx.getSystemService(NotificationManager::class.java)
        if (nm.getNotificationChannel(CHANNEL) == null) nm.createNotificationChannel(NotificationChannel(CHANNEL, "تنبيهات الطقس", NotificationManager.IMPORTANCE_DEFAULT))
    }

    fun post(ctx: Context, id: Int, title: String, body: String) {
        if (!canNotify(ctx)) return
        channel(ctx)
        val open = PendingIntent.getActivity(ctx, 0, Intent(ctx, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        val n = NotificationCompat.Builder(ctx, CHANNEL).setSmallIcon(R.drawable.ic_stat).setContentTitle(title).setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body)).setContentIntent(open).setAutoCancel(true).build()
        runCatching { NotificationManagerCompat.from(ctx).notify(id, n) }
    }

    fun hours(f: Forecast, e: Extras) = f.futureHours.map {
        MuznCore.AlertHour(it.time / 1000, it.temp, it.feels, it.gust, it.precip, it.prob, it.lightning, e.dustAt(it.time), it.visibility)
    }

    suspend fun check(ctx: Context) {
        val prefs = ctx.getSharedPreferences("muzn", Context.MODE_PRIVATE)
        val s = Settings.load(prefs)
        val primary = Store.savedPlace(ctx)
        val now = System.currentTimeMillis()
        val targets = if (s.alerts && s.allSaved) Store.savedPlaces(ctx, 5) else listOf(primary)
        val sent = runCatching { JSONObject(prefs.getString("sent", "{}")) }.getOrDefault(JSONObject())
        val keep = JSONObject(); sent.keys().forEach { k -> if (now - sent.optLong(k) < 3 * 86_400_000L) keep.put(k, sent.optLong(k)) }
        val allWarnings = if (s.alerts && s.warnings) Api12.warnings(ctx)?.list else null

        for (p in targets) {
            val isPrimary = p.id == primary.id
            val prefix = if (isPrimary) "" else p.id + "-"
            val f = runCatching { Api.forecast(p.lat, p.lon, 6) }.getOrNull() ?: continue
            if (isPrimary) {
                WeatherWidget.update(ctx, f, p)
                LiveRain.rain(ctx, f, p, s.liveRain)
            }
            if (!(s.alerts || (isPrimary && (s.brief || s.evening || s.ongoingWeather)))) continue
            val storms = if (s.alerts && s.stormAlerts) Api12.storms(p.lat, p.lon) else emptyList()
            val flash = if (s.alerts && s.lightning) Api13.lightning(p.lat, p.lon)?.takeIf { it.first <= 100 } else null
            val e = Extras(dust = Api.dust(p.lat, p.lon), warnings = allWarnings?.filter { it.covers(p.lat, p.lon) } ?: emptyList(), storms = storms,
                lightningKm = flash?.first, lightningAge = flash?.second)
            if (s.alerts) {
                val list = MuznCore.alerts(hours(f, e), now / 1000, s.thresholds).toMutableList()
                if (s.pressureAlert) {
                    val ph = f.futureHours.filter { it.pressure != null }
                    MuznCore.pressureAlert(ph.map { it.time / 1000.0 }, ph.map { it.pressure }, now / 1000.0)?.let { list += it }
                }
                e.lightningKm?.takeIf { it <= s.lightningAlertKm }?.let { km ->
                    list += MuznCore.Alert("flash-" + (now / 3_600_000), "برق قريب", "رُصد برق على بعد نحو ${km.roundToInt()} كم منك (القمر الصناعي MTG).")
                }
                // Kept for after the quiet hours if still true then; a red warning always goes out.
                val quiet = s.isQuiet(now)
                if (!quiet) for (a in list) {
                    val k = prefix + a.key
                    if (keep.has(k)) continue
                    post(ctx, k.hashCode(), a.title + " · " + p.name, a.body); keep.put(k, now)
                }
                // Official warnings for this place.
                if (s.warnings) for (w in e.warnings) {
                    if (quiet && w.level < 3) continue
                    val k = "warn-" + w.id
                    if (keep.has(k)) continue
                    post(ctx, k.hashCode(), "إنذار ${w.levelName}: ${w.event}", (w.area.ifEmpty { p.name }) + " · حتى " + app.muzn.data.DevFmt.weekday(w.expires) + " " + app.muzn.data.DevFmt.clock(w.expires) + " · المركز الوطني للأرصاد")
                    keep.put(k, now)
                }
                // A thunderstorm cell seen by satellite and heading here.
                if (s.stormAlerts && !quiet) e.storms.filter { (it.minutes ?: 999) <= 120 }.minByOrNull { it.minutes ?: 0 }?.let { st ->
                    val k = prefix + "storm-" + (now / 7_200_000)
                    if (!keep.has(k)) {
                        val m = st.minutes ?: 0
                        post(ctx, k.hashCode(), "عاصفة رعدية تتجه نحوك · " + p.name, if (m <= 10) "خلية رعدية فوقك أو قريبة جداً (رصد الأقمار الصناعية)." else "قد تصل خلال نحو $m دقيقة (رصد الأقمار الصناعية).")
                        keep.put(k, now)
                    }
                }
            }
            if (isPrimary) {
                LiveRain.current(ctx, f, p, s.ongoingWeather, app.muzn.data.Read.now(f, e.dustAt(now)))
                // Morning brief: the first check inside the chosen hour.
                val briefKey = "brief-" + app.muzn.data.DevTime.startOfDay(now)
                if (s.brief && app.muzn.data.DevTime.hourOf(now) == s.briefHour && !keep.has(briefKey)) {
                    f.today?.let { d ->
                        val dust = f.hours.filter { app.muzn.data.DevTime.sameDay(it.time, now) }.maxOfOrNull { e.dustAt(it.time) } ?: 0
                        post(ctx, 7, "طقس اليوم · " + p.name, MuznCore.brief(d.tMax, d.tMin, d.prob, d.precip, d.gust, dust, Store.cachedNormal(ctx, p)))
                        keep.put(briefKey, now)
                    }
                }
                // Evening brief: tomorrow, in the first check inside the chosen hour.
                val eveKey = "evening-" + app.muzn.data.DevTime.startOfDay(now)
                if (s.evening && app.muzn.data.DevTime.hourOf(now) == s.eveningHour && !keep.has(eveKey)) {
                    f.days.firstOrNull { app.muzn.data.DevTime.dayDiff(it.date) == 1 }?.let { d ->
                        val dust = f.hours.filter { app.muzn.data.DevTime.dayDiff(it.time) == 1 }.maxOfOrNull { e.dustAt(it.time) } ?: 0
                        val normal = e.normalFor(d.date)?.tMax?.takeIf { !it.isNaN() }
                        post(ctx, 8, "طقس الغد · " + p.name, MuznCore.brief(d.tMax, d.tMin, d.prob, d.precip, d.gust, dust, normal))
                        keep.put(eveKey, now)
                    }
                }
            }
            if (s.alerts && s.modelAlerts && !s.isQuiet(now)) modelAlert(ctx, prefs, p, now)
        }
        if (!s.isQuiet(now)) checkAppointments(ctx, prefs, s, now)
        prefs.edit().putString("sent", keep.toString()).apply()
    }

    /** "صار ٩ من ١١ نموذجاً يتوقع مطراً غداً": a change in how many models expect rain tomorrow. */
    private suspend fun modelAlert(ctx: Context, prefs: SharedPreferences, p: Place, now: Long) {
        val r = ModelsApi.tomorrowWet(p.lat, p.lon) ?: return
        val k = "wetShare|" + p.id
        val prev = if (prefs.contains(k)) prefs.getFloat(k, 0f).toDouble() else null
        prefs.edit().putFloat(k, (r.first.toDouble() / r.second).toFloat()).apply()
        val msg = MuznCore.agreementAlert(prev, r.first, r.second) ?: return
        post(ctx, ("models-" + p.id + "-" + now / 86_400_000).hashCode(), "اتفاق النماذج · " + p.name, msg)
    }

    /** Tells the user when the weather for an appointment got worse (or cleared). */
    private suspend fun checkAppointments(ctx: Context, prefs: SharedPreferences, s: Settings, now: Long) {
        val list = Appointments.load(prefs).toMutableList()
        if (list.isEmpty()) return
        var changed = false
        for (i in list.indices) {
            val a = list[i]
            if (a.date <= now || a.date >= now + 60 * 3_600_000L) continue
            val f = runCatching { Api.forecast(a.lat, a.lon, 3) }.getOrNull() ?: continue
            val v = MuznCore.appointmentVerdict(hours(f, Extras()), a.date / 1000.0, s.thresholds) ?: continue
            val change = MuznCore.appointmentChange(a.lastLevel, v.first)
            if (change != 0) post(ctx, ("appt-" + a.id + "-" + v.first).hashCode(), if (change > 0) "الطقس لا يناسب موعدك" else "تحسّن الطقس على موعدك",
                "${a.title} · ${app.muzn.data.DevFmt.weekday(a.date)} ${app.muzn.data.DevFmt.clock(a.date)}: ${v.second}")
            list[i] = a.copy(lastLevel = v.first); changed = true
        }
        if (changed) Appointments.save(prefs, list)
    }
}

class CheckWorker(ctx: Context, params: WorkerParameters) : CoroutineWorker(ctx, params) {
    override suspend fun doWork(): Result { runCatching { Alerts.check(applicationContext) }; return Result.success() }
}
