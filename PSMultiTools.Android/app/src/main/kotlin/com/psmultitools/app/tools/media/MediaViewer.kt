package com.psmultitools.app.tools.media

import android.view.accessibility.AccessibilityManager
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animate
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculateCentroid
import androidx.compose.foundation.gestures.calculatePan
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.layout.wrapContentWidth
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.PointerInputScope
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChanged
import androidx.compose.ui.keepScreenOn
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.coerceAtLeast
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.DialogWindowProvider
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.storage.FileActions
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.CodeText
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.IconMenu
import com.psmultitools.app.ui.IconPlate
import com.psmultitools.app.ui.JobBar
import com.psmultitools.app.ui.LinkButton
import com.psmultitools.app.ui.MenuItem
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.Text
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.indexOf
import com.psmultitools.core.ps5.FontSample
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Files on the whole screen. A swipe leads to the next one of the list. It is dark in every theme, so nothing distracts from the pictures. */
@Composable
internal fun MediaViewer(browser: MediaBrowser, tool: Tool, actions: MediaActions, onClose: () -> Unit) =
    Dialog(onClose, DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) { AppTheme(ThemeChoice.Graphite) { ViewerContent(browser, tool, actions, onClose) } }

@Composable
private fun ViewerContent(browser: MediaBrowser, tool: Tool, actions: MediaActions, onClose: () -> Unit) {
    val files = remember { browser.shown }
    val pager = rememberPagerState(files.indexOf(browser.current).coerceAtLeast(0)) { files.size }
    var hasBars by remember { mutableStateOf(true) }
    var isEnlarged by remember { mutableStateOf(false) }
    LaunchedEffect(pager) {
        snapshotFlow { pager.settledPage }.collect {
            files.getOrNull(it)?.let(browser::move)
            isEnlarged = false
        }
    }
    val item = browser.current ?: return
    val isVideo = item.view == MediaKind.Video
    // Only pictures and videos can do without the bars. All others need them for the way back.
    val areShown = hasBars || (!isVideo && item.view != MediaKind.Picture) || browser.player.error != null || browser.player.isWithoutPicture
    val isPlaying = browser.player.isPlaying
    LaunchedEffect(item, isVideo && isPlaying, hasBars) {
        if (!isVideo || !hasBars || !isPlaying) return@LaunchedEffect
        delay(3500)
        if (!isTouchExplored()) hasBars = false
    }
    LaunchedEffect(isVideo && !isPlaying) { hasBars = true }
    SystemBars(areShown)
    Box(Modifier.fillMaxSize().background(Color.Black)) {
        HorizontalPager(pager, Modifier.fillMaxSize(), key = { files[it].key }, userScrollEnabled = !isEnlarged) { page ->
            val shown = files[page]
            MediaContent(browser, shown, shown === item, Modifier.fillMaxSize(), isFullScreen = true, areShown, { hasBars = !hasBars }) { if (shown === browser.current) isEnlarged = it }
        }
        AnimatedVisibility(areShown, Modifier.align(Alignment.TopCenter), fadeIn(), fadeOut()) { ViewerBar(browser, item, files, actions, onClose) }
        JobMessage(tool, Modifier.align(Alignment.BottomCenter).windowInsetsPadding(WindowInsets.safeDrawing).padding(bottom = if (isVideo) 72.dp else 0.dp))
    }
}

@Composable
private fun ViewerBar(browser: MediaBrowser, item: MediaItem, files: List<MediaItem>, actions: MediaActions, onClose: () -> Unit) = Row(
    Modifier.fillMaxWidth().background(Brush.verticalGradient(listOf(Color(0xCC000000), Color(0x99000000), Color.Transparent)))
        .windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Top + WindowInsetsSides.Horizontal)).padding(start = 4.dp, end = 4.dp, bottom = 12.dp),
    Arrangement.spacedBy(2.dp),
    Alignment.CenterVertically,
) {
    IconAction(AppIcons.ArrowLeft, t("Back"), onClick = onClose)
    Column(Modifier.weight(1f).padding(horizontal = 4.dp)) {
        Text(item.name, style = MaterialTheme.typography.titleSmall, color = palette.fg, maxLines = 1, overflow = TextOverflow.MiddleEllipsis)
        val place = if (files.size > 1) "${files.indexOf(item) + 1} / ${files.size}" else ""
        Hint(Texts.listOf(listOf(place, browser.detailOf(item)).filter { it.isNotEmpty() }), maxLines = 1)
    }
    FileButtons(item, actions)
}

