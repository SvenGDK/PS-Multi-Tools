package com.psmultitools.app.shell

import androidx.activity.ComponentActivity
import androidx.activity.compose.LocalActivity
import androidx.compose.animation.ContentTransform
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Badge
import androidx.compose.material3.BadgedBox
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.LocalTextStyle
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationBarItemDefaults
import androidx.compose.material3.NavigationRailItem
import androidx.compose.material3.NavigationRailItemDefaults
import androidx.compose.material3.PlainTooltip
import androidx.compose.material3.Snackbar
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.TooltipAnchorPosition
import androidx.compose.material3.TooltipBox
import androidx.compose.material3.TooltipDefaults
import androidx.compose.material3.VerticalDivider
import androidx.compose.material3.rememberTooltipState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.key
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.navigation3.runtime.NavEntry
import androidx.navigation3.runtime.rememberSaveableStateHolderNavEntryDecorator
import androidx.navigation3.ui.NavDisplay
import com.psmultitools.app.AppHost
import com.psmultitools.app.R
import com.psmultitools.app.pages.AboutPage
import com.psmultitools.app.pages.ActivityPage
import com.psmultitools.app.pages.ConsolePage
import com.psmultitools.app.pages.DownloadsPage
import com.psmultitools.app.pages.GuidesPage
import com.psmultitools.app.pages.HomePage
import com.psmultitools.app.pages.LicensePage
import com.psmultitools.app.pages.SearchPage
import com.psmultitools.app.pages.SettingsPage
import com.psmultitools.app.pages.ToolsPage
import com.psmultitools.app.theme.*
import com.psmultitools.app.ui.ConsoleSearchSheet
import com.psmultitools.app.ui.DialogHost
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.LocalPageWidth
import com.psmultitools.app.ui.PickerHost
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.atMost
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/** Everything that the app draws. */
@Composable
fun AppScreen() {
    AppTheme(AppHost.settings.current.theme) {
        SystemBars(palette.isDark)
        // After a change of the language, every text has to be read again.
        key(AppHost.textVersion) {
            CompositionLocalProvider(LocalLayoutDirection provides if (Texts.current.isRightToLeft) LayoutDirection.Rtl else LayoutDirection.Ltr) {
                Box(Modifier.fillMaxSize().background(palette.background).opensDroppedFiles()) {
                    Shell()
                    DialogHost(AppHost.dialogs)
                    PickerHost(AppHost.pickers)
                    ConsoleSearchSheet()
                }
            }
        }
    }
}

@Composable
private fun SystemBars(isDark: Boolean) {
    val activity = LocalActivity.current as? ComponentActivity
    LaunchedEffect(isDark) { activity?.styleSystemBars() }
}

@Composable
private fun Shell() {
    BoxWithConstraints(Modifier.windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Horizontal))) {
        // The scope of the box keeps its values in dp when only the display size in the settings changes, so they are calculated here.
        val density = LocalDensity.current
        val width = with(density) { constraints.maxWidth.toDp() }
        val height = with(density) { constraints.maxHeight.toDp() }
        // A rail on the side for tablets, unfolded phones and phones that lie on their side.
        val hasRail = width >= 600.dp || height < 480.dp
        val hasBar = !hasRail && AppHost.navigator.current in Navigator.mainPages
        Row(Modifier.fillMaxSize()) {
            if (hasRail) SideRail()
            CompositionLocalProvider(LocalPageWidth provides if (hasRail) width - RAIL else width) {
                Column(Modifier.weight(1f)) {
                    Box(Modifier.weight(1f).then(if (hasBar) Modifier.consumeWindowInsets(WindowInsets.navigationBars) else Modifier)) {
                        Pages()
                        SnackbarHost(AppHost.snackbars, Modifier.align(Alignment.BottomCenter).imePadding().then(if (hasBar) Modifier else Modifier.navigationBarsPadding())) { data ->
                            Snackbar(data, shape = MaterialTheme.shapes.medium, containerColor = palette.bgPopup, contentColor = palette.fg, actionColor = palette.accentText, dismissActionContentColor = palette.fgDim)
                        }
                    }
                    if (hasBar) BottomBar()
                }
            }
        }
    }
}

private val RAIL = 84.dp

@Composable
private fun Pages() {
    val navigator = AppHost.navigator
    NavDisplay(
        backStack = navigator.stack,
        onBack = navigator::back,
        entryDecorators = listOf(rememberSaveableStateHolderNavEntryDecorator()),
        transitionSpec = { slide(1) },
        popTransitionSpec = { slide(-1) },
        predictivePopTransitionSpec = { slide(-1) },
        entryProvider = { page -> NavEntry(page) { PageContent(page) } },
    )
}

/** Pages move a little to the side and fade, so the direction is visible without a long wait. */
private fun slide(direction: Int): ContentTransform =
    (fadeIn(tween(180, 40)) + slideInHorizontally(tween(220)) { direction * it / 12 }) togetherWith (fadeOut(tween(90)) + slideOutHorizontally(tween(220)) { -direction * it / 12 })

