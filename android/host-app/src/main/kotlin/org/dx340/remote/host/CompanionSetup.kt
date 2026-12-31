package org.dx340.remote.host

import android.content.Context
import android.content.res.ColorStateList
import android.content.res.Configuration
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Shader
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.view.View
import android.view.accessibility.AccessibilityManager
import android.widget.Button
import android.widget.LinearLayout
import kotlin.math.roundToInt

/** Same light and dark roles as PhoneInk in phone/lib/ios_style.dart. */
internal class CompanionInk(context: Context) {
    private val dark = context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK ==
        Configuration.UI_MODE_NIGHT_YES
    private val contrast = android.os.Build.VERSION.SDK_INT >= 36 &&
        context.getSystemService(AccessibilityManager::class.java)?.isHighContrastTextEnabled == true
    val canvas = if (dark) 0xff0e131d.toInt() else 0xfff3f6fb.toInt()
    val text = if (dark) 0xfff5f8ff.toInt() else 0xff101d32.toInt()
    val secondary = if (contrast) text else if (dark) 0xffbdcadd.toInt() else 0xff526078.toInt()
    val accent = if (dark) {
        if (contrast) 0xffc4e1ff.toInt() else 0xff89c2ff.toInt()
    } else if (contrast) 0xff003986.toInt() else 0xff0755ba.toInt()
    val panel = if (dark) 0xff1a2231.toInt() else 0xffffffff.toInt()
    val line = if (contrast) secondary else if (dark) 0xff344051.toInt() else 0xffd5dfea.toInt()
    val onAccent = if (dark) 0xff101d32.toInt() else 0xffffffff.toInt()
}

internal fun View.units(dp: Int) = (resources.displayMetrics.density * dp).roundToInt()

/** Keep the actual Button and its accessibility, keyboard and obscured-touch checks. */
internal fun Button.useRemoteStyle(primary: Boolean = false, quiet: Boolean = false) {
    val ink = CompanionInk(context)
    val solid = primary && isEnabled
    val fill = when {
        solid -> ink.accent
        quiet -> ink.canvas
        else -> ink.panel
    }
    val color = if (solid) ink.onAccent else if (isEnabled) ink.accent else ink.secondary
    val shape = GradientDrawable().apply {
        cornerRadius = units(14).toFloat()
        setColor(fill)
        if (!solid && !quiet) setStroke(units(1), ink.line)
    }
    backgroundTintList = null
    background = RippleDrawable(ColorStateList.valueOf((color and 0xffffff) or 0x33000000), shape, null)
    stateListAnimator = null
    elevation = 0f
    setTextColor(color)
    textSize = if (primary) 17f else 16f
    isAllCaps = false
    letterSpacing = 0f
    typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
    setSingleLine(false)
    minHeight = units(if (primary) 56 else 48)
    setPadding(units(16), units(12), units(16), units(12))
    layoutParams = LinearLayout.LayoutParams(-1, -2).apply { topMargin = units(8) }
}

/** Native rendering of the two devices in Remote’s LinkIllustration. No network,
 * bitmap cache, track data, timer or motion is needed to draw the current state. */
internal class CompanionLink(context: Context) : View(context) {
    private val ink = Paint(Paint.ANTI_ALIAS_FLAG)
    private val clip = Path()
    private val mark = Path().apply { moveTo(-6f, 0f); lineTo(-1f, 5f); lineTo(7f, -5f) }
    private val bars = intArrayOf(6, 16, 24, 12, 20, 9, 5)
    private lateinit var shade: LinearGradient
    private var connected = false
    private var waiting = false

    init {
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
        isSaveEnabled = false
    }

