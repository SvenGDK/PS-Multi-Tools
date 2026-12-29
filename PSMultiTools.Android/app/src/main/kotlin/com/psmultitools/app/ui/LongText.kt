package com.psmultitools.app.ui

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Typeface
import android.os.Build
import android.text.Editable
import android.text.InputFilter
import android.text.InputType
import android.text.Layout
import android.text.Spanned
import android.text.TextWatcher
import android.text.style.TabStopSpan
import android.util.TypedValue
import android.view.GestureDetector
import android.view.Gravity
import android.view.MotionEvent
import android.view.inputmethod.EditorInfo
import android.widget.EditText
import android.widget.Scroller
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.viewinterop.AndroidView
import com.psmultitools.app.theme.*
import kotlin.math.abs

/** An open text with its changes. */
class TextDocument(text: String) {
    /** The buffer of the input field, so nothing is copied while the user types. */
    internal var content: CharSequence = text

    /** Where the user was when the page was left. */
    internal var cursor = 0

    /** The field takes no input until it has the complete text. */
    var isReady by mutableStateOf(false)
        internal set

    /** Counts the changes. While a file is saved, the user can go on typing. */
    var version by mutableIntStateOf(0)
        internal set
    var savedVersion by mutableIntStateOf(0)
    val hasChanges: Boolean by derivedStateOf { version != savedVersion }
    var wrapsLines by mutableStateOf(true)

    /** The field on the screen, for the buttons of the page. */
    internal var field: EditText? = null

    val text: String get() = content.toString()

    fun undo() {
        field?.onTextContextMenuItem(android.R.id.undo)
    }

    fun redo() {
        field?.onTextContextMenuItem(android.R.id.redo)
    }

    /** Shows another text. Only the part that differs is replaced, so the place on the page stays. */
    fun replace(other: String) {
        val old = text
        if (old == other) return
        val editable = content as? Editable
        if (editable == null) {
            content = other
            version++
            return
        }
        val start = old.commonPrefixWith(other).length
        val end = old.commonSuffixWith(other).length.coerceAtMost(minOf(old.length, other.length) - start)
        editable.replace(start, old.length - end, other, start, other.length - end)
        moveTo(other.length - end)
    }

    /** Puts the cursor in front of a character and scrolls to it. */
    fun moveTo(offset: Int) {
        cursor = offset.coerceIn(0, content.length)
        val field = field?.takeIf { isReady } ?: return
        field.requestFocus()
        field.setSelection(cursor)
        field.bringPointIntoView(cursor)
    }
}

/** The input field for a long text. The one of Compose measures the complete text after every letter, which takes too long for files with thousands of lines. */
@Composable
fun LongTextField(document: TextDocument, label: String, modifier: Modifier = Modifier) = key(document) {
    val keyboard = LocalSoftwareKeyboardController.current
    // Without its field, the keyboard would stay open.
    DisposableEffect(Unit) { onDispose { keyboard?.hide() } }
    val color = palette.fg.toArgb()
    val accent = palette.accent.toArgb()
    val selection = palette.accentSelection.toArgb()
    AndroidView(
        { context -> LongTextView(context).also { it.show(document) } },
        modifier,
        onRelease = {
            if (document.isReady) document.cursor = maxOf(0, it.selectionStart)
            if (document.field === it) document.field = null
        },
    ) { field ->
        field.contentDescription = label
        field.setTextColor(color)
        field.highlightColor = selection
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            listOf(field.textCursorDrawable, field.textSelectHandle, field.textSelectHandleLeft, field.textSelectHandleRight).forEach { it?.setTint(accent) }
        }
        field.wrapsLines = document.wrapsLines
    }
}