@Composable
private fun FileButtons(item: MediaItem, actions: MediaActions) {
    IconAction(AppIcons.Share2, t(mark("button", "Share"))) { actions.share(listOf(item)) }
    val saves = actions.savesOf(item)
    if (saves.size == 1) {
        IconAction(AppIcons.Save, saves[0].label, onClick = saves[0].run)
    } else {
        IconMenu(AppIcons.Save, t("Save")) { close -> saves.forEach { MenuItem(it.label, AppIcons.Save) { close(); it.run() } } }
    }
}

/** The open file beside the list. */
@Composable
internal fun MediaPane(browser: MediaBrowser, actions: MediaActions, modifier: Modifier) {
    val shape = MaterialTheme.shapes.large
    Column(modifier.fillMaxHeight().clip(shape).background(palette.bgCard).border(1.dp, palette.line, shape), Arrangement.Center) {
        val item = browser.current
        if (item == null) {
            Hint(t("Choose a file from the list."), Modifier.fillMaxWidth().padding(24.dp).wrapContentWidth())
            return@Column
        }
        Box(Modifier.weight(1f).fillMaxWidth().background(palette.bgSunken)) {
            // The viewer has the video while it is open.
            if (!browser.isFullScreen) key(item.key) { MediaContent(browser, item, true, Modifier.fillMaxSize(), isFullScreen = false, true, { browser.isFullScreen = true }) {} }
        }
        Column(Modifier.padding(start = 16.dp, end = 4.dp, top = 8.dp, bottom = 2.dp)) {
            Text(item.name, Modifier.padding(end = 12.dp), style = MaterialTheme.typography.titleSmall, color = palette.fg, maxLines = 1, overflow = TextOverflow.MiddleEllipsis)
            Row(verticalAlignment = Alignment.CenterVertically) {
                Hint(browser.detailOf(item), Modifier.weight(1f), maxLines = 2)
                FileButtons(item, actions)
                IconAction(AppIcons.Maximize, t("Full screen")) { browser.isFullScreen = true }
            }
        }
    }
}

/**
 * One file in the space that there is.
 * @param isCurrent False for the neighbors during a swipe. They do not play.
 * @param hasBars False hides the controls of a video.
 */
@Composable
private fun MediaContent(browser: MediaBrowser, item: MediaItem, isCurrent: Boolean, modifier: Modifier, isFullScreen: Boolean, hasBars: Boolean, onTap: () -> Unit, onEnlarged: (Boolean) -> Unit) = when (item.view) {
    MediaKind.Picture -> PictureContent(browser, item, isCurrent, modifier, isFullScreen, onTap, onEnlarged)
    MediaKind.Video -> VideoContent(browser, item, isCurrent, modifier, isFullScreen, hasBars, onTap)
    MediaKind.Sound -> SoundContent(browser, item, isCurrent, modifier.belowBar(isFullScreen))
    MediaKind.Font -> FontContent(item, modifier.belowBar(isFullScreen))
    MediaKind.Text, MediaKind.Other -> TextContent(item, modifier.belowBar(isFullScreen))
}

@Composable
private fun Modifier.belowBar(isFullScreen: Boolean): Modifier = if (isFullScreen) windowInsetsPadding(WindowInsets.safeDrawing).padding(top = 60.dp) else this

