package com.control4free.controller

import android.content.Context
import android.graphics.Canvas
import android.graphics.DashPathEffect
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PointF
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.Choreographer
import android.view.GestureDetector
import android.view.MotionEvent
import android.view.ScaleGestureDetector
import android.view.View
import androidx.core.graphics.ColorUtils
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min

/**
 * The whole on-screen controller: lays out the controls, turns multi-touch into a PadState,
 * and (in edit mode) lets you drag, resize, hide and restore each control.
 * Drawing is a 1:1 port of ElementView.swift.
 */
class ControllerView(context: Context) : View(context) {
    var config: MutableMap<Kind, ElementLayout> = LayoutStore.load()
    var onState: ((PadState) -> Unit)? = null
    var onSelection: ((Kind?) -> Unit)? = null
    var onLayoutChange: ((Map<Kind, ElementLayout>) -> Unit)? = null

    var selected: Kind? = null
        private set

    private val density = resources.displayMetrics.density
    private val main = Handler(Looper.getMainLooper())

    /** Back to front; touches hit the front-most visible control. */
    private val order = listOf(
        Kind.TOUCHPAD, Kind.LEFT_STICK, Kind.RIGHT_STICK, Kind.L2, Kind.R2, Kind.L1, Kind.R1,
        Kind.UP, Kind.RIGHT, Kind.DOWN, Kind.LEFT, Kind.TRIANGLE, Kind.CIRCLE, Kind.CROSS, Kind.SQUARE,
        Kind.SHARE, Kind.OPTIONS, Kind.GYRO_TOGGLE, Kind.PS, Kind.L3, Kind.R3,
    )

    private class Track(
        var kind: Kind?,
        val slideable: Boolean,
        val startTime: Long,
        val startX: Float,
        val startY: Float,
        var x: Float,
        var y: Float,
        var maxMove: Float = 0f,
        val fingerId: Int,
    )

    private val tracks = HashMap<Int, Track>()
    private var fingerCounter = 0
    private var tapClickUntil = 0L
    private var lastEmitted = PadState()

    // What the last refresh() computed, used by onDraw
    private var pressedSet: Set<Kind> = emptySet()
    private var stickPos: Map<Kind, PointF> = emptyMap()
    private var padFingers: List<PointF> = emptyList()
    private var clicking = false

    // Touch camera (swipe): one finger that started in the free area of the right part of the screen
    var onCamera: ((Int, Int) -> Unit)? = null
    private var camPointer = -1
    private var camLastX = 0f
    private var camLastY = 0f
    private class CamSample(val t: Double, val dx: Float, val dy: Float)
    private val camSamples = ArrayList<CamSample>()
    private var camDt = 0.008
    private var camOutX = 128
    private var camOutY = 128
    private val camFrame = object : Choreographer.FrameCallback {
        override fun doFrame(frameTimeNanos: Long) {
            if (camPointer == -1) return
            cameraTick()
            Choreographer.getInstance().postFrameCallback(this)
        }
    }

    /** Elements drawn as active without a finger on them (the GYRO toggle while gyro steering is on). */
    var latchedKinds: Set<Kind> = emptySet()
        set(value) { field = value; refresh() }

    var isEditing = false
        set(value) {
            if (field == value) return
            field = value
            tracks.clear()
            stopCamera()
            refresh()
            select(null)
            invalidate()
        }

    // Safe area (display cutout / system bars), the equivalent of safeAreaInsets
    private var insetL = 0f
    private var insetT = 0f
    private var insetR = 0f
    private var insetB = 0f

    init {
        setBackgroundColor(0x00000000)
        keepScreenOn = true // the screen stays on while the controller is open
        isFocusable = true
        isFocusableInTouchMode = true
        ViewCompat.setOnApplyWindowInsetsListener(this) { _, insets ->
            readInsets(insets)
            insets
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            // Mouse look: relative movement needs pointer capture
            setOnCapturedPointerListener { _, event ->
                InputManager.onCapturedPointer(event)
                true
            }
        }
    }

