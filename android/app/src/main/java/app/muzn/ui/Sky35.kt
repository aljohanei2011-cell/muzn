package app.muzn.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.unit.dp
import app.muzn.core.MuznCore
import app.muzn.data.Store

/** 3.5: the page behind the screen follows the hour and the weather at the selected place. */
@Composable
fun Modifier.skyPage(): Modifier {
    val sky = Store.sky
    if (!Store.settings.skyAuto || sky == null) return background(T.bg)
    return background(Brush.verticalGradient(MuznCore.skyColors(sky.first, sky.second, LocalDark.current).map { Color(it) }))
}

/** Swiping sideways on the top card moves between the saved places. */
@Composable
fun Modifier.placeSwipe(): Modifier {
    val haptic = LocalHapticFeedback.current
    return pointerInput(Unit) {
        var dx = 0f
        detectHorizontalDragGestures(onDragStart = { dx = 0f }, onDragEnd = {
            if (Store.swipe((dx / density).toDouble(), 0.0)) haptic.performHapticFeedback(HapticFeedbackType.LongPress)
        }) { change, amount -> change.consume(); dx += amount }
    }
}

/** Which place of how many is shown. */
@Composable
fun PlaceDots() {
    val all = Store.allPlaces
    if (all.size !in 2..12) return
    val i = all.indexOfFirst { it.id == Store.selected.id }
    Row(Modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = "المدينة ${i + 1} من ${all.size}: ${Store.selected.name}" },
        horizontalArrangement = Arrangement.spacedBy(6.dp, androidx.compose.ui.Alignment.CenterHorizontally)) {
        all.indices.forEach { k -> Box(Modifier.size(7.dp).clip(CircleShape).background(if (k == i) T.text else T.text2.copy(alpha = 0.45f))) }
    }
}