@Composable
private fun PictureContent(browser: MediaBrowser, item: MediaItem, isCurrent: Boolean, modifier: Modifier, canZoom: Boolean, onTap: () -> Unit, onEnlarged: (Boolean) -> Unit) {
    var area by remember { mutableStateOf(IntSize.Zero) }
    val zoom = remember { ZoomState() }
    val scope = rememberCoroutineScope()
    val side = maxOf(area.width, area.height)
    // Only an enlarged picture needs the details that are too small for the screen.
    val wanted = if (zoom.scale > 1.2f) maxOf(side, ENLARGED) else side
    val loaded = if (side == 0) null else loaded(item.key, wanted) { item.picture(wanted) }
    val picture = loaded?.value
    LaunchedEffect(picture) { if (picture != null) browser.pictureSizes[item.key] = picture.sizeText }
    LaunchedEffect(isCurrent) { if (!isCurrent) zoom.reset() }
    LaunchedEffect(zoom.scale > 1f) { onEnlarged(zoom.scale > 1f) }
    val gestures = if (!canZoom) Modifier else Modifier.pointerInput(Unit) { zoom.follow(this) }
    Box(
        modifier.clipToBounds().onSizeChanged { area = it }.then(gestures).pointerInput(canZoom) {
            detectTapGestures(onDoubleTap = if (canZoom) ({ scope.launch { zoom.toggle(it) } }) else null) { onTap() }
        }.semantics { onClick { onTap(); true } },
        Alignment.Center,
    ) {
        val shown = picture?.bitmap ?: browser.thumbnails.find(item)
        if (shown == null) {
            if (loaded?.error == null) Waiting() else Failure(loaded.error, item)
            return@Box
        }
        val width = picture?.width ?: shown.width
        val height = picture?.height ?: shown.height
        // Small icons do not have to fill the screen.
        val factor = minOf(area.width.toFloat() / width, area.height.toFloat() / height, if (picture == null && maxOf(width, height) >= 256) Float.MAX_VALUE else 3 * LocalDensity.current.density)
        zoom.area = area
        zoom.picture = Size(width * factor, height * factor)
        zoom.most = maxOf(4f, 6 / factor)
        val size = with(LocalDensity.current) { DpSize((width * factor).toDp(), (height * factor).toDp()) }
        Image(
            shown,
            item.name,
            Modifier.requiredSize(size).graphicsLayer {
                scaleX = zoom.scale
                scaleY = zoom.scale
                translationX = zoom.offset.x
                translationY = zoom.offset.y
            }.background(if (shown.hasAlpha) groundOf(shown) else Color.Transparent),
            contentScale = ContentScale.FillBounds,
            // Single pixels stay sharp when they are large enough to see.
            filterQuality = if (factor * zoom.scale * width / shown.width >= 4) FilterQuality.None else FilterQuality.Medium,
        )
    }
}

/** Size and place of an enlarged picture. */
private class ZoomState {
    var scale by mutableFloatStateOf(1f)
        private set
    var offset by mutableStateOf(Offset.Zero)
        private set

    /** The space on the screen, and the size of the picture in it before the user enlarges it. */
    var area = IntSize.Zero
    var picture = Size.Zero
    var most = 8f

    fun reset() {
        scale = 1f
        offset = Offset.Zero
    }

    /** Two fingers change the size, and one finger moves an enlarged picture. */
    suspend fun follow(scope: PointerInputScope) = scope.awaitEachGesture {
        awaitFirstDown(requireUnconsumed = false)
        do {
            val event = awaitPointerEvent()
            // One finger turns the page as long as the picture has its normal size.
            if (event.changes.count { it.pressed } > 1 || scale > 1f) {
                val center = event.calculateCentroid(useCurrent = false)
                if (center != Offset.Unspecified) change(scale * event.calculateZoom(), event.calculatePan(), center)
                event.changes.forEach { if (it.positionChanged()) it.consume() }
            }
        } while (event.changes.any { it.pressed })
    }

    /** A double tap enlarges the place under the finger. The next one shows the whole picture again. */
    suspend fun toggle(place: Offset) {
        val from = scale
        val to = if (scale > 1f) 1f else minOf(3f, most)
        animate(0f, 1f, animationSpec = tween(220)) { part, _ -> change(from + (to - from) * part, Offset.Zero, place) }
    }

    private fun change(wanted: Float, move: Offset, center: Offset) {
        val next = wanted.coerceIn(1f, most)
        val fromMiddle = center - Offset(area.width / 2f, area.height / 2f)
        val moved = (offset - fromMiddle) * (next / scale) + fromMiddle + move
        // The edges of the picture stay at the edges of the screen.
        val x = maxOf(0f, (picture.width * next - area.width) / 2)
        val y = maxOf(0f, (picture.height * next - area.height) / 2)
        offset = Offset(moved.x.coerceIn(-x, x), moved.y.coerceIn(-y, y))
        scale = next
    }
}

