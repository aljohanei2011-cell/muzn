package app.muzn.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathOperation
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import app.muzn.core.WxCore
import app.muzn.core.WxCore.Glyph
import kotlin.math.cos
import kotlin.math.sin

/** The app's weather symbol for a WMO code (same set as iPhone's WxGlyph). */
@Composable
fun WxGlyph(code: Int, day: Boolean = true, size: Dp = 28.dp, dusty: Boolean = false, onDark: Boolean = false, modifier: Modifier = Modifier) =
    WxGlyph(WxCore.glyph(code, day, dusty), size, onDark, modifier)

/** Line icons drawn in a 24-unit box: one stroke width, one colour per phenomenon
 *  (cloud grey, rain teal, lightning and sun amber, moon gold, dust sand). */
@Composable
fun WxGlyph(glyph: Glyph, size: Dp = 28.dp, onDark: Boolean = false, modifier: Modifier = Modifier) {
    val c = GlyphColors(cloud = if (onDark) Color(0xFFE6E8EE) else T.text2, rain = T.cyan, sun = T.amber, moon = T.gold, dust = T.dust, ice = if (onDark) Color.White else T.text)
    Canvas(modifier.size(size).clearAndSetSemantics { }) {
        scale(this.size.width / 24f, pivot = Offset.Zero) { drawGlyph(glyph, c) }
    }
}

class GlyphColors(val cloud: Color, val rain: Color, val sun: Color, val moon: Color, val dust: Color, val ice: Color)

private val line = Stroke(width = 1.5f, cap = StrokeCap.Round, join = StrokeJoin.Round)
private val thick = Stroke(width = 1.6f, cap = StrokeCap.Round, join = StrokeJoin.Round)

private fun cloud(x: Float = 0f, y: Float = 0f, k: Float = 1f): Path = Path().apply {
    fun px(a: Float) = x + a * k
    fun py(b: Float) = y + b * k
    moveTo(px(6.5f), py(16f))
    cubicTo(px(4f), py(16f), px(3f), py(14.5f), px(3f), py(13f))
    cubicTo(px(3f), py(11f), px(4.6f), py(9.6f), px(6.6f), py(9.8f))
    cubicTo(px(7.2f), py(7.2f), px(9.4f), py(5.5f), px(12f), py(5.5f))
    cubicTo(px(15f), py(5.5f), px(17.2f), py(7.6f), px(17.4f), py(10.2f))
    cubicTo(px(19.5f), py(10.4f), px(21f), py(12f), px(21f), py(13.2f))
    cubicTo(px(21f), py(14.8f), px(19.6f), py(16f), px(18f), py(16f))
    close()
}

private fun crescent(cx: Float, cy: Float, r: Float, cutDx: Float, cutDy: Float, cutR: Float): Path {
    val a = Path().apply { addOval(Rect(cx - r, cy - r, cx + r, cy + r)) }
    val b = Path().apply { addOval(Rect(cx + cutDx - cutR, cy + cutDy - cutR, cx + cutDx + cutR, cy + cutDy + cutR)) }
    return Path().apply { op(a, b, PathOperation.Difference) }
}

private fun DrawScope.seg(color: Color, x0: Float, y0: Float, x1: Float, y1: Float, s: Stroke = line) =
    drawLine(color, Offset(x0, y0), Offset(x1, y1), s.width, s.cap)

private fun DrawScope.rays(color: Color, cx: Float, cy: Float, r0: Float, r1: Float, degs: List<Int>) = degs.forEach { d ->
    val a = Math.toRadians(d.toDouble())
    seg(color, cx + (r0 * cos(a)).toFloat(), cy + (r0 * sin(a)).toFloat(), cx + (r1 * cos(a)).toFloat(), cy + (r1 * sin(a)).toFloat())
}

private fun DrawScope.wave(color: Color, y: Float, x0: Float, x1: Float) {
    val p = Path().apply {
        moveTo(x0, y); var x = x0; var up = true
        while (x < x1 - 0.1f) { val nx = minOf(x1, x + 3f); quadraticTo((x + nx) / 2, if (up) y - 1.6f else y + 1.6f, nx, y); x = nx; up = !up }
    }
    drawPath(p, color, style = line)
}

