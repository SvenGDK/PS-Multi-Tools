package com.psmultitools.app.shell

import android.app.Activity
import android.content.ClipDescription
import android.net.Uri
import androidx.activity.compose.LocalActivity
import androidx.compose.foundation.border
import androidx.compose.foundation.draganddrop.dragAndDropTarget
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draganddrop.DragAndDropEvent
import androidx.compose.ui.draganddrop.DragAndDropTarget
import androidx.compose.ui.draganddrop.toAndroidDragEvent
import androidx.compose.ui.unit.dp
import com.psmultitools.app.theme.*

/** Opens files that the user drags into the window from another app, for example from a file manager in split view. */
@Composable
internal fun Modifier.opensDroppedFiles(): Modifier {
    val activity = LocalActivity.current ?: return this
    val target = remember(activity) { FileDrop(activity) }
    return dragAndDropTarget(FileDrop::hasFiles, target).then(if (target.isOver) Modifier.border(3.dp, palette.accent) else Modifier)
}

private class FileDrop(private val activity: Activity) : DragAndDropTarget {
    /** Files are above the window. */
    var isOver by mutableStateOf(false)
        private set

    override fun onEntered(event: DragAndDropEvent) {
        isOver = true
    }

    override fun onExited(event: DragAndDropEvent) {
        isOver = false
    }

    override fun onEnded(event: DragAndDropEvent) {
        isOver = false
    }

    override fun onDrop(event: DragAndDropEvent): Boolean {
        val drag = event.toAndroidDragEvent()
        val uris: List<Uri> = drag.clipData?.let { clip -> (0 until clip.itemCount).mapNotNull { clip.getItemAt(it).uri } }.orEmpty()
        if (uris.isEmpty()) return false
        // The files stay readable until the window closes.
        activity.requestDragAndDropPermissions(drag)
        FileOpener.openDropped(uris)
        return true
    }

    companion object {
        fun hasFiles(event: DragAndDropEvent): Boolean {
            val content = event.toAndroidDragEvent().clipDescription ?: return false
            return (0 until content.mimeTypeCount).any { content.getMimeType(it) !in textTypes }
        }

        private val textTypes = setOf(ClipDescription.MIMETYPE_TEXT_PLAIN, ClipDescription.MIMETYPE_TEXT_HTML, ClipDescription.MIMETYPE_TEXT_INTENT)
    }
}
