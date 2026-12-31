package org.dx340.remote.host

import android.bluetooth.BluetoothDevice
import android.content.Context
import android.graphics.Typeface
import android.util.TypedValue
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast

/** Contains no editable field or persisted state. The service checks the exact
 * displayed challenge, live link and deadline again at the point of approval. */
internal class PlayerReview(context: Context, private val foreground: () -> Boolean,
                            private val changed: () -> Unit) : LinearLayout(context) {
    private val colors = CompanionInk(context)
    private var host: HostService? = null
    private var request: PairingWindow.Request<BluetoothDevice>? = null
    private var shown: AuthenticatedLink.Comparison? = null
    private var timer: TextView? = null
    private fun dp(value: Int) = (resources.displayMetrics.density * value).toInt()

    init {
        orientation = VERTICAL
        setPadding(dp(20), dp(20), dp(20), dp(24))
        importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS
        isSaveEnabled = false
        visibility = GONE
    }

    private fun label(value: String, size: Float = 16f): TextView = TextView(context).apply {
        text = value
        textSize = size
        setTextColor(if (size >= 20f) colors.text else colors.secondary)
        isSaveEnabled = false
        setPadding(0, dp(4), 0, dp(8))
    }.also { addView(it, LayoutParams(-1, -2)) }

    private fun action(title: String, primary: Boolean = false, run: () -> Unit) {
        val style = if (primary) android.R.style.Widget_Material_Button_Colored else android.R.style.Widget_Material_Button
        val button = object : Button(context, null, 0, style) {
            override fun onFilterTouchEventForSecurity(event: MotionEvent): Boolean =
                super.onFilterTouchEventForSecurity(event) &&
                    event.flags and MotionEvent.FLAG_WINDOW_IS_PARTIALLY_OBSCURED == 0
        }.apply {
            text = title
            filterTouchesWhenObscured = true
            isSaveEnabled = false
            useRemoteStyle(primary)
            setOnClickListener {
                if (foreground() && isShown && isEnabled && hasWindowFocus()) {
                    isEnabled = false
                    run()
                    changed()
                }
            }
        }
        addView(button)
    }

    fun clear() {
        visibility = GONE
        keepScreenOn = false
        host = null
        request = null
        shown = null
        timer = null
        removeAllViews()
    }

    fun render(service: HostService) {
        val pending = service.pending
        val comparison = pending?.let(service::comparison)
        val countdown = "Setup closes in ${(service.pairingRemainingMs + 999L) / 1000L}s"
        if (host === service && pending === request && shown === comparison) {
            timer?.text = countdown
            return
        }
        clear()
        host = service
        request = pending
        shown = comparison
        keepScreenOn = true
        visibility = VISIBLE
        fun current() = HostService.instance === service && host === service && service.playerSetup &&
            pending === service.pending && request === pending && comparison === shown
        val heading = when {
            pending == null -> "Open DAP Remote"
            comparison == null -> "Checking connection"
            else -> "Compare the codes"
        }
        label(heading, 28f).apply {
            isAccessibilityHeading = true
            typeface = Typeface.DEFAULT_BOLD
        }
        if (pending == null) {
            label("Tap Connect on the new phone or Watch. If Bluetooth asks to pair, check both screens first.")
        } else if (comparison == null) {
            label("Keep both devices nearby and leave DAP Remote open.")
        } else {
            label(comparison.digits.chunked(4).joinToString(" "), 36f).apply {
                typeface = Typeface.MONOSPACE
                setTextColor(colors.accent)
                textDirection = View.TEXT_DIRECTION_LTR
                gravity = Gravity.CENTER
                setSingleLine()
                setAutoSizeTextTypeUniformWithConfiguration(16, 36, 1, TypedValue.COMPLEX_UNIT_SP)
                contentDescription = comparison.digits.toList().joinToString(" ")
                setPadding(0, dp(12), 0, dp(12))
            }
            label("Check all 8 digits on the new device. Approving lets it see your library and control this player.")
            action("Codes match", primary = true) {
                if (current()) {
                    val result = service.confirmMatching(pending, comparison)
                    if (result != PairingWindow.Result.APPROVED) {
                        if (current()) service.cancelPairing(pending)
                        Toast.makeText(context, "Device not added. Tap Add phone to try again.", Toast.LENGTH_LONG).show()
                    } else Toast.makeText(context, "Device approved.", Toast.LENGTH_SHORT).show()
                }
            }
        }
        action(if (comparison == null) "Cancel" else "Codes don’t match") {
            if (current()) service.cancelPairing(pending)
        }
        timer = label(countdown).apply { gravity = Gravity.CENTER }
    }
}
