package app.muzn

import android.Manifest
import android.app.Application
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.Crossfade
import androidx.compose.foundation.background
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import app.muzn.data.Store
import app.muzn.notify.Alerts
import app.muzn.ui.CitiesScreen
import app.muzn.ui.DeskScreen
import app.muzn.ui.LocalDark
import app.muzn.ui.MapScreen
import app.muzn.ui.ModelsScreen
import app.muzn.ui.NowScreen
import app.muzn.ui.AppointmentsScreen
import app.muzn.ui.RainScreen
import app.muzn.ui.RoadScreen
import app.muzn.ui.SettingsScreen
import app.muzn.ui.T
import app.muzn.ui.TabBar
import org.osmdroid.config.Configuration
import java.io.File

class MuznApp : Application() {
    override fun onCreate() {
        super.onCreate()
        Configuration.getInstance().apply {
            userAgentValue = "Muzn/1.0 ($packageName)"
            osmdroidBasePath = cacheDir
            osmdroidTileCache = File(cacheDir, "tiles")
            tileFileSystemCacheMaxBytes = 120L * 1024 * 1024
            tileFileSystemCacheTrimBytes = 100L * 1024 * 1024
        }
        Store.init(this)
        Alerts.schedule(this)
    }
}

class MainActivity : ComponentActivity() {
    private var notifyCallback: ((Boolean) -> Unit)? = null
    private val askLocation = registerForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { if (it.values.any { ok -> ok }) Store.locate() }
    private val askNotify = registerForActivityResult(ActivityResultContracts.RequestPermission()) { ok -> notifyCallback?.invoke(ok); notifyCallback = null }

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        Store.init(this)
        askLocation.launch(arrayOf(Manifest.permission.ACCESS_COARSE_LOCATION, Manifest.permission.ACCESS_FINE_LOCATION))
        setContent {
            val dark = isSystemInDarkTheme()
            CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl, LocalDark provides dark) {
                MaterialTheme(colorScheme = if (dark) darkColorScheme(primary = Color(0xFF8CCBFF)) else lightColorScheme(primary = Color(0xFF1B74C4))) {
                    var tab by rememberSaveable { mutableIntStateOf(intent.getIntExtra("tab", 0)) }
                    var sheet by rememberSaveable { mutableStateOf(intent.getStringExtra("sheet") ?: "") }
                    val wide = LocalConfiguration.current.screenWidthDp >= 840
                    Box(Modifier.fillMaxSize().background(T.bg)) {
                        Crossfade(tab, label = "tab") { t ->
                            when (t) {
                                0 -> NowScreen(wide, { tab = it }, { sheet = "settings" }, { sheet = "models" }, { sheet = "road" }, { sheet = "appointments" })
                                1 -> MapScreen(dark)
                                2 -> RainScreen { askNotifications { ok -> if (ok) Store.updateSettings(Store.settings.copy(alerts = true, rain = true)) } }
                                else -> CitiesScreen({ tab = 0 }, { sheet = "settings" }, { askLocation.launch(arrayOf(Manifest.permission.ACCESS_COARSE_LOCATION, Manifest.permission.ACCESS_FINE_LOCATION)) })
                            }
                        }
                        TabBar(tab, { tab = it }, Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(bottom = 8.dp))
                        when (sheet) {
                            "settings" -> SettingsScreen({ sheet = "" }, { sheet = "desk" }) { cb -> askNotifications(cb) }
                            "desk" -> DeskScreen { sheet = "" }
                            "models" -> ModelsScreen { sheet = "" }
                            "road" -> RoadScreen { sheet = "" }
                            "appointments" -> AppointmentsScreen({ sheet = "" }) { cb -> askNotifications(cb) }
                        }
                    }
                }
            }
        }
    }

    override fun onResume() {
        super.onResume()
        Store.refresh(false)
    }

    private fun askNotifications(cb: (Boolean) -> Unit) {
        if (Build.VERSION.SDK_INT >= 33 && !Alerts.canNotify(this)) { notifyCallback = cb; askNotify.launch(Manifest.permission.POST_NOTIFICATIONS) } else cb(true)
    }
}
