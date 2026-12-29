package com.psmultitools.app.tools.media

import android.content.Context
import android.graphics.SurfaceTexture
import android.view.Surface
import android.view.TextureView
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

/**
 * The picture of a video. It moves from one view to the next one, so a video goes on without a break while the user turns the device or opens the full screen.
 * @param onSurface Runs when there is a place for a new video.
 * @param onMoved Called when another view has got the picture.
 */
internal class VideoScreen(private val onSurface: () -> Unit, private val onMoved: () -> Unit) {
    private var texture: SurfaceTexture? = null
    private var owner: TextureView? = null
    private var next: TextureView? = null

    var surface: Surface? = null
        private set

    /** False until the video itself has drawn something. */
    var hasPicture by mutableStateOf(false)
        private set

    fun createView(context: Context): TextureView = TextureView(context).also { view ->
        view.surfaceTextureListener = Listener(view)
        if (texture != null) take(view)
    }

    /** Forgets the picture of the last video. A view that still shows it frees it at its end. */
    fun clear() {
        hasPicture = false
        surface?.release()
        surface = null
        if (owner == null) texture?.release()
        texture = null
        owner = null
        next = null
    }

    /** The player has closed the video, but its last picture stays. */
    fun pause() {
        hasPicture = false
    }

    /** Only one view can have the picture, so a second one waits until the first one is gone. */
    private fun take(view: TextureView) {
        val shown = texture ?: return
        if (owner == null) {
            owner = view
            view.setSurfaceTexture(shown)
            onMoved()
        } else if (owner !== view) {
            next = view
        }
    }

    private inner class Listener(private val view: TextureView) : TextureView.SurfaceTextureListener {
        override fun onSurfaceTextureAvailable(created: SurfaceTexture, width: Int, height: Int) {
            if (texture != null) return take(view)
            texture = created
            owner = view
            surface = Surface(created)
            onSurface()
        }

        override fun onSurfaceTextureSizeChanged(changed: SurfaceTexture, width: Int, height: Int) = Unit

        override fun onSurfaceTextureUpdated(updated: SurfaceTexture) {
            if (updated === texture) hasPicture = true
        }

        override fun onSurfaceTextureDestroyed(old: SurfaceTexture): Boolean {
            if (next === view) next = null
            if (old !== texture) return true
            owner = null
            next?.let {
                next = null
                take(it)
            }
            // False keeps the picture for the next view.
            return false
        }
    }
}
