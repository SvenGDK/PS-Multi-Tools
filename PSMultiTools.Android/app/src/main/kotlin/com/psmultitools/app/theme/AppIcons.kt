package com.psmultitools.app.theme

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.addPathNodes
import androidx.compose.ui.unit.dp

/** The icons of both programs: strokes on a grid of 24 x 24. The build writes one property for each icon, for example AppIcons.Search. */
object AppIcons {
    private val drawn = HashMap<String, ImageVector>()

    /** Icons that show a direction are mirrored for languages that run from right to left. */
    private val mirrored = setOf("ArrowLeft", "ArrowRight", "ChevronLeft", "ChevronRight", "Undo2", "Redo2", "ListTree", "TextCursorInput", "LogOut", "ExternalLink")

    internal fun draw(name: String, path: String): ImageVector = drawn.getOrPut(name) {
        ImageVector.Builder(name, 24.dp, 24.dp, 24f, 24f, autoMirror = name in mirrored)
            .addPath(addPathNodes(path), stroke = SolidColor(Color.Black), strokeLineWidth = 1.9f, strokeLineCap = StrokeCap.Round, strokeLineJoin = StrokeJoin.Round)
            .build()
    }
}
