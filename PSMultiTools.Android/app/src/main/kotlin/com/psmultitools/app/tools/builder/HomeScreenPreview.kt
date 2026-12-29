package com.psmultitools.app.tools.builder

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.produceState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.psmultitools.app.theme.*
import com.psmultitools.app.ui.Text
import com.psmultitools.core.text.Dates
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.coroutines.delay

/** How the home screen of the console shows a shortcut. It is dark in every theme, like on the console. A tap on the icon or the background changes the picture. */
@Composable
internal fun HomeScreenPreview(form: ShortcutForm, icon: ImageBitmap?, background: ImageBitmap?, enabled: Boolean, onIcon: () -> Unit, onBackground: () -> Unit) {
    val shape = MaterialTheme.shapes.medium
    BoxWithConstraints(Modifier.fillMaxWidth().aspectRatio(16f / 9).background(palette.line, shape).padding(1.dp).clip(shape).background(Color.Black)) {
        // All sizes belong to a screen with 800 x 450. Its texts do not grow with the letters of the page.
        val unit = maxWidth / 800
        if (background != null) Image(background, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
        val pick = Modifier.clickable(enabled, role = Role.Button, onClick = onBackground).semantics { contentDescription = t("Choose the background") }
        Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.28f)).then(pick))
        Column(Modifier.fillMaxSize().padding(horizontal = unit * 44, vertical = unit * 26)) {
            Row(Modifier.fillMaxWidth().clearAndSetSemantics {}, Arrangement.spacedBy(unit * 26)) {
                ScreenText(t(mark("area of the PS5 home screen", "Games")), unit * 19, Modifier.alpha(if (form.isMedia) 0.55f else 1f))
                ScreenText(t(mark("area of the PS5 home screen", "Media")), unit * 19, Modifier.alpha(if (form.isMedia) 1f else 0.55f))
                Spacer(Modifier.weight(1f))
                ScreenText(rememberTime(), unit * 19, weight = FontWeight.Normal)
            }
            val title = form.title.trim().ifEmpty { t("No title") }
            Row(Modifier.padding(top = unit * 26), Arrangement.spacedBy(unit * 14)) {
                val iconShape = RoundedCornerShape(unit * 15)
                Box(
                    Modifier.size(unit * 118).clip(iconShape).background(Color.White.copy(alpha = 0.19f)).border(maxOf(unit * 2, 1.dp), Color.White, iconShape)
                        .clickable(enabled, role = Role.Button, onClick = onIcon).semantics { contentDescription = t("Choose the icon") },
                    Alignment.Center,
                ) {
                    if (icon == null) Icon(AppIcons.Image, null, Modifier.size(unit * 36), Color.White) else Image(icon, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
                }
                ScreenText(title, unit * 17, Modifier.weight(1f, fill = false).align(Alignment.Bottom).padding(bottom = unit * 4).clearAndSetSemantics {}, FontWeight.Normal)
                for (alpha in listOf(0.16f, 0.11f)) Box(Modifier.size(unit * 84).clip(RoundedCornerShape(unit * 12)).background(Color.White.copy(alpha = alpha)))
            }
            Spacer(Modifier.weight(1f))
            ScreenText(title, unit * 33, Modifier.clearAndSetSemantics {})
            Box(Modifier.padding(top = unit * 16).clip(CircleShape).background(Color.White).padding(horizontal = unit * 42, vertical = unit * 10).clearAndSetSemantics {}) {
                ScreenText(if (form.isMedia) t("Launch") else t("Play Game"), unit * 16, color = Color.Black)
            }
        }
    }
}

@Composable
private fun ScreenText(text: String, height: Dp, modifier: Modifier = Modifier, weight: FontWeight = FontWeight.SemiBold, color: Color = Color.White) {
    val size = with(LocalDensity.current) { height.toSp() }
    Text(text, modifier, color, size, weight, lineHeight = size * 1.3f, maxLines = 1, overflow = TextOverflow.Ellipsis)
}

/** The current time, which changes with every minute. */
@Composable
private fun rememberTime(): String = produceState(Dates.time()) {
    while (true) {
        delay(MINUTE - System.currentTimeMillis() % MINUTE)
        value = Dates.time()
    }
}.value

private const val MINUTE = 60_000L
