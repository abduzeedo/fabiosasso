package com.fabiosasso.lettrix

import android.animation.ValueAnimator
import android.app.Activity
import android.graphics.*
import android.graphics.drawable.GradientDrawable
import android.media.AudioAttributes
import android.media.SoundPool
import android.os.*
import android.view.*
import android.widget.*
import java.util.concurrent.Executors
import kotlin.math.*

class MainActivity : Activity(), Choreographer.FrameCallback {
    private val prefs by lazy { getSharedPreferences("lettrix", MODE_PRIVATE) }
    private val density get() = resources.displayMetrics.density
    private fun dp(x: Float) = (x*density).roundToInt()
    private val draftingPlate by lazy {
        val image = assets.open("relief-grid.png").use { BitmapFactory.decodeStream(it) }
        android.graphics.drawable.BitmapDrawable(resources,image).apply { gravity = Gravity.FILL }
    }
    private lateinit var root: FrameLayout
    private lateinit var controls: FrameLayout
    private lateinit var board: Board
    private lateinit var vk: Vulkan
    private lateinit var audio: SoundPool
    private val sounds = mutableMapOf<Cue,Int>()
    private val loader = Executors.newSingleThreadExecutor()
    private var stage = Stage(1f,1f)
    private var lexicon: Lexicon? = null
    private var play: Play? = null
    private var screen = Screen.SPLASH
    private var previous = Screen.SPLASH
    private var wordsPage: WordsPage? = null
    private lateinit var spellings: List<String>
    private var poster = Poster.GLOSS
    private val fonts by lazy { Poster.entries.associateWith { it.displayFace(this) } }
    private var collectedCount = 0
    private lateinit var scenes: Map<Poster,Scene>
    private var elapsed = 0f
    private var last = 0L
    private var best = 0
    private val glossary by lazy { Glossary(assets) }
    private var noteWord: String? = null
    private var receipt: TextView? = null
    private var status = ""
    private var reduced = false
    private var running = false
    private val wobble by lazy { DeviceWobble(getSystemService(android.hardware.SensorManager::class.java)) }
    private val coat by lazy { assets.open("plastic.png").use { BitmapFactory.decodeStream(it) } }
    private fun syncSensors() {
        wobble.enable(running && !reduced && (screen == Screen.GAME || screen == Screen.SPLASH))
    }
    private var error: String? = null
    private val ink get() = opaque(poster.ink)
    private var sound = true
    private var tactile = true

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        if (Build.VERSION.SDK_INT < 35) {
            @Suppress("DEPRECATION")
            window.setDecorFitsSystemWindows(false)
        }
        if (Build.VERSION.SDK_INT >= 33) {
            onBackInvokedDispatcher.registerOnBackInvokedCallback(
                android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT, ::exitScreen)
        }
        poster = Poster.entries.getOrElse(prefs.getInt("poster",0)) { Poster.GLOSS }
        best = prefs.getInt("best",0)
        sound = prefs.getBoolean("sound",true)
        tactile = prefs.getBoolean("haptics",true)
        root = FrameLayout(this)
        root.setOnApplyWindowInsetsListener { v, insets ->
            val cutout = insets.getInsets(WindowInsets.Type.displayCutout())
            v.setPadding(cutout.left, maxOf(cutout.top,dp(12f)), cutout.right, cutout.bottom)
            val keyboard = insets.getInsets(WindowInsets.Type.ime()).bottom
            wordsPage?.setPadding(0,0,0,maxOf(0,keyboard-cutout.bottom))
            WindowInsets.CONSUMED
        }
        board = Board(this)
        controls = FrameLayout(this)
        vk = Vulkan(this) {
            android.util.Log.e("Lettrix","Vulkan failed",it)
            error = "Couldn’t start Vulkan on this device."
            layout()
        }
        root.addView(board)
        root.addView(controls)
        root.addView(vk)
        window.attributes = window.attributes.apply {
            layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
        }
        setContentView(root)
        immersive()
        controls.addOnLayoutChangeListener { _,l,t,r,b,ol,ot,or,ob ->
            if (r-l != or-ol || b-t != ob-ot) {
                stage = Stage((r-l)/density,(b-t)/density)
                board.stage = stage
                layout()
            }
        }
        gestures()
        audio = SoundPool.Builder().setMaxStreams(10).setAudioAttributes(
            AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_GAME)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()).build()
        for (cue in Cue.entries) {
            if (cue == Cue.SETTLE) continue
            assets.openFd("cues/" + cue.name.lowercase() + ".wav").use { sounds[cue] = audio.load(it,1) }
        }
        sounds[Cue.SETTLE] = sounds.getValue(Cue.LAND)
        loader.execute {
            fun read(name: String) = assets.open(name).bufferedReader().use { it.readText() }
            val words = assets.open("words.txt").bufferedReader().use { it.readLines() }
            val lex = Lexicon(words.toSet(), read("starters.txt").trim().split(Regex("\\s+")))
            val art = Poster.entries.associateWith { Scene(assets,it,wobble) }
            runOnUiThread {
                if (!isDestroyed) {
                    scenes = art
                    spellings = words
                    lexicon = lex
                    layout()
                }
            }
        }
    }

    private fun cue(c: Cue) {
        if (sound) audio.play(sounds.getValue(c),c.volume,c.volume,1,0,1f)
        if (tactile && (c == Cue.LAND || c == Cue.SCORE))
            root.performHapticFeedback(if (c == Cue.SCORE) HapticFeedbackConstants.CONFIRM else HapticFeedbackConstants.CLOCK_TICK)
    }

    private fun show(next: Screen) {
        screen = next
        syncSensors()
        elapsed = 0f
        last = 0L
        layout()
    }
    private fun start() {
        collectedCount = 0
        play = Play(Round(lexicon ?: return),reduced,::cue)
        show(Screen.GAME)
    }
    private fun exitScreen() {
        wordsPage?.let { it.back(); return }
        when (screen) {
            Screen.INFO -> show(Screen.PAUSE)
            Screen.HELP -> show(previous)
            Screen.GAME -> show(Screen.PAUSE)
            Screen.PAUSE -> show(Screen.GAME)
            Screen.OVER -> show(Screen.SPLASH)
            Screen.SPLASH -> finish()
        }
    }
    @Deprecated("Android back button")
    override fun onBackPressed() = exitScreen()

    private fun gestures() {
        var x = 0f
        var y = 0f
        var id: Int? = null
        var maxTravel = 0f
        board.setOnTouchListener { _, e ->
            val game = play ?: return@setOnTouchListener false
            if (screen != Screen.GAME) return@setOnTouchListener false
            val p = game.run.active
            val dx = e.x/density-x
            val dy = e.y/density-y
            maxTravel = maxOf(maxTravel,abs(dx),abs(dy))
            when (e.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    x = e.x/density
                    y = e.y/density
                    maxTravel = 0f
                    id = if (game.canPlay && y >= 44 && y < stage.keys-58) p?.id else null
                }
                MotionEvent.ACTION_CANCEL, MotionEvent.ACTION_POINTER_DOWN -> id = null
                MotionEvent.ACTION_UP -> if (id != null && p?.id == id && game.canPlay) {
                    when {
                        dy >= 22 && dy >= abs(dx)*.9f -> game.input(Input.DROP)
                        abs(dx) >= 18 && abs(dx) > abs(dy) -> game.input(if (dx < 0) Input.LEFT else Input.RIGHT)
                        maxTravel < 10 -> game.input(Input.FLIP)
                    }
                    id = null
                }
            }
            true
        }
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
        if (keyCode == KeyEvent.KEYCODE_ESCAPE && wordsPage != null) { exitScreen(); return true }
        if (screen != Screen.GAME) return super.onKeyDown(keyCode,event)
        val action = when (keyCode) {
            KeyEvent.KEYCODE_DPAD_LEFT -> Input.LEFT
            KeyEvent.KEYCODE_DPAD_RIGHT -> Input.RIGHT
            KeyEvent.KEYCODE_A -> Input.BACK
            KeyEvent.KEYCODE_D,KeyEvent.KEYCODE_DPAD_UP -> Input.FLIP
            KeyEvent.KEYCODE_SPACE,KeyEvent.KEYCODE_DPAD_DOWN -> Input.DROP
            KeyEvent.KEYCODE_ESCAPE -> { show(Screen.PAUSE); return true }
            else -> return super.onKeyDown(keyCode,event)
        }
        if (event.repeatCount == 0) play?.input(action)
        return true
    }

    private fun shape(color: Int, radius: Float, border: Float = 0f) = GradientDrawable().apply {
        setColor(opaque(color))
        cornerRadius = dp(radius).toFloat()
        if (border > 0) setStroke(dp(border),ink)
    }

    private fun label(text: String,x: Float,y: Float,w: Float,h: Float,size: Float,
                      mono: Boolean = false,action: (() -> Unit)? = null): TextView {
        val v = TextView(this)
        v.text = text
        v.gravity = Gravity.CENTER
        v.setTextSize(android.util.TypedValue.COMPLEX_UNIT_DIP,size)
        v.setTextColor(ink)
        v.typeface = when {
            mono -> Typeface.MONOSPACE
            text.length > 48 || text == "Ⅱ" || text == "↺" -> Typeface.DEFAULT_BOLD
            else -> fonts.getValue(poster)
        }
        if (mono) v.letterSpacing = .08f
        if (action != null) {
            v.setOnClickListener { action() }
            v.isFocusable = true
            v.accessibilityDelegate = object : View.AccessibilityDelegate() {
                override fun onInitializeAccessibilityNodeInfo(host: View, info: android.view.accessibility.AccessibilityNodeInfo) {
                    super.onInitializeAccessibilityNodeInfo(host,info)
                    info.className = Button::class.java.name
                }
            }
        }
        controls.addView(v, FrameLayout.LayoutParams(dp(w),dp(h)).apply {
            leftMargin = dp(x-w/2)
            topMargin = dp(y-h/2)
        })
        return v
    }

    private fun TextView.plastic() {
        if (poster != Poster.GLOSS) return
        foreground = object : android.graphics.drawable.Drawable() {
            private val paint = Paint(Paint.FILTER_BITMAP_FLAG)
            private val src = Rect()
            private val dst = Rect()
            override fun draw(canvas: Canvas) {
                val r = min(bounds.height(),bounds.width()) / 2
                fun strip(a: Int,b: Int,left: Int,right: Int) {
                    src.set(a,0,b,coat.height)
                    dst.set(left,bounds.top,right,bounds.bottom)
                    if (!dst.isEmpty) canvas.drawBitmap(coat,src,dst,paint)
                }
                strip(0,96,bounds.left,bounds.left+r)
                strip(96,104,bounds.left+r,bounds.right-r)
                strip(104,200,bounds.right-r,bounds.right)
            }
            override fun setAlpha(alpha: Int) { paint.alpha = alpha }
            override fun setColorFilter(filter: ColorFilter?) { paint.colorFilter = filter }
            override fun getOpacity() = PixelFormat.TRANSLUCENT
        }
        elevation = dp(3f).toFloat()
        if (!reduced) {
            val animator = android.animation.StateListAnimator()
            fun press(pressed: Boolean) = android.animation.ObjectAnimator.ofPropertyValuesHolder(this,
                android.animation.PropertyValuesHolder.ofFloat("scaleY",if (pressed) .91f else 1f),
                android.animation.PropertyValuesHolder.ofFloat("scaleX",if (pressed) 1.02f else 1f),
                android.animation.PropertyValuesHolder.ofFloat("translationY",if (pressed) dp(2f).toFloat() else 0f)
            ).apply {
                duration = if (pressed) 70 else 290
                if (!pressed) interpolator = android.view.animation.OvershootInterpolator(2.1f)
            }
            animator.addState(intArrayOf(android.R.attr.state_pressed),press(true))
            animator.addState(intArrayOf(),press(false))
            stateListAnimator = animator
        }
    }

    private fun primary(text: String,y: Float,action: () -> Unit) {
        val w = if (text == "Play   →") 144f else 182f
        val x = stage.w/2
        label("",x + if (poster == Poster.GLOSS) 0 else -3,y+3,w,48f,1f).background =
            shape(if (poster == Poster.GLOSS) 0xb33817 else ink,poster.radius)
        label(text,x,y,w,48f,20f,action=action).apply {
            background = shape(poster.key,poster.radius)
            plastic()
        }
    }

    private fun pauseMenu(game: Play) {
        val x = stage.w/2
        val h = stage.h
        val width = min(stage.w-48,340f)
        val left = x-width/2
        val accent = if (poster == Poster.RELIEF) 0x23757b else poster.key
        val filled = if (game.run.level >= 12) 5 else game.run.found.size % 5
        label("LEVEL " + game.run.level,x-53,h*.065f,82f,28f,12f,true)
        repeat(5) { i ->
            label("",x+5+i*19,h*.065f,15f,7f,1f).apply {
                background = shape(if (i < filled) accent else ink,4f)
                if (i >= filled) alpha = .16f
            }
        }
        listOf("SCORE" to game.score,"WORDS" to game.run.found.size,"BEST" to best).forEachIndexed { i,pair ->
            val cx = x+(i-1)*width/3
            label(pair.first,cx,h*.36f-14,width/3,20f,11f,true)
            label(number(pair.second),cx,h*.36f+9,width/3,32f,22f)
        }
        val y = h*.49f
        label("",x-35,y+4,width-70,56f,1f).background =
            shape(if (poster == Poster.GLOSS) 0xb33817 else ink,poster.radius)
        label("▶   Resume",x-35,y,width-70,56f,20f) { show(Screen.GAME) }.apply {
            background = shape(poster.key,poster.radius)
            contentDescription = "Resume"
            plastic()
        }
        label("↺",x+width/2-28,y,56f,56f,28f,action=::start).apply {
            background = shape(ink,poster.radius)
            setTextColor(opaque(poster.paper))
            contentDescription = "Start over"
            plastic()
        }

        fun feedback(title: String,key: String,enabled: Boolean,start: Float,change: (Boolean) -> Unit) {
            val toggle = Switch(this).apply {
                text = title
                setTextColor(ink)
                typeface = fonts.getValue(poster)
                setTextSize(android.util.TypedValue.COMPLEX_UNIT_DIP,16f)
                isChecked = enabled
                isSoundEffectsEnabled = false
                showText = false
                switchMinWidth = dp(48f)
                thumbDrawable = android.graphics.drawable.InsetDrawable(
                    shape(Color.WHITE,14f).apply { setSize(dp(22f),dp(22f)) },dp(3f))
                trackDrawable = shape(accent,14f).apply { setSize(dp(48f),dp(28f)) }
                trackTintList = android.content.res.ColorStateList(
                    arrayOf(intArrayOf(android.R.attr.state_checked), intArrayOf()),
                    intArrayOf(opaque(accent),opaque(ink) and 0x55ffffff))
                setOnCheckedChangeListener { _,checked ->
                    prefs.edit().putBoolean(key,checked).apply()
                    change(checked)
                }
            }
            controls.addView(toggle,FrameLayout.LayoutParams(dp(width/2-12),dp(48f)).apply {
                leftMargin = dp(start)
                topMargin = dp(h*.62f-24)
            })
        }
        feedback("Sound","sound",sound,left) {
            sound = it
            if (it) cue(Cue.POP)
        }
        feedback("Haptics","haptics",tactile,x+12) {
            tactile = it
            if (it) root.performHapticFeedback(HapticFeedbackConstants.CONFIRM)
        }
        label("Style",left+32,h*.745f,64f,44f,16f).gravity = Gravity.CENTER_VERTICAL
        posterPicker(x+width/2)
        val available = width - 20
        var startX = left
        fun secondary(title: String, fraction: Float, action: () -> Unit) {
            val w = available * fraction
            fun face(pressed: Boolean) = GradientDrawable().apply {
                cornerRadius = dp(min(12f,poster.radius)).toFloat()
                val rgb = ink and 0xffffff
                setColor(rgb or (if (pressed) 0x21000000 else 0x09000000))
                setStroke(dp(1f),rgb or (if (pressed) 0xa6000000.toInt() else 0x47000000))
            }
            label(title,startX+w/2,h*.88f,w,46f,14f,action=action).apply {
                background = android.graphics.drawable.StateListDrawable().apply {
                    addState(intArrayOf(android.R.attr.state_pressed),face(true))
                    addState(intArrayOf(),face(false))
                }
            }
            startX += w + 10
        }
        secondary("How to play",.42f) {
            previous = Screen.PAUSE
            show(Screen.HELP)
        }
        secondary("Words",.32f,::dictionary)
        secondary("Info",.26f) { show(Screen.INFO) }
    }

    private fun posterPicker(right: Float) {
        val pitch = 44f
        for (style in Poster.entries) {
            val x = right-20 + pitch * (style.ordinal-2)
            val active = style == poster
            val button = label("A",x,stage.h*.745f,36f,36f,21f) {
                prefs.edit().putInt("poster",style.ordinal).apply()
                poster = style
                elapsed = 0f
                layout()
            }
            button.typeface = fonts.getValue(style)
            button.background = shape(style.paper,7f,if (active) 1.6f else 0f)
            button.elevation = dp(2f).toFloat()
            button.setTextColor(when (style) {
                Poster.GLOSS -> Color.BLACK
                Poster.PUNCH -> opaque(style.key)
                Poster.RELIEF -> Color.WHITE
            })
            button.setShadowLayer(2f,-3f,4f,if (style == Poster.PUNCH) Color.BLACK else 0x77000000)
            button.contentDescription = style.name.lowercase().replaceFirstChar { it.uppercase() } + " poster"
            button.isSelected = active
        }
    }

    private fun layout() {
        if (stage.w < 2) return
        settled = false
        controls.removeAllViews()
        noteWord = null
        receipt = null
        status = ""
        val s = stage
        val x = s.w/2
        val h = s.h
        if (poster == Poster.RELIEF) root.background = draftingPlate
        else root.setBackgroundColor(opaque(poster.paper))
        board.poster = poster
        board.play = if (screen == Screen.GAME) play else null
        board.invalidate()
        if (error != null || lexicon == null || !vk.ready) {
            label(error ?: "Loading letters…",x,h/2,s.w,64f,15f)
            return
        }
        when (screen) {
            Screen.SPLASH -> {
                label("MAKE WORDS FROM FALLING LETTERS",x,h*.58f-36,s.w,24f,10f,true)
                primary("Play   →",h*.58f+16,::start)
            }
            Screen.GAME -> {
                label("Ⅱ",s.w-36,20f,44f,44f,20f) { show(Screen.PAUSE) }.contentDescription = "Pause"
                label("SCORE",s.edge+25,s.keys-29,50f,16f,10f,true).gravity = Gravity.START or Gravity.CENTER_VERTICAL
                label("NEXT",s.w-s.edge-20,s.keys-29,40f,16f,10f,true).gravity = Gravity.END or Gravity.CENTER_VERTICAL
                receipt = label("",x,s.keys-66,s.strip,48f,13f).apply {
                    maxLines = 3
                    ellipsize = android.text.TextUtils.TruncateAt.END
                    includeFontPadding = false
                    accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
                }
                updateStatus()
            }
            Screen.PAUSE -> pauseMenu(requireNotNull(play))
            Screen.OVER -> {
                val game = requireNotNull(play)
                label("Game over",x,h*.19f,s.w,52f,26f)
                val y = h*.52f
                val gap = min(46f,h*.067f)
                listOf("WORDS" to game.run.found.size,"LEVEL" to game.run.level,"BEST" to best).forEachIndexed { i,pair ->
                    val cx = x + (i-1)*min(106f,s.w*.29f)
                    label(pair.first,cx,y-12,94f,20f,10f,true)
                    label(number(pair.second),cx,y+10,106f,26f,17f)
                }
                primary("Play again",y+gap*1.5f,::start)
                label("Words",x,y+gap*2.7f,160f,42f,16f,action=::dictionary)
            }
            Screen.INFO, Screen.HELP -> {
                s.demo = null
                controls.addView(GuidePage(this,poster,screen == Screen.HELP,requireNotNull(play),s,
                    ::exitScreen,::dictionary) {
                    elapsed = 0f
                    settled = false
                })
            }
        }
    }

    private fun dictionary() {
        if (wordsPage != null) return
        // Keep the paused simulation alive while the full-screen page takes over input.
        val page = WordsPage(this,poster,loader,glossary,spellings,
            play?.run?.found.orEmpty().asReversed().distinct(),
            prefs.getStringSet("collection",emptySet()).orEmpty().sorted()) {
            root.removeView(wordsPage)
            wordsPage = null
            controls.visibility = View.VISIBLE
            immersive()
        }
        controls.visibility = View.INVISIBLE
        wordsPage = page
        root.addView(page,FrameLayout.LayoutParams(-1,-1))
        root.requestApplyInsets()
    }

    private fun updateStatus() {
        val p = play ?: return
        val run = p.run
        if (run.found.size > collectedCount) {
            val saved = prefs.getStringSet("collection",emptySet()).orEmpty().toMutableSet()
            saved.addAll(run.found.subList(collectedCount,run.found.size))
            prefs.edit().putStringSet("collection",saved).apply()
            collectedCount = run.found.size
        }
        if (run.score > best) {
            best = run.score
            prefs.edit().putInt("best",best).apply()
        }
        val key = "${run.active?.id}:${run.active?.letter}:${run.score}:${p.score}"
        if (status == key && noteWord == p.noteWord) return
        status = key
        val word = p.noteWord
        if (word == null) {
            noteWord = null
            receipt?.text = if (p.receipt.isEmpty()) "" else "CLEARED   " + p.receipt
        } else if (noteWord != word) {
            noteWord = word
            val view = receipt ?: return
            view.text = p.receipt + "   +" + number(p.earned)
            loader.execute {
                val meaning = glossary.lookup(word)?.second ?: return@execute
                runOnUiThread {
                    if (view !== receipt || word != noteWord) return@runOnUiThread
                    val text = android.text.SpannableString("$word  $meaning")
                    text.setSpan(android.text.style.StyleSpan(Typeface.BOLD),0,word.length,0)
                    if (poster == Poster.GLOSS)
                        text.setSpan(android.text.style.ForegroundColorSpan(opaque(0xb33215)),0,word.length,0)
                    view.typeface = Typeface.create("sans-serif-medium",Typeface.NORMAL)
                    view.text = text
                    if (!reduced) {
                        view.alpha = 0f
                        view.animate().alpha(1f).setDuration(200).start()
                    }
                }
            }
        }
        board.contentDescription = "Score " + number(p.score) + ", next " + run.queue.joinToString { it[0].toString() }
    }

    private fun immersive() {
        window.insetsController?.apply {
            systemBarsBehavior = WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            hide(WindowInsets.Type.systemBars())
        }
    }

    override fun onWindowFocusChanged(focused: Boolean) {
        super.onWindowFocusChanged(focused)
        if (focused) immersive()
    }

    override fun onResume() {
        super.onResume()
        running = true
        loaded = false
        reduced = !ValueAnimator.areAnimatorsEnabled()
        syncSensors()
        last = 0
        Choreographer.getInstance().postFrameCallback(this)
    }

    override fun onPause() {
        running = false
        syncSensors()
        Choreographer.getInstance().removeFrameCallback(this)
        if (screen == Screen.GAME) show(Screen.PAUSE)
        super.onPause()
    }

    private var settled = false
    private var loaded = false
    override fun doFrame(now: Long) {
        if (!running) return
        Choreographer.getInstance().postFrameCallback(this)
        if (lexicon == null || !vk.ready || stage.w < 2) { loaded = false; return }
        if (!loaded) { layout(); loaded = true; last = 0 }
        val dt = if (last == 0L) 0f else (now-last)/1e9f
        last = now
        if (wobble.step(dt)) settled = false
        if (wordsPage != null || (settled && screen != Screen.GAME)) return
        elapsed += min(dt,.09f)
        if (screen == Screen.GAME) {
            play?.tick(dt)
            updateStatus()
            board.invalidate()
            if (play?.over == true) show(Screen.OVER)
        }
        // Keep the final image of menu screens without repeatedly painting it.
        val submitted = vk.submit(scenes.getValue(poster),stage,screen,play,elapsed,reduced)
        settled = submitted && screen != Screen.GAME && (reduced || (screen != Screen.HELP && elapsed >= .8f))
    }

    override fun onDestroy() {
        vk.close()
        audio.release()
        loader.shutdownNow()
        super.onDestroy()
    }
}