@Composable
private fun PageContent(page: Page) {
    when (page) {
        Page.Home -> HomePage()
        Page.Tools -> ToolsPage()
        Page.Downloads -> DownloadsPage()
        Page.Activity -> ActivityPage()
        Page.Search -> SearchPage()
        Page.Settings -> SettingsPage()
        Page.About -> AboutPage()
        is Page.License -> LicensePage(page.name)
        is Page.Console -> ConsolePage(page.id)
        is Page.Guides -> GuidesPage(page.id)
        is Page.Tool -> ToolContent(page.id)
    }
}

@Composable
private fun ToolContent(id: String) {
    val info = AppHost.tools.find(id) ?: return
    val tool = AppHost.tools.page(info)
    LifecycleResumeEffect(tool) {
        tool.onShown()
        onPauseOrDispose { tool.onHidden() }
    }
    tool.Page()
}

private class MenuEntry(val page: Page, val icon: ImageVector, val label: String)

@Composable
private fun menu() = listOf(
    MenuEntry(Page.Home, AppIcons.House, t("Home")),
    MenuEntry(Page.Tools, AppIcons.Wrench, t("Tools")),
    MenuEntry(Page.Downloads, AppIcons.Download, t("Downloads")),
    MenuEntry(Page.Activity, AppIcons.Activity, t("Activity")),
)

@Composable
private fun MenuIcon(entry: MenuEntry) {
    val running = if (entry.page == Page.Activity) AppHost.jobs.running.size else 0
    BadgedBox({ if (running > 0) Badge(containerColor = palette.accent, contentColor = palette.fgOnAccent) { Text(running.toString()) } }) { Icon(entry.icon, null, Modifier.size(23.dp)) }
}

@Composable
private fun BottomBar() {
    Column {
        HorizontalDivider(color = palette.line)
        NavigationBar(containerColor = palette.bgSide, tonalElevation = 0.dp) {
            menu().forEach { entry ->
                NavigationBarItem(
                    AppHost.navigator.main == entry.page,
                    { AppHost.navigator.openMain(entry.page) },
                    { MenuIcon(entry) },
                    label = { MenuLabel(entry) },
                    colors = NavigationBarItemDefaults.colors(palette.accentText, palette.fg, palette.accentSoft, palette.fgDim, palette.fgDim),
                )
            }
        }
    }
}

/** Long words such as "Téléchargements" get smaller letters instead of losing their end. */
@Composable
private fun MenuLabel(entry: MenuEntry) {
    val style = LocalTextStyle.current.atMost(14.dp)
    val smallest = with(LocalDensity.current) { 9.dp.toSp() }
    androidx.compose.material3.Text(entry.label, autoSize = TextAutoSize.StepBased(smallest, style.fontSize, 0.25.sp), maxLines = 1, overflow = TextOverflow.Ellipsis, style = style)
}

@Composable
private fun SideRail() {
    Row(Modifier.width(RAIL).fillMaxHeight().background(palette.bgSide)) {
        BoxWithConstraints(Modifier.weight(1f).windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Vertical))) {
            // A phone on its side only has room for the icons.
            val hasLabels = maxHeight >= 450.dp
            Column(Modifier.fillMaxSize().padding(vertical = if (hasLabels) 10.dp else 4.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                if (hasLabels) Icon(painterResource(R.drawable.logo), null, Modifier.padding(top = 8.dp, bottom = 18.dp).width(48.dp).height(30.dp), Color.Unspecified)
                Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()), Arrangement.spacedBy(if (hasLabels) 6.dp else 0.dp), Alignment.CenterHorizontally) {
                    menu().forEach { entry ->
                        val isSelected = AppHost.navigator.main == entry.page && !AppHost.navigator.current.isOfSettings
                        if (hasLabels) {
                            NavigationRailItem(
                                isSelected,
                                { AppHost.navigator.openMain(entry.page) },
                                { MenuIcon(entry) },
                                label = { MenuLabel(entry) },
                                colors = NavigationRailItemDefaults.colors(palette.accentText, palette.fg, palette.accentSoft, palette.fgDim, palette.fgDim),
                            )
                        } else {
                            RailIcon(entry, isSelected)
                        }
                    }
                }
                IconAction(AppIcons.Search, t("Search")) { AppHost.navigator.open(Page.Search) }
                IconAction(AppIcons.Settings, t("Settings"), tint = if (AppHost.navigator.current.isOfSettings) palette.accentText else palette.fgDim) { AppHost.navigator.open(Page.Settings) }
            }
        }
        VerticalDivider(color = palette.line)
    }
}

/** An entry of the rail without its text, which appears after a long press. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun RailIcon(entry: MenuEntry, isSelected: Boolean) {
    TooltipBox(
        TooltipDefaults.rememberTooltipPositionProvider(TooltipAnchorPosition.Above),
        tooltip = { PlainTooltip { Text(entry.label) } },
        state = rememberTooltipState(),
    ) {
        Box(Modifier.width(60.dp).height(48.dp).clip(CircleShape).selectable(isSelected, role = Role.Tab) { AppHost.navigator.openMain(entry.page) }.semantics { contentDescription = entry.label }, Alignment.Center) {
            Box(Modifier.width(52.dp).height(34.dp).background(if (isSelected) palette.accentSoft else Color.Transparent, CircleShape), Alignment.Center) {
                CompositionLocalProvider(LocalContentColor provides if (isSelected) palette.accentText else palette.fgDim) { MenuIcon(entry) }
            }
        }
    }
}
