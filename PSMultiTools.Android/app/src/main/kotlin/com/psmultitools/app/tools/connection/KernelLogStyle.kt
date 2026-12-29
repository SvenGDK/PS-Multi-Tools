package com.psmultitools.app.tools.connection

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.psmultitools.app.AppHost
import com.psmultitools.app.theme.*
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.BottomSheet
import com.psmultitools.app.ui.Chip
import com.psmultitools.app.ui.ChipChoice
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.LinkButton
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.Section
import com.psmultitools.app.ui.SwitchRow
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.TextInput
import com.psmultitools.app.ui.flush
import com.psmultitools.core.ps5.KernelLog
import com.psmultitools.core.ps5.LogRule
import com.psmultitools.core.ps5.LogRules
import com.psmultitools.core.text.t
import java.util.Locale

/** Text size, colors and colored words of the kernel log. The settings keep them. */
internal class LogStyle {
    var rules by mutableStateOf(LogRules.parse(AppHost.settings.value(RULES)))
        private set
    var size by mutableIntStateOf(AppHost.settings.value(SIZE)?.toIntOrNull()?.takeIf { it in KernelLog.fontSizes } ?: 12)
        private set
    var wraps by mutableStateOf(AppHost.settings.value(WRAP) != "false")
        private set

    /** Null: the color of the theme. */
    var textColor by mutableStateOf(AppHost.settings.value(TEXT)?.let { LogRules.colorOf(it) })
        private set
    var backColor by mutableStateOf(AppHost.settings.value(BACK)?.let { LogRules.colorOf(it) })
        private set

    fun changeRules(value: LogRules) {
        rules = value
        AppHost.settings.setValue(RULES, if (value.rules.isEmpty()) null else value.toJson())
    }

    /** Colors a word, or takes its color away. */
    fun toggle(word: String) = changeRules(if (hasColor(word)) rules.minus(word) else rules.plus(word, rules.nextColor))

    fun hasColor(word: String): Boolean = rules.rules.any { it.word == word }

    fun changeSize(value: Int) {
        size = value
        AppHost.settings.setValue(SIZE, value.toString())
    }

    fun changeWrap(value: Boolean) {
        wraps = value
        AppHost.settings.setValue(WRAP, if (value) null else "false")
    }

    fun changeText(color: Int?) {
        textColor = color
        AppHost.settings.setValue(TEXT, color?.let(::codeOf))
    }

    fun changeBack(color: Int?) {
        backColor = color
        AppHost.settings.setValue(BACK, color?.let(::codeOf))
    }

    @Composable
    fun font(): TextStyle {
        val color = textColor?.let { Color(it) } ?: palette.fgDim
        return remember(size, color) { TextStyle(color, size.sp, fontFamily = FontFamily.Monospace, lineHeight = (size * 1.4f).sp) }
    }

    private companion object {
        const val RULES = "ps5.log.rules"
        const val SIZE = "ps5.log.size"
        const val WRAP = "ps5.log.wrap"
        const val TEXT = "ps5.log.text"
        const val BACK = "ps5.log.back"
    }
}

/** A color that the user is about to change. */
private class ColorChoice(val current: Int?, val use: (Int) -> Unit)

/** The colors that the user can choose with a tap: bright ones for words, dark and pale ones for text and background. */
private val COLORS = LogRules.palette + listOf(0x000000, 0x1B1F27, 0x0E2233, 0x10291C, 0x5B6472, 0xC9CFDA, 0xFFFFFF, 0xFBF3DC).map { it or OPAQUE }

private const val OPAQUE = 0xFF shl 24

private fun codeOf(color: Int): String = "#%06X".format(Locale.ROOT, color and 0xFFFFFF)

/** A line of the log with its colored words. */
internal fun paint(line: String, rules: LogRules): AnnotatedString {
    val parts = rules.colorsIn(line)
    if (parts.isEmpty()) return AnnotatedString(line)
    return buildAnnotatedString {
        append(line)
        parts.forEach { addStyle(SpanStyle(Color(it.color)), it.start, it.end) }
    }
}