    fun show(linked: Boolean, busy: Boolean) {
        if (linked != connected) requestLayout()
        if (linked != connected || busy != waiting) invalidate()
        connected = linked
        waiting = busy
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val small = resources.configuration.screenHeightDp < 680
        val height = if (small) 98 else if (connected) 125 else 163
        setMeasuredDimension(MeasureSpec.getSize(widthMeasureSpec), resolveSize(units(height), heightMeasureSpec))
    }

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        if (w <= 0 || h <= 0) return
        val radius = units(24).toFloat()
        clip.reset()
        clip.addRoundRect(0f, 0f, w.toFloat(), h.toFloat(), radius, radius, Path.Direction.CW)
        shade = LinearGradient(0f, 0f, w.toFloat(), h.toFloat(),
            intArrayOf(0xff14273f.toInt(), 0xff183d76.toInt(), 0xff135c7d.toInt()), null, Shader.TileMode.CLAMP)
    }

    override fun onDraw(c: Canvas) {
        super.onDraw(c)
        if (width < 1 || height < 1) return
        val white = 0xffe3f1ff.toInt()
        val mint = 0xff7bf8d9.toInt()
        val navy = 0xff101e38.toInt()
        fun rect(x: Float, y: Float, w: Float, h: Float, r: Float, color: Int) {
            ink.color = color
            c.drawRoundRect(x, y, x + w, y + h, r, r, ink)
        }
        fun dot(x: Float, y: Float, r: Float, color: Int) {
            ink.color = color
            c.drawCircle(x, y, r, ink)
        }
        c.save()
        c.clipPath(clip)
        ink.style = Paint.Style.FILL
        ink.color = white
        ink.shader = shade
        c.drawPaint(ink)
        ink.shader = null
        c.translate(width / 2f, height / 2f)
        val scale = minOf(width / 300f, height / 132f)
        c.scale(scale, scale)
        ink.style = Paint.Style.STROKE
        ink.strokeWidth = 1f
        for (radius in 74..249 step 25) dot(0f, 0f, radius.toFloat(), 0x18e3f1ff)
        ink.style = Paint.Style.FILL
        dot(112f, -27f, 2.5f, mint)
        dot(-116f, 15f, 2.3f, white)
        dot(-95f, -38f, 1.7f, mint)
        dot(94f, 38f, 1.6f, white)
        c.save()
        c.translate(-60f, 0f)
        c.rotate(-5.16f)
        rect(-25f, -46f, 50f, 92f, 10f, white)
        rect(-22.5f, -43.5f, 45f, 87f, 8f, navy)
        rect(-7f, -40f, 14f, 3.5f, 2f, 0xff020917.toInt())
        rect(-16f, -28f, 32f, 32f, 5f, 0xff418adc.toInt())
        dot(0f, -12f, 11f, 0xff153c6c.toInt())
        dot(0f, -12f, 4f, mint)
        rect(-16f, 10f, 29f, 3f, 1.5f, white)
        rect(-16f, 16f, 20f, 2.5f, 1f, 0xff91a5c7.toInt())
        rect(-16f, 25f, 32f, 1.8f, 1f, 0xff587599.toInt())
        rect(-16f, 25f, 15f, 1.8f, 1f, mint)
        rect(-8f, 38f, 16f, 1.7f, 1f, white)
        c.restore()
        c.save()
        c.translate(60f, 0f)
        c.rotate(5.16f)
        rect(24f, -24f, 4f, 12f, 1.5f, mint)
        rect(-26f, -39f, 52f, 78f, 6f, white)
        rect(-22f, -34f, 44f, 42f, 4f, navy)
        bars.forEachIndexed { i, h -> rect(-16f + 5f * i, -13f - h / 2f, 2.7f, h.toFloat(), 1.4f, mint) }
        for (x in -14..14 step 14) dot(x.toFloat(), 21f, if (x == 0) 6.5f else 3.5f, navy)
        rect(-6f, 32f, 12f, 2f, 1f, navy)
        c.restore()
        if (connected) {
            dot(0f, 0f, 14f, mint)
            ink.style = Paint.Style.STROKE
            ink.strokeWidth = 3f
            ink.strokeCap = Paint.Cap.ROUND
            ink.color = navy
            c.drawPath(mark, ink)
        } else {
            for (x in -12..12 step 12)
                dot(x.toFloat(), 0f, if (waiting) 3.4f else 2.5f, if (x == 0) mint else white)
        }
        c.restore()
    }
}