    /** Reloads layout from persistent storage. */
    fun reloadLayout() {
        config = LayoutStore.load()
        invalidate()
    }

    private fun readInsets(insets: WindowInsetsCompat) {
        val i = insets.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout())
        if (i.left.toFloat() != insetL || i.top.toFloat() != insetT || i.right.toFloat() != insetR || i.bottom.toFloat() != insetB) {
            insetL = i.left.toFloat(); insetT = i.top.toFloat(); insetR = i.right.toFloat(); insetB = i.bottom.toFloat()
            invalidate()
        }
    }

    private fun refreshInsets() {
        ViewCompat.getRootWindowInsets(this)?.let { readInsets(it) }
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        refreshInsets()
        ViewCompat.requestApplyInsets(this)
    }

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        super.onSizeChanged(w, h, oldw, oldh)
        refreshInsets()
    }

    override fun onWindowFocusChanged(hasWindowFocus: Boolean) {
        super.onWindowFocusChanged(hasWindowFocus)
        if (hasWindowFocus) updatePointerCapture()
    }

    /** Takes the mouse (relative movement) while a mouse is connected; releases it otherwise. */
    fun updatePointerCapture() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        try {
            if (InputManager.connectedMouse != null && !isEditing) {
                if (!hasPointerCapture()) {
                    requestFocus()
                    requestPointerCapture()
                }
            } else if (hasPointerCapture()) {
                releasePointerCapture()
            }
        } catch (e: Exception) { /* window not ready */ }
    }

    override fun onDetachedFromWindow() {
        super.onDetachedFromWindow()
        main.removeCallbacksAndMessages(null)
        stopCamera()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && hasPointerCapture()) releasePointerCapture()
    }

    // MARK: - Layout

    private fun area(): RectF = RectF(insetL, insetT, max(insetL, width - insetR), max(insetT, height - insetB))

    fun frameFor(kind: Kind): RectF {
        val l = config[kind] ?: return RectF()
        val a = area()
        var w = kind.baseW * density * l.scale
        var h = kind.baseH * density * l.scale
        if (kind.supportsShape) {
            // Stretch keeps the area: wider = lower, narrower = taller
            val ratio = Math.sqrt(l.stretch.coerceIn(0.5f, 2f).toDouble()).toFloat()
            w *= ratio
            h /= ratio
        }
        val cx = a.left + a.width() * l.cx
        val cy = a.top + a.height() * l.cy
        return RectF(cx - w / 2, cy - h / 2, cx + w / 2, cy + h / 2)
    }

    private fun elementAt(x: Float, y: Float, buttonsOnly: Boolean = false): Kind? {
        val slop = 4 * density
        for (kind in order.asReversed()) {
            if (config[kind]?.visible != true) continue
            if (buttonsOnly && !kind.isButton) continue
            val f = frameFor(kind)
            f.inset(-slop, -slop)
            if (f.contains(x, y)) return kind
        }
        return null
    }

    // MARK: - Playing

    private fun now(): Long = SystemClock.uptimeMillis()

    override fun onTouchEvent(event: MotionEvent): Boolean {
        if (isEditing) return editTouch(event)

        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN, MotionEvent.ACTION_POINTER_DOWN -> {
                val idx = event.actionIndex
                val x = event.getX(idx)
                val y = event.getY(idx)
                val kind = elementAt(x, y)
                if (kind != null) {
                    fingerCounter = (fingerCounter + 1) % 128
                    tracks[event.getPointerId(idx)] = Track(
                        kind, kind.isButton, event.eventTime, x, y, x, y, 0f, fingerCounter
                    )
                } else {
                    // Free area: on the right part of the screen this finger becomes the camera
                    beginCamera(event.getPointerId(idx), x, y)
                }
                refresh()
            }
            MotionEvent.ACTION_MOVE -> {
                if (camPointer != -1) collectCameraSamples(event)
                for (i in 0 until event.pointerCount) {
                    val track = tracks[event.getPointerId(i)] ?: continue
                    val x = event.getX(i)
                    val y = event.getY(i)
                    track.x = x
                    track.y = y
                    track.maxMove = max(track.maxMove, hypot(x - track.startX, y - track.startY))
                    if (track.slideable) track.kind = elementAt(x, y, buttonsOnly = true)
                }
                refresh()
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_POINTER_UP -> {
                val idx = event.actionIndex
                if (event.getPointerId(idx) == camPointer) stopCamera()
                val track = tracks.remove(event.getPointerId(idx))
                // A quick tap on the touchpad is a click of the pad.
                if (track != null && track.kind == Kind.TOUCHPAD &&
                    event.eventTime - track.startTime < 250 && track.maxMove < 12 * density
                ) {
                    tapClickUntil = now() + 90
                    main.postDelayed({ refresh() }, 110)
                }
                refresh()
            }
            MotionEvent.ACTION_CANCEL -> {
                stopCamera()
                tracks.clear()
                refresh()
            }
        }
        return true
    }

    // MARK: - Touch camera (swipe to look)

    /**
     * A finger that starts in the free area (not on any control) of the right part of the screen is the camera.
     * It stays the camera until it is lifted: it never presses the controls it slides over, and controls that were
     * touched first are never turned into the camera. Other fingers press buttons as usual.
     */
    private fun beginCamera(pointerId: Int, x: Float, y: Float) {
        val st = TouchCamera.settings
        if (!st.enabled || isEditing || camPointer != -1) return
        if (x < width * (1 - st.zone)) return
        camPointer = pointerId
        camLastX = x
        camLastY = y
        camSamples.clear()
        camDt = 0.008
        Choreographer.getInstance().postFrameCallback(camFrame)
    }

    /** Every intermediate touch position goes in, so fast swipes stay precise. */
    private fun collectCameraSamples(event: MotionEvent) {
        val i = event.findPointerIndex(camPointer)
        if (i < 0) return
        var lastTime = camSamples.lastOrNull()?.t
        fun add(x: Float, y: Float, timeMs: Long) {
            val dx = x - camLastX
            val dy = y - camLastY
            camLastX = x
            camLastY = y
            if (dx == 0f && dy == 0f) return
            val t = timeMs / 1000.0
            camSamples.add(CamSample(t, dx / density, dy / density)) // dp, like iOS points
            lastTime?.let { last ->
                val gap = t - last
                if (gap > 0.002 && gap < 0.05) camDt += (gap - camDt) * 0.2 // how often this screen reports touches
            }
            lastTime = t
        }
        for (h in 0 until event.historySize) {
            add(event.getHistoricalX(i, h), event.getHistoricalY(i, h), event.getHistoricalEventTime(h))
        }
        add(event.getX(i), event.getY(i), event.eventTime)
    }

    private fun stopCamera() {
        camPointer = -1
        camSamples.clear()
        Choreographer.getInstance().removeFrameCallback(camFrame)
        if (camOutX != 128 || camOutY != 128) {
            camOutX = 128
            camOutY = 128
            onCamera?.invoke(128, 128)
        }
    }

    /**
     * Finger speed (dp per second over a short window) -> camera speed. When the finger stops, the camera stops with
     * it: no recent movement means no deflection at all.
     */
    private fun cameraTick() {
        val st = TouchCamera.settings
        val now = SystemClock.uptimeMillis() / 1000.0
        val window = max(0.016 + st.smoothing * 0.06, camDt * 2.2)
        camSamples.removeAll { now - it.t > window }

        var vx = 0.0
        var vy = 0.0
        val last = camSamples.lastOrNull()
        if (last != null && now - last.t <= max(0.03, camDt * 2.5)) {
            var sx = 0.0
            var sy = 0.0
            for (s in camSamples) { sx += s.dx; sy += s.dy }
            vx = sx / window
            vy = sy / window
        }

        fun axis(speed: Double, sensitivity: Double): Double {
            val magnitude = Math.abs(speed)
            if (magnitude <= 6) return 0.0                                   // sensor noise
            val normalized = magnitude / 1500.0 * sensitivity                // 1500 dp/s = full deflection at 1.0x
            val curved = Math.min(1.0, Math.pow(normalized, 1.0 + st.accel * 0.8))
            val lift = Math.min(1.0, curved / 0.05)                          // fade in, so tiny movements do not jump
            val out = (st.deadzone * lift + curved * (1 - st.deadzone)) * st.maxOutput
            return if (speed < 0) -out else out
        }

        val x = 128 + Math.round(axis(vx, st.sensX.toDouble()) * 127).toInt()
        val y = 128 + Math.round(axis(vy, st.sensY.toDouble()) * 127).toInt()
        if (x != camOutX || y != camOutY) {
            camOutX = x
            camOutY = y
            onCamera?.invoke(x, y)
        }
    }

    /** Releases the camera finger (screen change, app going inactive). */
    fun cancelCamera() = stopCamera()

    private fun clamp255(v: Float): Int = min(max(Math.round(v), 0), 255)

    private fun refresh() {
        val pressed = HashSet<Kind>()
        val sticks = HashMap<Kind, PointF>()
        val padTouches = ArrayList<Pair<Int, PointF>>()
        for (track in tracks.values) {
            val kind = track.kind ?: continue
            val f = frameFor(kind)
            when (kind) {
                Kind.LEFT_STICK, Kind.RIGHT_STICK -> {
                    val r = min(f.width(), f.height()) / 2 * 0.7f
                    var dx = (track.x - f.centerX()) / r
                    var dy = (track.y - f.centerY()) / r
                    val len = hypot(dx, dy)
                    if (len > 1) { dx /= len; dy /= len }
                    sticks[kind] = PointF(dx, dy)
                }
                Kind.TOUCHPAD -> {
                    val nx = min(max((track.x - f.left) / max(f.width(), 1f), 0f), 1f)
                    val ny = min(max((track.y - f.top) / max(f.height(), 1f), 0f), 1f)
                    padTouches.add(Pair(track.fingerId, PointF(nx, ny)))
                }
                else -> pressed.add(kind)
            }
        }
        padTouches.sortBy { it.first }
        val used = padTouches.take(2)

        val s = PadState()
        for (k in pressed) s.buttons = s.buttons or k.bit
        if (Kind.L2 in pressed) s.l2 = 255
        if (Kind.R2 in pressed) s.r2 = 255
        val isClicking = now() < tapClickUntil
        if (isClicking) s.buttons = s.buttons or Kind.TOUCHPAD.bit
        sticks[Kind.LEFT_STICK]?.let { s.lx = clamp255(128 + it.x * 127); s.ly = clamp255(128 + it.y * 127) }
        sticks[Kind.RIGHT_STICK]?.let { s.rx = clamp255(128 + it.x * 127); s.ry = clamp255(128 + it.y * 127) }
        s.touches = used.map { PadState.Touch(it.first, (it.second.x * 1919).toInt(), (it.second.y * 941).toInt()) }

        pressedSet = pressed
        stickPos = sticks
        padFingers = used.map { it.second }
        clicking = isClicking
        invalidate()

        if (s != lastEmitted) {
            lastEmitted = s.copy()
            onState?.invoke(s)
        }
    }

    // MARK: - Editing

    private val gestures = GestureDetector(context, object : GestureDetector.SimpleOnGestureListener() {
        private var dragging = false

        override fun onDown(e: MotionEvent): Boolean {
            dragging = false
            return true
        }

        override fun onSingleTapUp(e: MotionEvent): Boolean {
            select(elementAt(e.x, e.y))
            return true
        }

        override fun onScroll(e1: MotionEvent?, e2: MotionEvent, distanceX: Float, distanceY: Float): Boolean {
            if (e2.pointerCount > 1 || scaling) return false
            if (!dragging) {
                dragging = true
                if (e1 != null) select(elementAt(e1.x, e1.y))
            }
            val k = selected ?: return true
            val l = config[k] ?: return true
            val a = area()
            config[k] = l.copy(
                cx = min(max(l.cx - distanceX / max(a.width(), 1f), 0f), 1f),
                cy = min(max(l.cy - distanceY / max(a.height(), 1f), 0f), 1f),
            )
            invalidate()
            return true
        }
    })

    private var scaling = false
    private val scaleDetector = ScaleGestureDetector(context, object : ScaleGestureDetector.SimpleOnScaleGestureListener() {
        override fun onScaleBegin(detector: ScaleGestureDetector): Boolean {
            scaling = true
            return selected != null
        }

        override fun onScale(detector: ScaleGestureDetector): Boolean {
            val current = selectedScale ?: return false
            setSelectedScale(current * detector.scaleFactor)
            onSelection?.invoke(selected)
            return true
        }

        override fun onScaleEnd(detector: ScaleGestureDetector) {
            scaling = false
            if (selected != null) commitLayout()
        }
    })

    private fun editTouch(event: MotionEvent): Boolean {
        scaleDetector.onTouchEvent(event)
        gestures.onTouchEvent(event)
        if (event.actionMasked == MotionEvent.ACTION_UP || event.actionMasked == MotionEvent.ACTION_CANCEL) {
            if (selected != null) commitLayout()
        }
        return true
    }

    fun select(kind: Kind?) {
        selected = kind
        invalidate()
        onSelection?.invoke(kind)
    }

    val selectedScale: Float? get() = selected?.let { config[it]?.scale }
    val selectedOpacity: Float? get() = selected?.let { config[it]?.opacity }

    fun setSelectedScale(scale: Float) {
        val k = selected ?: return
        val l = config[k] ?: return
        config[k] = l.copy(scale = min(max(scale, 0.4f), 2.6f))
        invalidate()
    }

    fun setSelectedOpacity(opacity: Float) {
        val k = selected ?: return
        val l = config[k] ?: return
        config[k] = l.copy(opacity = min(max(opacity, 0f), 1f))
        invalidate()
    }

    val selectedSupportsShape: Boolean get() = selected?.supportsShape ?: false
    val selectedRoundness: Float? get() = selected?.let { k -> config[k]?.roundness(k) }
    val selectedStretch: Float? get() = selected?.let { config[it]?.stretch }

    fun setSelectedRoundness(value: Float) {
        val k = selected ?: return
        if (!k.supportsShape) return
        val l = config[k] ?: return
        config[k] = l.copy(corner = value.coerceIn(0f, 1f))
        invalidate()
    }

    fun setSelectedStretch(value: Float) {
        val k = selected ?: return
        if (!k.supportsShape) return
        val l = config[k] ?: return
        config[k] = l.copy(stretch = value.coerceIn(0.5f, 2f))
        invalidate()
    }

    /** Gives every button the shape (roundness and stretch) of the selected one. */
    fun applySelectedShapeToAll() {
        val k = selected ?: return
        if (!k.supportsShape) return
        val source = config[k] ?: return
        val corner = source.roundness(k)
        for (other in order) {
            if (!other.supportsShape) continue
            val l = config[other] ?: continue
            config[other] = l.copy(corner = corner, stretch = source.stretch)
        }
        invalidate()
        commitLayout()
    }

    fun commitLayout() {
        onLayoutChange?.invoke(HashMap(config))
    }

    fun hideSelected() {
        val k = selected ?: return
        val l = config[k] ?: return
        config[k] = l.copy(visible = false)
        select(null)
        invalidate()
        commitLayout()
    }

    val hiddenKinds: List<Kind> get() = order.filter { config[it]?.visible == false }

    /** Brings a removed control back in the middle of the screen, selected, ready to drag. */
    fun restore(kind: Kind) {
        val l = config[kind] ?: return
        config[kind] = l.copy(visible = true, cx = 0.5f, cy = 0.5f)
        invalidate()
        select(kind)
        commitLayout()
    }

    fun resetLayout() {
        config = LayoutTemplates.preset(LayoutTemplates.activeIndex)
        select(null)
        invalidate()
        commitLayout()
    }

    // MARK: - Drawing (ElementView.swift)

    private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
    private val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }
    private val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        typeface = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) Typeface.create(Typeface.DEFAULT, 600, false)
        else Typeface.DEFAULT_BOLD
        textAlign = Paint.Align.CENTER
    }
    private val path = Path()

    /** Foreground ink: white on the black design, black on the white one (iOS Theme.ink). */
    private fun white(alpha: Float): Int =
        ColorUtils.setAlphaComponent(if (com.control4free.controller.ui.Theme.light) 0xFF000000.toInt() else 0xFFFFFFFF.toInt(), (alpha.coerceIn(0f, 1f) * 255).toInt())

    // DualShock 4 light bar: a soft glow from the top of the screen, always behind the controls
    enum class Light { OFF, WAITING, ON }

    private var lightMode = Light.OFF
    private var lightRgb: List<Int> = emptyList()
    private val lightPaint = Paint(Paint.ANTI_ALIAS_FLAG)

    fun showLightbar(mode: Light, rgb: List<Int>) {
        if (mode != lightMode || rgb != lightRgb) {
            lightMode = mode
            lightRgb = rgb
            lightPaint.shader = null
        }
        invalidate() // also picks up the Settings switch
    }

    private fun drawLightbar(canvas: Canvas) {
        if (lightMode == Light.OFF || lightRgb.size < 3 || !Prefs.bool("lightbarEnabled", true)) return
        val c = lightRgb.take(3).map { it.coerceIn(0, 255) / 255f }
        val peak = maxOf(c[0], c[1], c[2])
        if (peak <= 0f) return // black: the game switched the light off
        if (lightPaint.shader == null) {
            // A real LED still looks bright at low values, a screen does not: lift dim colors.
            val k = kotlin.math.sqrt(peak) / peak * 255
            val colors = intArrayOf(242, 166, 64, 15).map { a ->
                android.graphics.Color.argb(a, (c[0] * k).toInt(), (c[1] * k).toInt(), (c[2] * k).toInt())
            }.toIntArray()
            lightPaint.shader = RadialGradient(0f, 0f, 1f, colors, floatArrayOf(0f, 0.25f, 0.55f, 1f), Shader.TileMode.CLAMP)
        }
        // An ellipse centred on the top edge: radius 60% of the width, 100% of the height.
        lightPaint.shader?.setLocalMatrix(Matrix().apply {
            setScale(width * 0.6f, height.toFloat())
            postTranslate(width / 2f, 0f)
        })
        var alpha = 1f
        if (lightMode == Light.WAITING) { // slow "breathing"
            val t = (SystemClock.uptimeMillis() % 1800) / 900f
            alpha = 0.15f + 0.85f * kotlin.math.abs(1f - t)
            postInvalidateOnAnimation()
        }
        lightPaint.alpha = (alpha * 255).toInt()
        canvas.drawRect(0f, 0f, width.toFloat(), height.toFloat(), lightPaint)
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        drawLightbar(canvas)
        for (kind in order) {
            val l = config[kind] ?: continue
            if (!l.visible) continue
            val f = frameFor(kind)
            canvas.save()
            canvas.translate(f.left, f.top)
            drawElement(canvas, kind, f.width(), f.height(), l.opacity, l.roundness(kind))
            canvas.restore()
        }
    }

    private fun isPressed(kind: Kind): Boolean =
        kind in pressedSet || kind in latchedKinds || (kind == Kind.TOUCHPAD && clicking)

    private fun drawElement(c: Canvas, kind: Kind, w: Float, h: Float, o: Float, roundness: Float) {
        val inset = 2 * density
        val b = RectF(inset, inset, w - inset, h - inset)
        val pressed = isPressed(kind)
        val fill = white((if (pressed) 0.42f else 0.10f) * o)
        val stroke = white(0.7f * o)
        when (kind) {
            Kind.LEFT_STICK, Kind.RIGHT_STICK -> drawStick(c, kind, b, stroke, o)
            Kind.TOUCHPAD -> drawTouchpad(c, b, fill, stroke, o)
            Kind.TRIANGLE, Kind.CIRCLE, Kind.CROSS, Kind.SQUARE -> drawFace(c, kind, b, fill, stroke, o, roundness)
            Kind.UP, Kind.RIGHT, Kind.DOWN, Kind.LEFT -> drawDirection(c, kind, b, fill, stroke, o, roundness)
            else -> drawLabelled(c, kind, b, fill, stroke, o, roundness)
        }
        if (selected == kind) {
            outline(c, w, h, 0xFFFFFF00.toInt(), 3 * density, dashed = false)
        } else if (isEditing) {
            outline(c, w, h, white(0.5f), 1 * density, dashed = true)
        }
    }

    private fun outline(c: Canvas, w: Float, h: Float, color: Int, width: Float, dashed: Boolean) {
        strokePaint.color = color
        strokePaint.strokeWidth = width
        strokePaint.pathEffect = if (dashed) DashPathEffect(floatArrayOf(5 * density, 4 * density), 0f) else null
        val d = 1 * density
        c.drawRoundRect(RectF(d, d, w - d, h - d), 10 * density, 10 * density, strokePaint)
        strokePaint.pathEffect = null
    }

    private fun drawText(c: Canvas, s: String, b: RectF, size: Float, alpha: Float) {
        if (s.isEmpty()) return
        textPaint.textSize = size
        textPaint.color = white(0.9f * alpha)
        val fm = textPaint.fontMetrics
        // Centre on the full view bounds like the iOS version (it centres on `bounds`, not the inset rect)
        val cx = b.centerX()
        val cy = b.centerY() - (fm.ascent + fm.descent) / 2
        c.drawText(s, cx, cy, textPaint)
    }

    private fun drawStick(c: Canvas, kind: Kind, b: RectF, stroke: Int, o: Float) {
        val r = min(b.width(), b.height()) / 2
        fillPaint.color = white(0.06f * o)
        c.drawCircle(b.centerX(), b.centerY(), r, fillPaint)
        strokePaint.color = stroke
        strokePaint.strokeWidth = 2 * density
        c.drawCircle(b.centerX(), b.centerY(), r, strokePaint)

        val pos = stickPos[kind] ?: PointF(0f, 0f)
        val thumbR = r * 0.3f
        val travel = r * 0.7f
        val tx = b.centerX() + pos.x * travel
        val ty = b.centerY() + pos.y * travel
        fillPaint.color = white((if (pos.x == 0f && pos.y == 0f) 0.25f else 0.5f) * o)
        c.drawCircle(tx, ty, thumbR, fillPaint)
        strokePaint.color = stroke
        strokePaint.strokeWidth = 2 * density
        c.drawCircle(tx, ty, thumbR, strokePaint)
    }

    private fun drawTouchpad(c: Canvas, b: RectF, fill: Int, stroke: Int, o: Float) {
        val radius = 16 * density
        fillPaint.color = fill
        c.drawRoundRect(b, radius, radius, fillPaint)
        strokePaint.color = stroke
        strokePaint.strokeWidth = 2 * density
        c.drawRoundRect(b, radius, radius, strokePaint)
        if (padFingers.isEmpty()) drawText(c, "TOUCHPAD", b, 13 * density, o)
        for (f in padFingers) {
            fillPaint.color = white(0.55f * o)
            c.drawCircle(b.left + f.x * b.width(), b.top + f.y * b.height(), 16 * density, fillPaint)
        }
    }

    /** The body of a button: corner radius follows the roundness (half of the short side = round). */
    private fun bodyRadius(b: RectF, roundness: Float): Float = roundness * min(b.width(), b.height()) / 2

    private fun drawBody(c: Canvas, b: RectF, fill: Int, stroke: Int, roundness: Float) {
        val radius = bodyRadius(b, roundness)
        fillPaint.color = fill
        c.drawRoundRect(b, radius, radius, fillPaint)
        strokePaint.color = stroke
        strokePaint.strokeWidth = 2 * density
        c.drawRoundRect(b, radius, radius, strokePaint)
    }

    private fun drawFace(c: Canvas, kind: Kind, b: RectF, fill: Int, stroke: Int, o: Float, roundness: Float) {
        drawBody(c, b, fill, stroke, roundness)

        val cx = b.centerX()
        val cy = b.centerY()
        val g = min(b.width(), b.height()) * 0.22f
        val a = (o * 255).toInt()
        strokePaint.strokeWidth = 3.5f * density
        path.reset()
        when (kind) {
            Kind.TRIANGLE -> {
                strokePaint.color = android.graphics.Color.argb(a, (0.25f * 255).toInt(), (0.8f * 255).toInt(), (0.65f * 255).toInt())
                path.moveTo(cx, cy - g)
                path.lineTo(cx + g * 0.95f, cy + g * 0.75f)
                path.lineTo(cx - g * 0.95f, cy + g * 0.75f)
                path.close()
            }
            Kind.CIRCLE -> {
                strokePaint.color = android.graphics.Color.argb(a, (0.95f * 255).toInt(), (0.35f * 255).toInt(), (0.4f * 255).toInt())
                path.addCircle(cx, cy, g, Path.Direction.CW)
            }
            Kind.CROSS -> {
                strokePaint.color = android.graphics.Color.argb(a, (0.4f * 255).toInt(), (0.6f * 255).toInt(), 255)
                path.moveTo(cx - g, cy - g)
                path.lineTo(cx + g, cy + g)
                path.moveTo(cx + g, cy - g)
                path.lineTo(cx - g, cy + g)
            }
            else -> {
                strokePaint.color = android.graphics.Color.argb(a, (0.9f * 255).toInt(), (0.55f * 255).toInt(), (0.8f * 255).toInt())
                path.addRect(cx - g, cy - g, cx + g, cy + g, Path.Direction.CW)
            }
        }
        c.drawPath(path, strokePaint)
    }

    private fun drawDirection(c: Canvas, kind: Kind, b: RectF, fill: Int, stroke: Int, o: Float, roundness: Float) {
        drawBody(c, b, fill, stroke, roundness)

        val s = min(b.width(), b.height()) * 0.2f
        val angle = when (kind) {
            Kind.RIGHT -> 90f
            Kind.DOWN -> 180f
            Kind.LEFT -> -90f
            else -> 0f
        }
        c.save()
        c.translate(b.centerX(), b.centerY())
        c.rotate(angle)
        path.reset()
        path.moveTo(0f, -s)
        path.lineTo(s, s * 0.7f)
        path.lineTo(-s, s * 0.7f)
        path.close()
        fillPaint.color = white(0.8f * o)
        c.drawPath(path, fillPaint)
        c.restore()
    }

    private fun drawLabelled(c: Canvas, kind: Kind, b: RectF, fill: Int, stroke: Int, o: Float, roundness: Float) {
        val round = roundness > 0.85f
        drawBody(c, b, fill, stroke, roundness)
        val size = max(10 * density, min(b.width(), b.height()) * (if (round) 0.36f else 0.42f))
        drawText(c, kind.label, b, size, o)
    }
}
