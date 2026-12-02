package app.muzn.ui

import android.provider.Settings
import androidx.compose.runtime.Composable
import androidx.compose.runtime.State
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.platform.LocalContext
import androidx.compose.runtime.withFrameNanos
import kotlin.math.floor
import kotlin.math.sin

/**
 * Muzn 1.5: a light animated sky behind «الآن»: falling rain or snow, drifting dust or clouds, a sun glow or stars.
 * Only the drawing is redone each frame (no recomposition); still when animations are off in the system or in settings.
 */
@Composable
fun Modifier.sky(scene: String, day: Boolean, enabled: Boolean): Modifier {
    val ctx = LocalContext.current
    val systemOff = remember { runCatching { Settings.Global.getFloat(ctx.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f }.getOrDefault(false) }
    val t: State<Float> = if (enabled && !systemOff) produceState(0f) {
        val start = withFrameNanos { it }
        while (true) withFrameNanos { value = (it - start) / 1e9f }
    } else remember { mutableFloatStateOf(0f) }
    return this.drawBehind { drawSky(scene, day, t.value.toDouble()) }
}

private fun r(i: Int, salt: Double): Double {
    val v = sin(i * 12.9898 + salt * 78.233) * 43758.5453
    return v - floor(v)
}

private fun DrawScope.drawSky(scene: String, day: Boolean, t: Double) {
    val w = size.width.toDouble(); val h = size.height.toDouble(); val px = density
    when (scene) {
        "rain" -> for (i in 0 until 70) {
            val speed = (260 + r(i, 1.0) * 220) * px
            val y = (t * speed + r(i, 3.0) * (h + 40 * px)) % (h + 40 * px) - 20 * px
            val x = r(i, 2.0) * (w + 40 * px) - y * 0.18
            drawLine(Color.White.copy(alpha = 0.22f), Offset(x.toFloat(), y.toFloat()),
                Offset((x - 2.5 * px).toFloat(), (y + (12 + r(i, 4.0) * 8) * px).toFloat()), 1.2f * px, StrokeCap.Round)
        }
        "snow" -> for (i in 0 until 50) {
            val speed = (22 + r(i, 1.0) * 30) * px
            val y = (t * speed + r(i, 3.0) * (h + 20 * px)) % (h + 20 * px) - 10 * px
            val x = r(i, 2.0) * w + sin(t * (0.6 + r(i, 5.0)) + i) * 10 * px
            drawCircle(Color.White.copy(alpha = 0.55f), ((1 + r(i, 4.0) * 1.5) * px).toFloat(), Offset(x.toFloat(), y.toFloat()))
        }
        "dust" -> {
            drawRect(Color(0xFFC79966).copy(alpha = 0.10f))
            for (i in 0 until 45) {
                val speed = (14 + r(i, 1.0) * 26) * px
                val x = (t * speed + r(i, 2.0) * (w + 60 * px)) % (w + 60 * px) - 30 * px
                val y = r(i, 3.0) * h + sin(t * 0.5 + i) * 6 * px
                drawCircle(Color(0xFFD9AD73).copy(alpha = 0.16f), ((1.5 + r(i, 4.0) * 4.5) * px).toFloat(), Offset(x.toFloat(), y.toFloat()))
            }
        }
        "cloud" -> for (i in 0 until 4) {
            val cw = w * (0.5 + r(i, 1.0) * 0.4); val ch = h * (0.18 + r(i, 2.0) * 0.12)
            val x = (t * (5 + r(i, 3.0) * 6) * px + r(i, 4.0) * (w + cw)) % (w + cw) - cw
            val y = h * (0.05 + r(i, 5.0) * 0.45)
            drawOval(Color.White.copy(alpha = 0.05f), Offset(x.toFloat(), y.toFloat()), Size(cw.toFloat(), ch.toFloat()))
        }
        else -> if (day) {
            val pulse = (0.16 + 0.05 * sin(t * 0.8)).toFloat()
            // RTL: the sun sits at the start (right) corner.
            val c = Offset((w * 0.88).toFloat(), (h * 0.08).toFloat()); val rad = (w * 0.45).toFloat()
            drawCircle(Brush.radialGradient(listOf(Color(0xFFFFD166).copy(alpha = pulse), Color.Transparent), c, rad), rad, c)
        } else for (i in 0 until 36) {
            val a = (0.25 + 0.35 * (0.5 + 0.5 * sin(t * (0.7 + r(i, 1.0) * 1.5) + i))).toFloat()
            drawCircle(Color.White.copy(alpha = a), ((0.5 + r(i, 4.0) * 0.8) * px).toFloat(), Offset((r(i, 2.0) * w).toFloat(), (r(i, 3.0) * h * 0.7).toFloat()))
        }
    }
}
