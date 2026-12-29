package com.psmultitools.app.ui

import androidx.compose.material3.LocalTextStyle
import androidx.compose.runtime.Composable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import com.psmultitools.core.text.Texts

/** True when the user has chosen clearly larger letters in the settings of the system. Fields and tiles then get rows of their own. */
val hasLargeText: Boolean
    @Composable @ReadOnlyComposable get() = LocalDensity.current.fontScale > 1.4f

/** The style with letters that grow with the setting of the system, but only up to a limit. For places that cannot grow, such as the bar with the main pages. */
@Composable
fun TextStyle.atMost(limit: Dp): TextStyle = with(LocalDensity.current) { if (fontSize.toDp() <= limit) this@atMost else copy(fontSize = limit.toSp(), lineHeight = (limit * 1.3f).toSp()) }

/**
 * The text of Material 3 for all pages. In languages that run from right to left, it keeps the order of values such as "5.00 MB" and "Game [SLES-01234]".
 * Long words may break after a hyphen. [isExact] is for texts that the user can select and copy: They have no hidden break points.
 */
@Composable
fun Text(
    text: String,
    modifier: Modifier = Modifier,
    color: Color = Color.Unspecified,
    fontSize: TextUnit = TextUnit.Unspecified,
    fontWeight: FontWeight? = null,
    fontFamily: FontFamily? = null,
    textAlign: TextAlign? = null,
    lineHeight: TextUnit = TextUnit.Unspecified,
    overflow: TextOverflow = TextOverflow.Clip,
    softWrap: Boolean = true,
    maxLines: Int = Int.MAX_VALUE,
    minLines: Int = 1,
    style: TextStyle = LocalTextStyle.current,
    isExact: Boolean = false,
) = androidx.compose.material3.Text(
    Texts.inOrder(if (isExact) text else Texts.withBreaks(text)),
    modifier,
    color,
    fontSize = fontSize,
    fontWeight = fontWeight,
    fontFamily = fontFamily,
    textAlign = textAlign,
    lineHeight = lineHeight,
    overflow = overflow,
    softWrap = softWrap,
    maxLines = maxLines,
    minLines = minLines,
    style = style,
)