@Composable
private fun VideoContent(browser: MediaBrowser, item: MediaItem, isCurrent: Boolean, modifier: Modifier, isFullScreen: Boolean, hasBars: Boolean, onTap: () -> Unit) {
    val player = browser.player
    val isOpen = isCurrent && player.item?.key == item.key
    val poster = loaded(item.key) { item.picture(POSTER) }?.value
    val label = if (isFullScreen) t("Show or hide the controls") else t("Full screen")
    val sizeText = poster?.sizeText ?: player.videoSize?.takeIf { isOpen }?.let { t("{0} x {1} pixels", it.width, it.height) }
    LaunchedEffect(sizeText) { if (sizeText != null) browser.pictureSizes[item.key] = sizeText }
    BoxWithConstraints(modifier.background(Color.Black).clickable(remember { MutableInteractionSource() }, null, onClickLabel = label, onClick = onTap), Alignment.Center) {
        val still = poster?.bitmap ?: browser.thumbnails.find(item)
        val size = player.videoSize.takeIf { isOpen } ?: still?.let { IntSize(it.width, it.height) } ?: IntSize(16, 9)
        val frame = if (maxWidth / maxHeight > size.width.toFloat() / size.height) Modifier.fillMaxHeight() else Modifier.fillMaxWidth()
        Box(frame.aspectRatio(size.width.toFloat() / size.height)) {
            if (isOpen) key(item.key) { AndroidView(player.screen::createView, Modifier.fillMaxSize()) }
            if (still != null && !(isOpen && player.screen.hasPicture)) Image(still, null, Modifier.fillMaxSize(), contentScale = ContentScale.FillBounds)
        }
        if (!isOpen) return@BoxWithConstraints
        val problem = player.error ?: if (player.isWithoutPicture) t("This device cannot show the picture of this video.") else null
        // The area of a video is black in every theme.
        if (problem != null) AppTheme(ThemeChoice.Graphite) { Failure(problem, item) }
        if (player.error != null) return@BoxWithConstraints
        if (player.isPlaying) Box(Modifier.keepScreenOn())
        AppTheme(ThemeChoice.Graphite) {
            AnimatedVisibility(hasBars, Modifier.align(Alignment.BottomCenter), fadeIn(), fadeOut()) {
                val bar = Modifier.fillMaxWidth().background(Brush.verticalGradient(listOf(Color.Transparent, Color(0xB3000000), Color(0xCC000000))))
                Row((if (isFullScreen) bar.windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Bottom + WindowInsetsSides.Horizontal)) else bar).padding(start = 8.dp, end = 4.dp, top = 16.dp, bottom = 6.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
                    PlayButton(player, 48.dp)
                    Timeline(player, 28.dp, Modifier.weight(1f))
                    RepeatButton(player)
                }
            }
        }
    }
}

@Composable
private fun SoundContent(browser: MediaBrowser, item: MediaItem, isCurrent: Boolean, modifier: Modifier) = BoxWithConstraints(modifier, Alignment.Center) {
    val player = browser.player
    val isOpen = isCurrent && player.item?.key == item.key
    // Phones that lie on their side have no room for the symbol.
    val isHigh = maxHeight >= 330.dp
    Column(Modifier.widthIn(max = 520.dp).fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 12.dp), Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally) {
        if (isHigh) IconPlate(AppIcons.FileMusic, palette.accentText, palette.accentSoft, 96.dp)
        if (!isOpen) return@Column
        val error = player.error
        if (error != null) {
            Failure(error, item)
            return@Column
        }
        player.info?.let { Hint(it.toString(), maxLines = 3) }
        Timeline(player, if (player.wave == null) 32.dp else if (isHigh) 72.dp else 48.dp)
        PlayerButtons(player)
    }
}

/** Sample text in the font of a file. */
@Composable
private fun FontContent(item: MediaItem, modifier: Modifier) = BoxWithConstraints(modifier, Alignment.Center) {
    val loaded = loaded(item.key) { item.font() }
    val font = loaded?.value
    if (font == null) {
        if (loaded == null) Waiting() else Failure(loaded.error.orEmpty(), item)
        return@BoxWithConstraints
    }
    val family = remember(font) { FontFamily(font.typeface) }
    val factor = if (maxWidth < 420.dp) 0.38f else 0.55f
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 16.dp), Arrangement.spacedBy(14.dp)) {
        Text(font.name, style = MaterialTheme.typography.titleMedium, color = palette.fg)
        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
            FontSample.lines.forEach { (text, size) -> Text(text, fontFamily = family, fontSize = (size * factor).sp, color = palette.fg, style = TextStyle.Default) }
        }
    }
}

@Composable
private fun TextContent(item: MediaItem, modifier: Modifier) = Box(modifier, Alignment.Center) {
    val loaded = loaded(item.key) { item.text().let { it.note to linesOf(it.text) } }
    val content = loaded?.value
    when {
        loaded == null -> Waiting()
        content == null -> Failure(loaded.error.orEmpty(), item)
        content.second.isEmpty() -> Failure(content.first, item)
        else -> CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
            SelectionContainer { LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(16.dp)) { items(content.second) { CodeText(it, palette.fg) } } }
        }
    }
}

