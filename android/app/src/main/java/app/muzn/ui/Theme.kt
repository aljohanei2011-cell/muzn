package app.muzn.ui

import androidx.compose.runtime.Composable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.unit.dp

val LocalDark = staticCompositionLocalOf { false }

/** Muzn's colours: light cards on a soft grey ground, a dark hero card, sky-blue accent, rain blue (each with a dark-mode twin). */
object T {
    private val d @Composable get() = LocalDark.current
    val bg @Composable get() = if (d) Color(0xFF0E1015) else Color(0xFFF3F4F8)
    val card @Composable get() = if (d) Color(0xFF1A1D25) else Color.White
    val card2 @Composable get() = if (d) Color(0xFF252935) else Color(0xFFF0F1F5)
    val line @Composable get() = if (d) Color(0xFF2E3340) else Color(0xFFE3E5EC)
    val text @Composable get() = if (d) Color(0xFFF2F4F8) else Color(0xFF0F1222)
    val text2 @Composable get() = if (d) Color(0xFFA7ADBC) else Color(0xFF5B6170)
    val hero @Composable get() = if (d) Color(0xFF262A35) else Color(0xFF111318)
    val heroText2 = Color(0xFFA7ADBC)
    val accent = Color(0xFF1B74C4)
    val accentText @Composable get() = if (d) Color(0xFF8CCBFF) else Color(0xFF0F5F9E)
    val accentSoft @Composable get() = if (d) Color(0xFF16375C) else Color(0xFFDCEBFA)
    val rain = Color(0xFF7CC9E8)
    val rainDeep @Composable get() = if (d) Color(0xFF7CC9E8) else Color(0xFF0B6A93)
    val rainSoft @Composable get() = if (d) Color(0xFF16303D) else Color(0xFFE0F2FE)
    val cyan = Color(0xFF4FB3DC)
    val amber = Color(0xFFF5B53D)
    val gold = Color(0xFFE8C46A)
    val dust = Color(0xFFC2852B)
    val green @Composable get() = if (d) Color(0xFF6FD39A) else Color(0xFF15803D)
    val orange @Composable get() = if (d) Color(0xFFF5B53D) else Color(0xFFB45309)
    val red = Color(0xFFE5484D)
    val empty @Composable get() = if (d) Color(0xFF2E3340) else Color(0xFFE3E5EC)

    // Tactical & Context-Aware Palette (Muzn 2.1 Visual Upgrade)
    val heroClear = Color(0xFF0F172A)
    val heroRain = Color(0xFF0B253A)
    val heroDust = Color(0xFF2D1E12)
    val heroAlert = Color(0xFF2B1114)

    val wadiSafe @Composable get() = if (d) Color(0xFF4ADE80) else Color(0xFF15803D)
    val wadiWatch @Composable get() = if (d) Color(0xFFFBBF24) else Color(0xFFD97706)
    val wadiFlow @Composable get() = if (d) Color(0xFFFB923C) else Color(0xFFEA580C)
    val wadiFlood = Color(0xFFEF4444)

    /** «سماء حية» — mirror of iOS Theme.skyGradient, same stops. */
    fun skyBrush(code: Int, isDay: Boolean, dusty: Boolean = false, hasWarning: Boolean = false): Brush {
        val stops = when {
            hasWarning -> listOf(0xFF2B1114, 0xFF3D1620, 0xFF1B1035)
            dusty && code !in 51..67 && code !in 80..82 && code < 95 ->
                listOf(0xFF2D1E12, 0xFF4A3018, 0xFF1E1509)
            code in 95..99 -> listOf(0xFF1B1035, 0xFF2B1114, 0xFF0B253A)
            code in 51..67 || code in 80..82 -> listOf(0xFF0B253A, 0xFF0E3A55, 0xFF123B2E)
            code in 71..77 || code == 85 || code == 86 -> listOf(0xFF274B63, 0xFF3D6E8F, 0xFF1B2A3D)
            code == 45 || code == 48 -> listOf(0xFF2A2E38, 0xFF3A3F4C, 0xFF1A1D25)
            code == 0 || code == 1 ->
                if (isDay) listOf(0xFF0B3D66, 0xFF14608F, 0xFF7A4A12)
                else listOf(0xFF070B1E, 0xFF101A3D, 0xFF1B1035)
            else -> if (isDay) listOf(0xFF14324D, 0xFF1E4A66, 0xFF2A2850)
                    else listOf(0xFF0E1015, 0xFF1A1D2E, 0xFF101A3D)
        }
        return Brush.linearGradient(stops.map { Color(it) })
    }

    fun heroBackground(precip: Double, dusty: Boolean, hasWarning: Boolean): Color = when {
        hasWarning -> heroAlert
        precip > 0.1 -> heroRain
        dusty -> heroDust
        else -> heroClear
    }
}


