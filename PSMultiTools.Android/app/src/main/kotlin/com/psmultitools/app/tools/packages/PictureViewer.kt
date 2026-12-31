package com.psmultitools.app.tools.packages

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculateCentroid
import androidx.compose.foundation.gestures.calculatePan
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.geometry.center
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChanged
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.toSize
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.psmultitools.app.theme.*
import com.psmultitools.app.ui.Bitmaps
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.Text
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** A picture of a package. [read] gives its data as PNG or JPG, or null for an unreadable one. It runs on a worker thread. */
internal class PackagePicture(val name: String, val size: Long, val read: () -> ByteArray?) {
    val shortName: String get() = name.substringAfterLast('/')
}

/** The picture itself, or the reason why there is nothing to show. */
internal sealed interface LoadedPicture {
    data object Loading : LoadedPicture

    data object Unreadable : LoadedPicture

    /** [width] and [height] are the ones of the file, the bitmap can be smaller. */
    class Ready(val bitmap: ImageBitmap, val width: Int, val height: Int) : LoadedPicture
}

/** Reads a picture and decodes it only as large as the page needs it. */
@Composable
internal fun loadPicture(picture: PackagePicture, size: Int): LoadedPicture {
    val state by produceState<LoadedPicture>(LoadedPicture.Loading, picture, size) {
        value = withContext(Dispatchers.IO) {
            // The page may have closed the package meanwhile.
            val data = runCatching { picture.read() }.getOrNull()
            val bitmap = data?.let { Bitmaps.decode(it, size) }
            val real = data?.let { runCatching { com.psmultitools.core.imaging.Pictures.sizeOf(it) }.getOrNull() }
            if (bitmap == null || real == null) LoadedPicture.Unreadable else LoadedPicture.Ready(bitmap.asImageBitmap(), real.width, real.height)
        }
    }
    return state
}

/** Shows pictures on the whole screen. Two fingers or a double tap enlarge them, a swipe leads to the next one. */
@Composable
internal fun PictureViewer(pictures: List<PackagePicture>, index: Int, onIndex: (Int) -> Unit, message: String, onSave: (PackagePicture) -> Unit, onShare: (PackagePicture) -> Unit, onClose: () -> Unit) =
    Dialog(onClose, DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
        val pager = rememberPagerState(index) { pictures.size }
        var isEnlarged by remember { mutableStateOf(false) }
        LaunchedEffect(pager.currentPage) {
            onIndex(pager.currentPage)
            isEnlarged = false
        }
        val shown = pictures[pager.currentPage]
        Box(Modifier.fillMaxSize().background(Color.Black)) {
            HorizontalPager(pager, Modifier.fillMaxSize(), userScrollEnabled = !isEnlarged) { page -> ZoomPicture(pictures[page], page == pager.currentPage) { isEnlarged = it } }
            Row(Modifier.fillMaxWidth().background(Color(0x99000000)).windowInsetsPadding(WindowInsets.safeDrawing).padding(start = 4.dp, end = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                IconAction(AppIcons.X, t("Close"), tint = Color.White, onClick = onClose)
                Text(shown.shortName, Modifier.weight(1f).padding(horizontal = 8.dp), style = MaterialTheme.typography.titleSmall, color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis)
                IconAction(AppIcons.Save, t("Save picture"), tint = Color.White) { onSave(shown) }
                IconAction(AppIcons.Share2, t(mark("button", "Share")), tint = Color.White) { onShare(shown) }
            }
            if (message.isNotEmpty()) {
                val place = Modifier.align(Alignment.BottomCenter).windowInsetsPadding(WindowInsets.safeDrawing).padding(16.dp)
                val plate = place.clip(MaterialTheme.shapes.medium).background(palette.bgPopup).padding(horizontal = 16.dp, vertical = 12.dp)
                Text(message, plate, style = MaterialTheme.typography.bodyMedium, color = palette.fg)
            }
        }
    }

@Composable
private fun ZoomPicture(picture: PackagePicture, isCurrent: Boolean, onEnlarged: (Boolean) -> Unit) {
    var area by remember { mutableStateOf(IntSize.Zero) }
    var scale by remember { mutableFloatStateOf(1f) }
    var offset by remember { mutableStateOf(Offset.Zero) }

    /** Keeps the edges of the enlarged picture at the edges of the screen. */
    fun move(newScale: Float, change: Offset, center: Offset) {
        val next = newScale.coerceIn(1f, 8f)
        val middle = Offset(area.width / 2f, area.height / 2f)
        val moved = (offset - (center - middle)) * (next / scale) + (center - middle) + change
        val room = Size(area.width * (next - 1) / 2, area.height * (next - 1) / 2)
        offset = Offset(moved.x.coerceIn(-room.width, room.width), moved.y.coerceIn(-room.height, room.height))
        if ((scale > 1f) != (next > 1f)) onEnlarged(next > 1f)
        scale = next
    }
    if (!isCurrent && scale != 1f) {
        scale = 1f
        offset = Offset.Zero
    }
    Box(
        Modifier.fillMaxSize().onSizeChanged { area = it }
            .pointerInput(Unit) { detectTapGestures(onDoubleTap = { move(if (scale > 1f) 1f else 3f, Offset.Zero, it) }) }
            .pointerInput(Unit) {
                awaitEachGesture {
                    awaitFirstDown(requireUnconsumed = false)
                    do {
                        val event = awaitPointerEvent()
                        // One finger turns the page as long as the picture has its normal size.
                        if (event.changes.count { it.pressed } > 1 || scale > 1f) {
                            val center = event.calculateCentroid(useCurrent = false).takeIf { it != Offset.Unspecified } ?: size.toSize().center
                            move(scale * event.calculateZoom(), event.calculatePan(), center)
                            event.changes.forEach { if (it.positionChanged()) it.consume() }
                        }
                    } while (event.changes.any { it.pressed })
                }
            },
        Alignment.Center,
    ) {
        // Enlarged pictures need more points than the screen has.
        val longest = maxOf(area.width, area.height)
        if (longest > 0) {
            when (val loaded = loadPicture(picture, longest)) {
                LoadedPicture.Loading -> CircularProgressIndicator(color = Color.White)
                LoadedPicture.Unreadable -> Hint(t("Not readable"))
                is LoadedPicture.Ready -> Image(
                    loaded.bitmap,
                    picture.shortName,
                    Modifier.fillMaxSize().graphicsLayer {
                        scaleX = scale
                        scaleY = scale
                        translationX = offset.x
                        translationY = offset.y
                    },
                    contentScale = ContentScale.Fit,
                )
            }
        }
    }
}
