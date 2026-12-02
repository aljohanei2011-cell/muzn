package app.muzn.widget

import android.app.PendingIntent
import android.content.Intent
import android.graphics.drawable.Icon
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import app.muzn.MainActivity
import app.muzn.R
import app.muzn.data.Api
import app.muzn.data.Fmt
import app.muzn.data.Read
import app.muzn.data.Store
import java.io.File

/** Muzn 2.0: a Quick Settings tile with the temperature and the next rain, from the last saved forecast; tap opens the app. */
class WeatherTile : TileService() {
    override fun onStartListening() {
        super.onStartListening()
        val tile = qsTile ?: return
        val p = Store.savedPlace(this)
        val f = runCatching { File(File(cacheDir, "wx"), "fc_${p.id}.json").let { Api.parseForecast(it.readText(), it.lastModified()) } }.getOrNull()
        tile.icon = Icon.createWithResource(this, R.drawable.ic_stat)
        if (f == null) {
            tile.label = "مُزن"; tile.state = Tile.STATE_INACTIVE
            if (Build.VERSION.SDK_INT >= 29) tile.subtitle = "افتح التطبيق للتحديث"
        } else {
            tile.label = Fmt.t(f.current.temp) + " · " + p.name
            tile.state = Tile.STATE_ACTIVE
            val sp = Read.spell(f, System.currentTimeMillis())?.takeIf { it.startMin <= 120 }
            if (Build.VERSION.SDK_INT >= 29) tile.subtitle = sp?.let { if (it.startMin <= 5) "مطر الآن" else "مطر بعد ${it.startMin} د" } ?: Fmt.condition(f.current.code)
        }
        tile.updateTile()
    }

    @Suppress("DEPRECATION")
    override fun onClick() {
        super.onClick()
        val i = Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (Build.VERSION.SDK_INT >= 34) startActivityAndCollapse(PendingIntent.getActivity(this, 0, i, PendingIntent.FLAG_IMMUTABLE))
        else startActivityAndCollapse(i)
    }
}