/** The settings for the look of the log. */
@Composable
internal fun LogOptions(style: LogStyle, hidesPriority: Boolean, onHidePriority: (Boolean) -> Unit) {
    var choice by remember { mutableStateOf<ColorChoice?>(null) }
    ColoredWords(style) { choice = it }
    Section(t("Font size")) {
        ChipChoice(style.size, KernelLog.fontSizes, style::changeSize) { it.toString() }
        SwitchRow(style.wraps, style::changeWrap, t("Wrap lines"))
    }
    AppCard {
        SwitchRow(hidesPriority, onHidePriority, t("Hide priority numbers"), help = t("For example <118> at the start of a line"))
        ColorRow(t("Text color"), style.textColor?.let { Color(it) } ?: palette.fgDim) { choice = ColorChoice(style.textColor, style::changeText) }
        ColorRow(t("Background"), style.backColor?.let { Color(it) } ?: palette.bgSunken) { choice = ColorChoice(style.backColor, style::changeBack) }
        if (style.textColor != null || style.backColor != null) {
            LinkButton(t("Use the colors of the theme"), AppIcons.RotateCcw, Modifier.flush()) {
                style.changeText(null)
                style.changeBack(null)
            }
        }
    }
    choice?.let { ColorSheet(it) { choice = null } }
}

@Composable
private fun ColoredWords(style: LogStyle, onChoose: (ColorChoice) -> Unit) = Section(t("Colored words")) {
    var word by remember { mutableStateOf("") }
    val add = { name: String ->
        style.changeRules(style.rules.plus(name, style.rules.nextColor))
        word = ""
    }
    style.rules.rules.forEach { rule -> WordRow(rule, { style.changeRules(style.rules.minus(rule.word)) }) { onChoose(ColorChoice(rule.color) { style.changeRules(style.rules.plus(rule.word, it)) }) } }
    TextInput(
        word,
        { word = it },
        t("Word, for example [KERNEL]"),
        isCode = true,
        keyboard = KeyboardOptions(KeyboardCapitalization.None, autoCorrectEnabled = false),
        trailing = if (word.isBlank()) null else ({ IconAction(AppIcons.Plus, t("Add"), tint = palette.accentText) { add(word) } }),
    )
    val known = KernelLog.knownWords.filter { it.contains(word.trim(), ignoreCase = true) && !style.hasColor(it) }
    if (known.isNotEmpty()) LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) { items(known, { it }) { Chip(it, false) { add(it) } } }
    if (style.rules.rules.size > 1) LinkButton(t("Remove all"), AppIcons.Trash, Modifier.flush()) { style.changeRules(LogRules()) }
}

@Composable
private fun WordRow(rule: LogRule, onRemove: () -> Unit, onColor: () -> Unit) = Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
    Box(Modifier.size(48.dp).clip(CircleShape).clickable(onClickLabel = t("Choose the color"), role = Role.Button, onClick = onColor), Alignment.Center) {
        Dot(Color(rule.color), Modifier.semantics { contentDescription = codeOf(rule.color) })
    }
    Text(rule.word, Modifier.weight(1f), palette.fg, style = MaterialTheme.typography.bodyMedium, fontFamily = FontFamily.Monospace)
    IconAction(AppIcons.X, t("Remove"), onClick = onRemove)
}

@Composable
private fun ColorRow(label: String, color: Color, onClick: () -> Unit) = Row(
    Modifier.fillMaxWidth().clip(MaterialTheme.shapes.small).clickable(onClickLabel = t("Choose the color"), role = Role.Button, onClick = onClick).heightIn(min = 48.dp),
    Arrangement.spacedBy(12.dp),
    Alignment.CenterVertically,
) {
    Text(label, Modifier.weight(1f), palette.fg, style = MaterialTheme.typography.bodyLarge)
    Dot(color)
}

@Composable
private fun Dot(color: Color, modifier: Modifier = Modifier) = Box(modifier.size(26.dp).clip(CircleShape).background(color).border(1.dp, palette.lineStrong, CircleShape))

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ColorSheet(choice: ColorChoice, onClose: () -> Unit) = BottomSheet(onClose, t("Choose the color")) {
    var code by remember { mutableStateOf(choice.current?.let(::codeOf).orEmpty()) }
    val own = LogRules.colorOf("#" + code.trim().removePrefix("#"))?.or(OPAQUE)
    val use = { color: Int ->
        choice.use(color)
        onClose()
    }
    FlowRow(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        COLORS.forEach { color ->
            val isSelected = color == choice.current
            Box(
                Modifier.size(52.dp).clip(CircleShape).selectable(isSelected, role = Role.RadioButton) { use(color) }.semantics { contentDescription = codeOf(color) },
                Alignment.Center,
            ) { Box(Modifier.size(40.dp).clip(CircleShape).background(Color(color)).border(if (isSelected) 3.dp else 1.dp, if (isSelected) palette.accent else palette.lineStrong, CircleShape)) }
        }
    }
    TextInput(code, { code = it.take(9) }, "#RRGGBB", isCode = true, keyboard = KeyboardOptions(KeyboardCapitalization.Characters, autoCorrectEnabled = false), trailing = own?.let { { Dot(Color(it)) } })
    SecondaryButton(t("Use color"), AppIcons.Check, enabled = own != null) { own?.let(use) }
}