/** Line icons from SVG path data (24-unit box), so no icon library is needed. */
object Ico {
    private fun icon(name: String, vararg paths: String, fill: Boolean = false): ImageVector {
        val b = ImageVector.Builder(name, 24.dp, 24.dp, 24f, 24f)
        for (p in paths) {
            b.addPath(PathParser().parsePathString(p).toNodes(), fill = if (fill) SolidColor(Color.Black) else null,
                stroke = if (fill) null else SolidColor(Color.Black), strokeLineWidth = 1.8f, strokeLineCap = StrokeCap.Round,
                strokeLineJoin = StrokeJoin.Round, pathFillType = PathFillType.NonZero)
        }
        return b.build()
    }

    val sun by lazy { icon("sun", "M12 8a4 4 0 1 0 0 8a4 4 0 1 0 0-8z", "M12 2v2M12 20v2M2 12h2M20 12h2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4") }
    val map by lazy { icon("map", "M9 4L3 6v14l6-2l6 2l6-2V4l-6 2l-6-2zM9 4v14M15 6v14") }
    val rain by lazy { icon("rain", "M8 16l-1 3M12 16l-1 3M16 16l-1 3", "M6.5 13h11a3.5 3.5 0 0 0 0-7a5 5 0 0 0-9.6 1.2A3 3 0 0 0 6.5 13z") }
    val pin by lazy { icon("pin", "M12 21s-6-5.3-6-10a6 6 0 0 1 12 0c0 4.7-6 10-6 10z", "M12 9a2 2 0 1 0 0 4a2 2 0 1 0 0-4z") }
    val bell by lazy { icon("bell", "M6 16V11a6 6 0 1 1 12 0v5l1.5 2h-15z", "M10 20a2 2 0 0 0 4 0") }
    val radar by lazy { icon("radar", "M12 4a8 8 0 1 0 0 16a8 8 0 1 0 0-16z", "M12 12l5-5", "M12 9a3 3 0 1 0 0 6a3 3 0 1 0 0-6z") }
    val chart by lazy { icon("chart", "M4 19V9M10 19V5M16 19v-7M21 19H3") }
    val share by lazy { icon("share", "M12 3v12M8 7l4-4l4 4", "M5 13v6h14v-6") }
    val play by lazy { icon("play", "M7 5v14l11-7z", fill = true) }
    val pause by lazy { icon("pause", "M7 5h3.5v14H7zM13.5 5H17v14h-3.5z", fill = true) }
    val locate by lazy { icon("locate", "M12 8a4 4 0 1 0 0 8a4 4 0 1 0 0-8z", "M12 2v3M12 19v3M2 12h3M19 12h3") }
    val plus by lazy { icon("plus", "M12 5v14M5 12h14") }
    val back by lazy { icon("back", "M9 6l6 6l-6 6") }
    val close by lazy { icon("close", "M6 6l12 12M18 6L6 18") }
    val search by lazy { icon("search", "M11 5a6 6 0 1 0 0 12a6 6 0 1 0 0-12z", "M20 20l-4.5-4.5") }
    val gear by lazy { icon("gear", "M12 9a3 3 0 1 0 0 6a3 3 0 1 0 0-6z",
        "M12 2.8v2.6M12 18.6v2.6M2.8 12h2.6M18.6 12h2.6M5.5 5.5l1.8 1.8M16.7 16.7l1.8 1.8M5.5 18.5l1.8-1.8M16.7 7.3l1.8-1.8", "M12 5.4a6.6 6.6 0 1 0 0 13.2a6.6 6.6 0 1 0 0-13.2z") }
    val check by lazy { icon("check", "M5 12.5l4.5 4.5L19 7.5") }
    val trash by lazy { icon("trash", "M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13") }
    val cloud by lazy { icon("cloud", "M6.5 17h11a3.5 3.5 0 0 0 0-7a5 5 0 0 0-9.6 1.2A3 3 0 0 0 6.5 17z") }
    val wind by lazy { icon("wind", "M3 8h10a3 3 0 1 0-3-3", "M3 12h15a3 3 0 1 1-3 3", "M3 16h7") }
    val chevron by lazy { icon("chevron", "M15 6l-6 6l6 6") }
    val car by lazy { icon("car", "M5 16v-5l2-5h10l2 5v5H5z", "M5 16v2M19 16v2M8 13h.01M16 13h.01") }
    val calendar by lazy { icon("calendar", "M5 6h14v14H5z", "M5 10h14M9 4v4M15 4v4") }
    val speaker by lazy { icon("speaker", "M5 10v4h3l4 3V7l-4 3H5z", "M16 9a4 4 0 0 1 0 6M18.5 6.5a8 8 0 0 1 0 11") }
    val bolt by lazy { icon("bolt", "M13 2L5 13h6l-1 9l8-11h-6z") }
    val waves by lazy { icon("waves", "M3 9c2-2 4-2 6 0s4 2 6 0s4-2 6 0M3 15c2-2 4-2 6 0s4 2 6 0s4-2 6 0") }
    val image by lazy { icon("image", "M4 5h16v14H4z", "M4 16l5-5l4 4l3-3l4 4") }
    val text by lazy { icon("text", "M5 7h14M5 12h14M5 17h9") }
    val warn by lazy { icon("warn", "M12 4L2.5 20h19z", "M12 10v4M12 17h.01") }
}