/** Files without line breaks would become one line that takes seconds to draw. */
private fun linesOf(text: String): List<String> = if (text.isBlank()) emptyList() else text.lineSequence().flatMap { if (it.length <= 1000) sequenceOf(it) else it.chunkedSequence(1000) }.toList()

@Composable
private fun Waiting() = CircularProgressIndicator(Modifier.size(36.dp), palette.accent)

/** Why the app cannot show a file. Another app may know it. */
@Composable
private fun Failure(reason: String, item: MediaItem) = Column(Modifier.padding(24.dp), Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally) {
    Icon(item.view.icon, null, Modifier.size(40.dp), palette.fgMuted)
    Text(reason, style = MaterialTheme.typography.bodyMedium, color = palette.fgDim, textAlign = TextAlign.Center)
    val file = item.file
    if (file != null && !item.isTexture && !item.isAtrac9) SecondaryButton(t("Open with"), AppIcons.ExternalLink) { FileActions.openWith(file) }
}

/** Progress and result of a job in front of the files, for places where the cards of the page are not visible. */
@Composable
internal fun JobMessage(tool: Tool, modifier: Modifier) {
    val job = tool.job
    val result = tool.result
    val old = remember { result }
    var isHidden by remember(result) { mutableStateOf(false) }
    LaunchedEffect(result) {
        if (result == null || result.state != ResultState.Good) return@LaunchedEffect
        delay(5000)
        isHidden = true
    }
    val isActive = job != null && job.isActive
    if (!isActive && (result == null || result === old || isHidden || result.message.isEmpty())) return
    AppCard(modifier.widthIn(max = 560.dp).padding(12.dp).shadow(8.dp, MaterialTheme.shapes.large), PaddingValues(start = 16.dp, end = 6.dp, top = 8.dp, bottom = 8.dp), 6.dp) {
        Row(Modifier.semantics { liveRegion = LiveRegionMode.Polite }, Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
            Text(if (isActive) job.title else result?.message.orEmpty(), Modifier.weight(1f).padding(vertical = 6.dp), style = MaterialTheme.typography.bodyMedium, color = palette.fg)
            if (isActive) {
                LinkButton(t("Cancel"), enabled = !job.isStopping, onClick = tool::cancel)
            } else {
                result?.files?.firstOrNull()?.let { file -> LinkButton(t("Open folder")) { FileActions.showFolder(file) } }
                IconAction(AppIcons.X, t("Close")) { isHidden = true }
            }
        }
        if (isActive) JobBar(job.progress.fraction, Modifier.padding(end = 10.dp, bottom = 6.dp))
    }
}

/** Hides the bars of the system together with the ones of the viewer. */
@Composable
private fun SystemBars(areShown: Boolean) {
    val view = LocalView.current
    val window = (view.parent as? DialogWindowProvider)?.window ?: return
    LaunchedEffect(window, areShown) {
        val bars = WindowCompat.getInsetsController(window, view)
        bars.isAppearanceLightStatusBars = false
        bars.isAppearanceLightNavigationBars = false
        bars.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        if (areShown) bars.show(WindowInsetsCompat.Type.systemBars()) else bars.hide(WindowInsetsCompat.Type.systemBars())
    }
}

/** True for people who hear what is on the screen. Controls must not disappear for them. */
private fun isTouchExplored(): Boolean = AppHost.context.getSystemService(AccessibilityManager::class.java).isTouchExplorationEnabled

/** What a worker thread has read, or the reason why it could not. */
private class Loaded<T>(val value: T?, val error: String?)

/** Only few files at a time, because large pictures need much memory. */
private val readers = Dispatchers.IO.limitedParallelism(2)

/** Null until the app has read the file. After a change of the size the old content stays until the new one is ready. */
@Composable
private fun <T : Any> loaded(key: String, size: Int = 0, read: () -> T): Loaded<T>? {
    val state = produceState<Loaded<T>?>(null, key, size) {
        val next: Loaded<T> = withContext(readers) {
            try {
                Loaded(read(), null)
            } catch (error: Exception) {
                Loaded(null, describe(error))
            } catch (error: OutOfMemoryError) {
                Loaded(null, describe(error))
            }
        }
        // An enlarged picture that does not fit into the memory stays as it is.
        if (next.value != null || value?.value == null) value = next
    }
    return state.value
}

/** Longest side of an enlarged picture in pixels. */
private const val ENLARGED = 4096
private const val POSTER = 1280