private fun DrawScope.drawGlyph(g: Glyph, c: GlyphColors) {
    when (g) {
        Glyph.SUN -> {
            drawCircle(c.sun, 4f, Offset(12f, 12f), style = line)
            rays(c.sun, 12f, 12f, 6.5f, 8.5f, listOf(0, 45, 90, 135, 180, 225, 270, 315))
        }
        Glyph.MOON -> drawPath(crescent(12f, 12f, 7.5f, 4.5f, -4f, 6.5f), c.moon, style = line)
        Glyph.PARTLY_DAY -> {
            drawCircle(c.sun, 2.8f, Offset(8f, 8f), style = line)
            rays(c.sun, 8f, 8f, 4.4f, 5.9f, listOf(135, 180, 225, 270, 315))
            drawPath(cloud(5f, 6f, 0.75f), c.cloud, style = line)
        }
        Glyph.PARTLY_NIGHT -> {
            drawPath(crescent(8f, 8f, 4f, 2.5f, -2.5f, 3.5f), c.moon, style = line)
            drawPath(cloud(5f, 6f, 0.75f), c.cloud, style = line)
        }
        Glyph.CLOUD -> drawPath(cloud(0f, 1f), c.cloud, style = line)
        Glyph.FOG -> {
            seg(c.cloud, 4f, 8f, 17f, 8f); seg(c.cloud, 7f, 12f, 20f, 12f); seg(c.cloud, 4f, 16f, 15f, 16f); seg(c.cloud, 9f, 20f, 18f, 20f)
        }
        Glyph.DRIZZLE -> {
            drawPath(cloud(0f, -2f), c.cloud, style = line)
            listOf(8.5f to 18f, 12.5f to 19.5f, 16.5f to 18f).forEach { (x, y) -> drawCircle(c.rain, 0.9f, Offset(x, y)) }
        }
        Glyph.RAIN -> {
            drawPath(cloud(0f, -2f), c.cloud, style = line)
            seg(c.rain, 10f, 17f, 9f, 20f, thick); seg(c.rain, 14.5f, 17f, 13.5f, 20f, thick)
        }
        Glyph.HEAVY_RAIN -> {
            drawPath(cloud(0f, -2f), c.cloud, style = line)
            listOf(7.5f, 11f, 14.5f, 18f).forEach { x -> seg(c.rain, x, 16.5f, x - 1.4f, 20.5f, thick) }
        }
        Glyph.THUNDER -> {
            drawPath(cloud(0f, -2f), c.cloud, style = line)
            drawPath(Path().apply { moveTo(12.5f, 11.5f); lineTo(10.4f, 15.5f); lineTo(12.8f, 15.5f); lineTo(11.4f, 20f) }, c.sun, style = thick)
            seg(c.rain, 7f, 17f, 6.1f, 19.6f, thick); seg(c.rain, 16.5f, 17f, 15.6f, 19.6f, thick)
        }
        Glyph.HAIL -> {
            drawPath(cloud(0f, -2f), c.cloud, style = line)
            listOf(8.5f to 18f, 12.5f to 20f, 16f to 17.6f).forEach { (x, y) -> drawCircle(c.ice, 1.3f, Offset(x, y)) }
        }
        Glyph.SNOW -> {
            drawPath(cloud(0f, -2f), c.cloud, style = line)
            listOf(8.5f to 18.5f, 12.5f to 20f, 16.5f to 18.5f).forEach { (x, y) ->
                seg(c.ice, x - 1.1f, y, x + 1.1f, y); seg(c.ice, x, y - 1.1f, x, y + 1.1f)
            }
        }
        Glyph.DUST -> { wave(c.dust, 8f, 3f, 21f); wave(c.dust, 12.5f, 3f, 21f); wave(c.dust, 17f, 5f, 15f) }
    }
}