@SuppressLint("ViewConstructor")
private class LongTextView(context: Context) : EditText(context) {
    private val scroller = Scroller(context)
    private val gestures = GestureDetector(
        context,
        object : GestureDetector.SimpleOnGestureListener() {
            override fun onFling(first: MotionEvent?, last: MotionEvent, velocityX: Float, velocityY: Float): Boolean {
                val end = (layout ?: return false).height + totalPaddingTop + totalPaddingBottom - height
                if (end <= 0 || abs(velocityY) < abs(velocityX) || hasSelection()) return false
                scroller.fling(scrollX, scrollY, 0, -velocityY.toInt(), scrollX, scrollX, 0, end)
                postInvalidateOnAnimation()
                return true
            }
        },
    )

    var wrapsLines = true
        set(value) {
            if (field == value) return
            field = value
            setHorizontallyScrolling(!value)
            scrollTo(0, scrollY)
        }

    init {
        // Without an ID, Android does not save the text with the page. It would be too large for that.
        setScroller(scroller)
        background = null
        gravity = Gravity.TOP or Gravity.START
        typeface = Typeface.MONOSPACE
        setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
        val edge = (16 * resources.displayMetrics.density).toInt()
        setPadding(edge, edge / 2, edge, edge)
        inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
        // On a phone on its side, the keyboard would cover the page with a field of its own.
        imeOptions = EditorInfo.IME_FLAG_NO_EXTRACT_UI or EditorInfo.IME_FLAG_NO_FULLSCREEN
        keepWords()
        importantForAutofill = IMPORTANT_FOR_AUTOFILL_NO
        isVerticalScrollBarEnabled = true
        // Code reads from left to right in every language.
        textDirection = TEXT_DIRECTION_LTR
        layoutDirection = LAYOUT_DIRECTION_LTR
    }

    /** Lines end where the space ends, without hyphens. */
    @SuppressLint("WrongConstant") // The check expects the same value from the class LineBreaker, which older versions do not have.
    private fun keepWords() {
        breakStrategy = Layout.BREAK_STRATEGY_SIMPLE
        hyphenationFrequency = Layout.HYPHENATION_FREQUENCY_NONE
    }

    /** Fills the field in parts of one per frame. All at once, a text of 1 MB would stop the app for a moment. */
    fun show(document: TextDocument) {
        val all = document.content.toString()
        document.field = this
        document.isReady = false
        isEnabled = false
        setText(all.take(PART), BufferType.EDITABLE)
        // The filters write down every change, so "Undo" would take away the parts again.
        val filters = text.filters
        text.filters = emptyArray()
        append(document, all, PART, filters)
    }

    private fun append(document: TextDocument, all: String, start: Int, filters: Array<InputFilter>) {
        if (start < all.length) {
            text.append(all, start, minOf(all.length, start + PART))
            postOnAnimation { append(document, all, start + PART, filters) }
            return
        }
        val step = (paint.measureText(" ") * TAB).toInt()
        for (i in 1..TABS) text.setSpan(TabStopSpan.Standard(step * i), 0, text.length, Spanned.SPAN_INCLUSIVE_INCLUSIVE)
        text.filters = filters
        document.content = text
        document.isReady = true
        isEnabled = true
        setSelection(minOf(document.cursor, all.length))
        if (document.cursor > 0) post { bringPointIntoView(selectionStart) }
        addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(text: CharSequence?, start: Int, count: Int, after: Int) = Unit

            override fun onTextChanged(text: CharSequence?, start: Int, before: Int, count: Int) = Unit

            override fun afterTextChanged(text: Editable) {
                document.content = text
                document.version++
            }
        })
    }

    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(event: MotionEvent): Boolean {
        if (event.actionMasked == MotionEvent.ACTION_DOWN && !scroller.isFinished) scroller.abortAnimation()
        gestures.onTouchEvent(event)
        return super.onTouchEvent(event)
    }

    private companion object {
        const val PART = 32 shl 10

        /** Width of a tab in letters, and the number of tab stops in a line. */
        const val TAB = 2
        const val TABS = 24
    }
}
