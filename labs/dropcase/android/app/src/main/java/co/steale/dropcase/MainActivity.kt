package co.steale.dropcase

import android.animation.ValueAnimator
import android.app.Activity
import android.app.AlertDialog
import android.content.pm.ActivityInfo
import android.content.res.Configuration
import android.graphics.*
import android.graphics.drawable.GradientDrawable
import android.media.AudioAttributes
import android.media.SoundPool
import android.os.*
import android.view.*
import android.widget.*
import java.util.concurrent.Executors
import kotlin.math.*

class DropcaseApplication : android.app.Application() {
    override fun onCreate() {
        super.onCreate()
        if (gamesConfigured()) com.google.android.gms.games.PlayGamesSdk.initialize(this)
    }
}

class MainActivity : Activity(), Choreographer.FrameCallback {
    private val prefs by lazy { getSharedPreferences("dropcase", MODE_PRIVATE) }
    private val cloudProgress by lazy { CloudProgress(this, prefs) }
    internal val cloudProgressStatus get() = cloudProgress.status
    internal fun retryCloudProgress() = cloudProgress.schedule(immediate = true)

    internal fun cloudProgressChanged() {
        val restoredBest = prefs.getInt("best", 0)
        if (restoredBest > best) {
            best = restoredBest
            if (screen == Screen.SPLASH && rankingPage == null) layout()
        }
        wordsPage?.refreshWords()
        rankingPage?.cloudStatusChanged()
    }

    internal fun playGamesConnected() {
        playAuthenticated = true
        cloudProgress.schedule(immediate = true)
    }
    private val density get() = resources.displayMetrics.density
    private fun dp(x: Float) = (x*density).roundToInt()
    private val draftingPlate by lazy {
        val image = assets.open("relief-grid.png").use { BitmapFactory.decodeStream(it) }
        android.graphics.drawable.BitmapDrawable(resources,image).apply { gravity = Gravity.FILL }
    }
    private lateinit var root: FrameLayout
    private lateinit var viewport: ScrollView
    private lateinit var sceneContainer: FrameLayout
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
    private var rankingPage: RankingsPage? = null
    private val config by lazy { org.json.JSONObject(assets.open("ranking.json").bufferedReader().use { it.readText() }) }
    private fun target(day: Long) = config.getJSONArray("words").let { it.getString((day % it.length()).toInt()) }
    private var clue: TextView? = null
    private var bulb: ImageButton? = null
    private var splashDay = 0L
    private fun hint(word: String) = config.getJSONObject("clues").getString(word) + " · " + word.length + " letters"
    private fun dailyDeck(): DailyDeck {
        val day = System.currentTimeMillis()/86400000L
        val openings = config.getJSONArray("openings")
        fun strings(array: org.json.JSONArray) = List(array.length()) { array.getString(it) }
        return DailyDeck(strings(openings.getJSONArray((day % openings.length()).toInt())), strings(config.getJSONArray("deck")), day)
    }
    private var wordsPage: WordsPage? = null
    private lateinit var spellings: List<String>
    private var poster = Poster.GLOSS
    private val fonts by lazy { Poster.entries.associateWith { it.displayFace(this) } }
    private var collectedCount = 0
    private lateinit var scenes: Map<Poster,Scene>
    private var elapsed = 0f
    private var last = 0L
    private var best = 0
    private val glossary by lazy { Glossary(applicationContext) }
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

    private fun adaptDisplay(config: Configuration) {
        val orientation = if (config.smallestScreenWidthDp >= 600 || isInMultiWindowMode)
            ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED else ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
        if (requestedOrientation != orientation) requestedOrientation = orientation
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        adaptDisplay(newConfig)
        root.requestApplyInsets()
    }

    private fun sizeScene() {
        // Short freeform windows can scroll menus. A live board always fits the window.
        val minHeight = when (screen) {
            Screen.GAME -> 0
            Screen.HELP, Screen.INFO -> dp(420f)
            else -> dp(540f)
        }
        if (sceneContainer.minimumHeight != minHeight) sceneContainer.minimumHeight = minHeight
    }

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        Thread({
            if (glossary.refreshDisplayPolicy()) runOnUiThread {
                if (!isDestroyed) {
                    wordsPage?.refreshWords()
                    noteWord = null
                    status = ""
                    if (screen == Screen.GAME) updateStatus()
                }
            }
        }, "Dropcase word display policy").start()
        adaptDisplay(resources.configuration)
        if (Build.VERSION.SDK_INT < 35) {
            @Suppress("DEPRECATION")
            window.setDecorFitsSystemWindows(false)
        }
        if (Build.VERSION.SDK_INT >= 33) {
            onBackInvokedDispatcher.registerOnBackInvokedCallback(
                android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT, ::exitScreen)
        }
        poster = Poster.entries.getOrElse(prefs.getInt("poster",0)) { Poster.GLOSS }
        if (prefs.contains("tag")) prefs.edit().remove("tag").apply()
        best = prefs.getInt("best",0)
        sound = prefs.getBoolean("sound",true)
        tactile = prefs.getBoolean("haptics",true)
        root = FrameLayout(this)
        root.setOnApplyWindowInsetsListener { v, insets ->
            val cutout = insets.getInsets(WindowInsets.Type.displayCutout())
            v.setPadding(cutout.left, maxOf(cutout.top,dp(12f)), cutout.right, cutout.bottom)
            val keyboard = insets.getInsets(WindowInsets.Type.ime()).bottom
            (rankingPage ?: wordsPage)?.setPadding(0,0,0,maxOf(0,keyboard-cutout.bottom))
            WindowInsets.CONSUMED
        }
        board = Board(this)
        controls = FrameLayout(this)
        vk = Vulkan(this) {
            android.util.Log.e("Dropcase","Vulkan failed",it)
            error = "Couldn’t start Vulkan on this device."
            layout()
        }
        sceneContainer = FrameLayout(this).apply {
            addView(board)
            addView(controls)
            addView(vk)
        }
        sizeScene()
        viewport = ScrollView(this).apply {
            isFillViewport = true
            isVerticalScrollBarEnabled = false
            overScrollMode = View.OVER_SCROLL_IF_CONTENT_SCROLLS
            addView(sceneContainer,FrameLayout.LayoutParams(-1,-2))
        }
        root.addView(viewport)
        window.attributes = window.attributes.apply {
            layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
        }
        setContentView(root)
        immersive()
        controls.addOnLayoutChangeListener { _,l,t,r,b,ol,ot,or,ob ->
            if (r-l != or-ol || b-t != ob-ot) {
                stage = Stage((r-l)/density,(b-t)/density).also { it.demo = stage.demo }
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

    private var pendingChallenge: Boolean? = null
    private fun enterPage(view: View, theme: Boolean = false) {
        if (reduced) return
        view.animate().cancel()
        view.alpha = if (theme) .55f else .18f
        view.translationY = dp(if (theme) 0f else 14f).toFloat()
        view.scaleX = if (theme) .94f else .985f
        view.scaleY = view.scaleX
        view.animate().alpha(1f).translationY(0f).scaleX(1f).scaleY(1f)
            .setDuration(if (theme) 360 else 245)
            .setInterpolator(android.view.animation.OvershootInterpolator(if (theme) 1.25f else .55f)).start()
    }

    private fun show(next: Screen) {
        if (next == Screen.SPLASH) play = null
        if (next != screen) stage.demo = null
        screen = next
        viewport.scrollTo(0,0)
        sizeScene()
        syncSensors()
        elapsed = 0f
        last = 0L
        layout()
        enterPage(controls)
    }
    private fun start() = begin(screen != Screen.SPLASH && play?.run?.challenge == true)
    private fun begin(challenge: Boolean) {
        if (screen == Screen.SPLASH && !prefs.getBoolean("didPractice",false)) {
            pendingChallenge = challenge
            previous = Screen.SPLASH
            show(Screen.HELP)
            return
        }
        collectedCount = 0
        play = Play(Round(lexicon ?: return, dailyDeck = if (challenge) dailyDeck() else null).apply { target = this@MainActivity.target(day) },reduced,::cue)
        show(Screen.GAME)
    }
    private fun exitScreen() {
        rankingPage?.let { it.back(); return }
        wordsPage?.let { it.back(); return }
        when (screen) {
            Screen.INFO -> show(Screen.PAUSE)
            Screen.HELP -> {
                val challenge = pendingChallenge
                pendingChallenge = null
                if (challenge != null || stage.demo?.lesson == 3) {
                    prefs.edit().putBoolean("didPractice",true).apply()
                    cloudProgress.schedule()
                }
                if (challenge != null) begin(challenge) else show(previous)
            }
            Screen.GAME -> show(Screen.PAUSE)
            Screen.PAUSE -> show(if (play == null) Screen.SPLASH else Screen.GAME)
            Screen.OVER -> returnHome()
            Screen.SPLASH -> finish()
        }
    }
    // API 33+ gestures use onBackInvokedDispatcher in onCreate. API 30–32 need this fallback.
    @android.annotation.SuppressLint("GestureBackNavigation")
    @Deprecated("Android back button")
    override fun onBackPressed() = exitScreen()

    private fun gestures() {
        var x = 0f
        var y = 0f
        var id: Int? = null
        var maxTravel = 0f
        board.isSoundEffectsEnabled = false
        board.setOnClickListener { if (screen == Screen.GAME && play?.canPlay == true) play?.input(Input.FLIP) }
        board.setOnTouchListener { view, e ->
            val game = play ?: return@setOnTouchListener false
            if (screen != Screen.GAME) return@setOnTouchListener false
            val p = game.run.active
            val dx = e.x/density-x
            val dy = e.y/density-y
            maxTravel = maxOf(maxTravel,abs(dx),abs(dy))
            when (e.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    viewport.requestDisallowInterceptTouchEvent(true)
                    x = e.x/density
                    y = e.y/density
                    maxTravel = 0f
                    id = if (game.canPlay && y >= stage.headerY*2 && y < stage.caption-25) p?.id else null
                }
                MotionEvent.ACTION_CANCEL, MotionEvent.ACTION_POINTER_DOWN -> id = null
                MotionEvent.ACTION_UP -> if (id != null && p?.id == id && game.canPlay) {
                    gestureInput(dx,dy,maxTravel)?.let {
                        if (it == Input.FLIP) view.performClick() else game.input(it)
                    }
                    id = null
                }
            }
            true
        }
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
        if (keyCode == KeyEvent.KEYCODE_ESCAPE && (wordsPage != null || rankingPage != null)) { exitScreen(); return true }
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

    private fun primary(text: String,y: Float,w: Float,action: () -> Unit) {
        val height = 54f
        val x = stage.w/2
        label("",x + if (poster == Poster.GLOSS) 0 else -3,y+3,w,height,1f).background =
            shape(if (poster == Poster.GLOSS) 0xb33817 else ink,poster.radius)
        label(text,x,y,w,height,20f,action=action).apply {
            background = shape(poster.key,poster.radius)
            plastic()
        }
    }

    private fun homeButton() {
        label("‹  Home",56f,27f,96f,48f,17f,action=::returnHome).contentDescription = "Home"
    }

    private fun returnHome() {
        val round = play?.run
        val unposted = screen == Screen.OVER && round != null && round.score > 0 &&
            prefs.getString("posted","") != round.roundID
        if (screen == Screen.OVER && !unposted) show(Screen.SPLASH)
        else AlertDialog.Builder(this)
            .setTitle("Return home?")
            .setMessage(if (unposted) "You’ll lose the chance to post this score." else "This will end your round.")
            .setNegativeButton("Cancel",null)
            .setPositiveButton("Go home") { _, _ -> show(Screen.SPLASH) }
            .show()
    }

    private fun pauseMenu(game: Play?) {
        val x = stage.w/2
        val h = stage.h
        val width = min(stage.w-48,340f)
        val left = x-width/2
        val accent = if (poster == Poster.RELIEF) 0x23757b else poster.key
        if (game == null) {
            val count = prefs.getStringSet("collection",emptySet()).orEmpty().size
            listOf("BEST" to best,"WORDS" to count).forEachIndexed { i,pair ->
                val cx = x+(i-.5f)*width*.4f
                label(pair.first,cx,h*.36f-14,width/3,20f,11f,true)
                label(number(pair.second),cx,h*.36f+9,width/3,32f,22f)
            }
        } else {
            homeButton()
            val filled = if (game.run.level >= 12) 5 else game.run.found.size % 5
            val levelX = max(155f,x-53)
            label("LEVEL " + game.run.level,levelX,h*.065f,82f,28f,12f,true)
            repeat(5) { i ->
                label("",levelX+58+i*19,h*.065f,15f,7f,1f).apply {
                    background = shape(if (i < filled) accent else ink,4f)
                    if (i >= filled) alpha = .16f
                }
            }
            listOf("SCORE" to game.score,"WORDS" to game.run.found.size,"BEST" to best).forEachIndexed { i,pair ->
                val cx = x+(i-1)*width/3
                label(pair.first,cx,h*.36f-14,width/3,20f,11f,true)
                label(number(pair.second),cx,h*.36f+9,width/3,32f,22f)
            }

        }

        val row = (h*.09f).coerceIn(52f,74f)
        val actionHeight = if (game == null) 54f else 56f
        val actionTop = h-24-actionHeight
        val actionY = actionTop+actionHeight/2
        val statsBottom = h*.36f+24
        val spacing = (actionTop-statsBottom-2*row-64)/3
        val middle = statsBottom+spacing+row
        val linksY = actionTop-spacing-32
        val inset = if (width < 300) 12f else 18f
        val gap = if (width < 300) 6f else 11f
        val radius = min(24f,poster.radius)
        label("",x,middle+3,width,row*2,1f).apply {
            background = shape(ink,radius)
            alpha = .08f
        }
        label("",x,middle,width,row*2,1f).background = GradientDrawable().apply {
            cornerRadius = dp(radius).toFloat()
            setColor(if (poster == Poster.PUNCH) 0x30ffffff else 0xa6ffffff.toInt())
            setStroke(dp(1f),(ink and 0xffffff) or 0x19000000)
        }
        label("",x,middle,width-2*inset,1f,1f).setBackgroundColor((ink and 0xffffff) or 0x21000000)
        fun feedback(title: String,key: String,enabled: Boolean,start: Float,change: (Boolean) -> Unit) {
            val toggle = Switch(this).apply {
                text = title
                setTextColor(ink)
                typeface = fonts.getValue(poster)
                setTextSize(android.util.TypedValue.COMPLEX_UNIT_DIP,if (width < 300) 14f else 16f)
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
            controls.addView(toggle,FrameLayout.LayoutParams(dp(width/2-inset-gap),dp(48f)).apply {
                leftMargin = dp(start)
                topMargin = dp(middle-row/2-24)
            })
        }
        feedback("Sound","sound",sound,left+inset) {
            sound = it
            if (it) cue(Cue.POP)
        }
        feedback("Haptics","haptics",tactile,x+gap) {
            tactile = it
            if (it) root.performHapticFeedback(HapticFeedbackConstants.CONFIRM)
        }
        val styleWidth = width - 2*inset - 132f
        label("Style & icon",left+inset+styleWidth/2,middle+row/2,styleWidth,44f,if (styleWidth < 110) 14f else 16f).gravity = Gravity.CENTER_VERTICAL
        posterPicker(x+width/2-inset,middle+row/2)
        val third = (width - 20)/3
        secondary("How to play","help",x-third-10,linksY,third,true) {
            previous = Screen.PAUSE
            show(Screen.HELP)
        }
        secondary("Words","book",x,linksY,third,true,::dictionary)
        secondary("Info","info",x+third+10,linksY,third,true) { show(Screen.INFO) }
        if (game == null) {
            primary("Done",actionY,width) { show(Screen.SPLASH) }
        } else {
            val y = actionY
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
        }
    }

    private fun posterPicker(right: Float,y: Float) {
        val pitch = 44f
        for (style in Poster.entries) {
            val x = right-20 + pitch * (style.ordinal-2)
            val active = style == poster
            val button = label("",x,y,36f,36f,21f) {
                changeLauncherIcon(style)
                prefs.edit().putInt("poster",style.ordinal).apply()
                poster = style
                elapsed = 0f
                layout()
                enterPage(controls,true)
            }
            val preview = when (style) {
                Poster.GLOSS -> R.drawable.dc_gloss_preview
                Poster.PUNCH -> R.drawable.dc_punch_preview
                Poster.RELIEF -> R.drawable.dc_relief_preview
            }
            button.background = shape(style.paper,8f,if (active) 1.6f else 0f)
            button.foreground = android.graphics.drawable.InsetDrawable(getDrawable(preview),dp(3f))
            button.clipToOutline = true
            button.elevation = dp(2f).toFloat()
            button.contentDescription = style.name.lowercase().replaceFirstChar { it.uppercase() } + " style and app icon"
            button.isSelected = active
        }
    }

    private val menuArt by lazy {
        listOf("star","cup","gear","help","book","info").associateWith { name ->
            assets.open("menu-" + name + ".png").use { BitmapFactory.decodeStream(it) }
        }
    }

    private fun secondary(title: String, icon: String, x: Float, y: Float, width: Float,
                          stacked: Boolean = false, click: () -> Unit) {
        val edge = when (poster) {
            Poster.GLOSS -> 0xd5c8b4
            Poster.RELIEF -> 0xaebfc9
            Poster.PUNCH -> ink
        }
        val face = when (poster) {
            Poster.GLOSS -> 0xfff6e4
            Poster.RELIEF -> 0xe8eef2
            Poster.PUNCH -> 0xffdf73
        }
        val radius = min(18f,poster.radius)
        val depth = dp(3f)
        val side = if (poster == Poster.PUNCH) depth else 0
        val height = if (stacked) 64f else 46f
        val top = GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM,
            intArrayOf(if (poster == Poster.PUNCH) opaque(face) else Color.WHITE,opaque(face))).apply {
            cornerRadius = dp(radius).toFloat()
            setStroke(dp(1f),opaque(edge))
        }
        val base = shape(edge,radius)
        val layers = android.graphics.drawable.LayerDrawable(arrayOf(base,top)).apply {
            setLayerInset(0,0,depth,side,0)
            setLayerInset(1,side,0,0,depth)
        }
        label(title,x,y+1.5f,width,height+3,if (stacked) 15f else 16f,action=click).apply {
            background = layers
            val size = dp(if (stacked) 28f else 24f)
            val image = android.graphics.drawable.BitmapDrawable(resources,menuArt.getValue(icon))
            image.setBounds(0,0,size,size)
            compoundDrawablePadding = dp(if (stacked) 1f else 6f)
            setSingleLine()
            includeFontPadding = false
            val available = dp(width-8)-side - if (stacked) 0 else size+compoundDrawablePadding
            if (paint.measureText(title) > available) {
                setTextSize(android.util.TypedValue.COMPLEX_UNIT_PX,textSize*available/paint.measureText(title))
            }
            val inset = if (stacked) 0 else maxOf(0,(dp(width)-side-size-compoundDrawablePadding-paint.measureText(title).roundToInt())/2)
            // TextView pins a top drawable to the padding, even with CENTER gravity.
            // Center the icon and label together within the raised face.
            val vertical = if (stacked) maxOf(0,(dp(height)-size-compoundDrawablePadding-lineHeight)/2) else 0
            setPadding(inset+side,vertical,inset,vertical+depth)
            if (stacked) setCompoundDrawables(null,image,null,null)
            else setCompoundDrawables(image,null,null,null)
            if (!reduced) {
                fun press(down: Boolean) = android.animation.ObjectAnimator.ofPropertyValuesHolder(this,
                    android.animation.PropertyValuesHolder.ofFloat(View.TRANSLATION_Y,if (down) depth.toFloat() else 0f),
                    android.animation.PropertyValuesHolder.ofFloat(View.SCALE_X,if (down) .96f else 1f),
                    android.animation.PropertyValuesHolder.ofFloat(View.SCALE_Y,if (down) .96f else 1f)).apply {
                    duration = if (down) 90L else 320L
                    interpolator = android.view.animation.OvershootInterpolator(if (down) 0f else 2f)
                }
                val down = press(true)
                val up = press(false)
                stateListAnimator = android.animation.StateListAnimator().apply {
                    addState(intArrayOf(android.R.attr.state_pressed),down)
                    addState(intArrayOf(),up)
                }
            }
        }
    }

    private fun homeMenu(x: Float) {
        val layout = stage.home
        val width = layout.menuWidth
        val left = x-width/2
        val height = layout.dailyHeight
        val subtitle = if (poster == Poster.PUNCH) "MAKE WORDS FROM FALLING LETTERS." else "Make words from falling letters."
        label(subtitle,x,layout.subtitleY,width,layout.subtitleHeight,layout.subtitleSize.toFloat()).apply {
            includeFontPadding = false
            maxLines = 1
            setAutoSizeTextTypeUniformWithConfiguration(13,layout.subtitleSize,1,android.util.TypedValue.COMPLEX_UNIT_DIP)
        }
        val playStart = controls.childCount
        primary("Play",layout.playY,width,::start)
        val cardStart = controls.childCount
        splashDay = System.currentTimeMillis()/86400000L
        val hint = hint(target(splashDay)).replace(" letters", "\u00a0letters")
        val mid = layout.dailyY
        val cool = poster == Poster.RELIEF
        val edge = opaque(if (cool) 0x80bdb6 else 0xe4a02a)
        val radius = if (poster == Poster.GLOSS) 24f else 6f
        label("",x,mid+4,width,height,1f).background = shape(edge,radius)
        val card = LinearLayout(this).apply cardView@{
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(12f),0,dp(12f),0)
            background = GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM,if (cool)
                intArrayOf(Color.WHITE,opaque(0xd4f4ed)) else intArrayOf(opaque(0xfff8e5),opaque(0xffdf88))).apply {
                cornerRadius = dp(radius).toFloat()
                setStroke(dp(1.5f),edge)
            }
            contentDescription = "Daily Challenge, double points. " + hint
            isFocusable = true
            setOnClickListener { begin(true) }
            if (!reduced) stateListAnimator = android.animation.StateListAnimator().apply {
                for (pressed in listOf(true,false)) {
                    val scale = if (pressed) .96f else 1f
                    addState(if (pressed) intArrayOf(android.R.attr.state_pressed) else intArrayOf(),
                        android.animation.ObjectAnimator.ofPropertyValuesHolder(this@cardView,
                            android.animation.PropertyValuesHolder.ofFloat("scaleX",scale),
                            android.animation.PropertyValuesHolder.ofFloat("scaleY",scale)).setDuration(125))
                }
            }
        }
        val star = ImageView(this).apply {
            setImageBitmap(menuArt["star"])
            rotation = -9f
            if (!reduced) startAnimation(android.view.animation.RotateAnimation(0f,13f,
                android.view.animation.Animation.RELATIVE_TO_SELF,.5f,
                android.view.animation.Animation.RELATIVE_TO_SELF,.5f).apply {
                duration = 1450
                repeatCount = android.view.animation.Animation.INFINITE
                repeatMode = android.view.animation.Animation.REVERSE
            })
        }
        card.addView(star,dp(60f),dp(60f))
        val body = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(9f),0,0,0)
        }
        val line = LinearLayout(this).apply { gravity = Gravity.CENTER_VERTICAL; isBaselineAligned = false }
        fun copy(value: String, low: Int, high: Int, lines: Int = 1) = TextView(this).apply {
            text = value
            typeface = fonts.getValue(poster)
            setTextColor(ink)
            maxLines = lines
            gravity = Gravity.CENTER_VERTICAL
            setAutoSizeTextTypeUniformWithConfiguration(low,high,1,android.util.TypedValue.COMPLEX_UNIT_DIP)
        }
        val heading = copy("Daily Challenge",13,21)
        line.addView(heading,dp(min(164f,width-141)),dp(32f))
        line.addView(copy("×2",15,17).apply {
            setTextColor(Color.WHITE)
            gravity = Gravity.CENTER
            rotation = 8f
            background = shape(0xd83c17,15f)
        },dp(40f),dp(26f))
        body.addView(line)
        body.addView(copy(hint,11,14,2).apply { typeface = Typeface.DEFAULT_BOLD },-1,dp(40f))
        card.addView(body,LinearLayout.LayoutParams(0,-2,1f))
        controls.addView(card,FrameLayout.LayoutParams(dp(width),dp(height)).apply {
            leftMargin = dp(left); topMargin = dp(mid-height/2)
        })
        val half = (width-12)/2
        val toolsStart = controls.childCount
        secondary("Rankings","cup",left+half/2,layout.footerY,half,click=::rankings)
        secondary("Settings","gear",x+6+half/2,layout.footerY,half) { show(Screen.PAUSE) }
        if (!reduced) for (i in playStart until controls.childCount) {
            val delay = when {
                i < cardStart -> 80L
                i < toolsStart -> 150L
                else -> 220L
            }
            controls.getChildAt(i).startAnimation(android.view.animation.AnimationSet(false).apply {
                addAnimation(android.view.animation.AlphaAnimation(0f,1f).apply { duration = 230 })
                addAnimation(android.view.animation.TranslateAnimation(0f,0f,dp(12f).toFloat(),0f).apply {
                    duration = 500
                    interpolator = android.view.animation.OvershootInterpolator(1.25f)
                })
                startOffset = delay
            })
        }
    }

    private fun layout() {
        if (stage.w < 2 || stage.h < 2) return
        settled = false
        controls.removeAllViews()
        noteWord = null
        receipt = null
        clue = null
        bulb = null
        status = ""
        val s = stage
        val x = s.w/2
        val h = s.h
        if (poster == Poster.RELIEF) root.background = draftingPlate
        else root.setBackgroundColor(opaque(poster.paper))
        board.poster = poster
        board.play = if (screen == Screen.GAME) play else null
        board.importantForAccessibility = if (board.play == null) View.IMPORTANT_FOR_ACCESSIBILITY_NO else View.IMPORTANT_FOR_ACCESSIBILITY_YES
        board.invalidate()
        if (error != null || lexicon == null || !vk.ready) {
            loaded = false
            if (error != null || lexicon == null || screen == Screen.SPLASH)
                label(error ?: "Loading letters…",x,h/2,s.w,64f,15f)
            return
        }
        if (screen == Screen.SPLASH || screen == Screen.PAUSE) {
            val home = screen == Screen.SPLASH
            val width = if (home) s.home.logoUnit*6.8f else minOf(s.w*.85f,h*.54f,510f)
            val height = if (home) s.home.logoUnit*1.6f else width*.28f
            val y = if (home) s.home.logoY else h*.21f
            val scene = scenes.getValue(poster)
            scene.tapTime = -10f
            val target = View(this)
            target.contentDescription = if (home) "Dropcase" else if (play == null) "Settings" else "Paused"
            target.isSoundEffectsEnabled = false
            var tap = .5f
            target.setOnClickListener {
                if (!reduced) {
                    scene.tapTime = elapsed
                    scene.tapPosition = tap
                    cue(Cue.POP)
                }
            }
            target.setOnTouchListener { v,e ->
                if (e.actionMasked == MotionEvent.ACTION_UP) {
                    tap = (e.x/v.width).coerceIn(0f,.999f)
                    v.performClick()
                }
                true
            }
            controls.addView(target,FrameLayout.LayoutParams(dp(width),dp(height)).apply {
                leftMargin = dp(x-width/2)
                topMargin = dp(y-height/2)
            })
        }
        when (screen) {
            Screen.SPLASH -> homeMenu(x)
            Screen.GAME -> {
                play?.run?.takeIf { it.challenge }?.let { run ->
                    clue = label(hint(run.target),x,s.clueY,s.clueWidth,48f,14f).apply {
                        typeface = Typeface.DEFAULT_BOLD
                        maxLines = 3
                        includeFontPadding = false
                        setAutoSizeTextTypeUniformWithConfiguration(11,14,1,android.util.TypedValue.COMPLEX_UNIT_DIP)
                    }
                    val accent = when (poster) {
                        Poster.GLOSS -> opaque(0xb33215)
                        Poster.RELIEF -> opaque(0x226970)
                        Poster.PUNCH -> ink
                    }
                    bulb = ImageButton(this).apply {
                        contentDescription = "Show daily hint"
                        setImageResource(R.drawable.daily_hint)
                        setColorFilter(accent)
                        background = android.graphics.drawable.InsetDrawable(GradientDrawable().apply {
                            shape = GradientDrawable.OVAL
                            setColor((accent and 0xffffff) or 0x1a000000)
                        },dp(5f))
                        setOnClickListener { play?.revealHint(); updateStatus() }
                        controls.addView(this,FrameLayout.LayoutParams(dp(44f),dp(44f)).apply {
                            topMargin = dp(s.clueY-22)
                        })
                    }
                }
                label("Ⅱ",s.w-s.headerEdge-11*s.hud,s.headerY,48f*s.hud,48f*s.hud,20f*s.hud) { show(Screen.PAUSE) }.contentDescription = "Pause"
                label("SCORE",s.edge+25*s.hud,s.caption,50f*s.hud,16f*s.hud,10f*s.hud,true).gravity = Gravity.START or Gravity.CENTER_VERTICAL
                label("NEXT",s.w-s.edge-20*s.hud,s.caption,40f*s.hud,16f*s.hud,10f*s.hud,true).gravity = Gravity.END or Gravity.CENTER_VERTICAL
                receipt = label("",x,s.clueY,s.clueWidth,48f,13f).apply {
                    maxLines = 3
                    ellipsize = android.text.TextUtils.TruncateAt.END
                    includeFontPadding = false
                    accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
                }
                updateStatus()
            }
            Screen.PAUSE -> pauseMenu(play)
            Screen.OVER -> {
                homeButton()
                val game = requireNotNull(play)
                val width = min(s.w-40,346f)
                val daily = game.run.challenge
                if (daily) {
                    label("DAILY CHALLENGE",x+15,h*.14f-19,130f,24f,10f,true)
                    controls.addView(ImageView(this).apply { setImageBitmap(menuArt["star"]) },
                        FrameLayout.LayoutParams(dp(24f),dp(24f)).apply {
                            leftMargin = dp(x-70)
                            topMargin = dp(h*.14f-31)
                        })
                }
                val title = if (!daily) "Game over" else
                    (if (game.run.hit) "You found " else "The word was ") + game.run.target
                label(title,x,h*.14f + (if (daily) 15 else 0),width,42f,30f).apply {
                    setSingleLine()
                    setAutoSizeTextTypeUniformWithConfiguration(18,30,1,android.util.TypedValue.COMPLEX_UNIT_DIP)
                }
                val y = h*.52f
                val column = width/3
                listOf("WORDS" to game.run.found.size,"LEVEL" to game.run.level,"BEST" to best).forEachIndexed { i,pair ->
                    val cx = x + (i-1)*column
                    if (i > 0) label("",cx-column/2,y,1f,40f,1f).setBackgroundColor((ink and 0xffffff) or 0x27000000)
                    label(pair.first,cx,y-12,column,20f,10f,true)
                    label(number(pair.second),cx,y+10,column-6,27f,20f).apply {
                        setSingleLine()
                        setAutoSizeTextTypeUniformWithConfiguration(13,20,1,android.util.TypedValue.COMPLEX_UNIT_DIP)
                    }
                }
                val retry = min(h*.65f,h-169)
                primary(if (daily) "Retry daily" else "Play again",retry,width,::start)
                label(if (daily) "Play regular game" else "Daily Challenge",x,retry+60,width,44f,17f) { begin(!daily) }
                val half = (width-12)/2
                val canPost = game.run.score > 0 && prefs.getString("posted","") != game.run.roundID
                secondary("Words","book",x-half/2-6,h-47,half,click=::dictionary)
                secondary(if (canPost) "Post score" else "Rankings","cup",x+half/2+6,h-47,half,click=::rankings)
            }
            Screen.INFO, Screen.HELP -> {
                controls.addView(GuidePage(this,poster,screen == Screen.HELP,play,s,
                    ::exitScreen,::dictionary,::cue,pendingChallenge != null,reduced) {
                    elapsed = 0f
                    settled = false
                })
            }
        }
    }

    private fun rankings() {
        if (rankingPage != null) return
        val round = if (screen == Screen.OVER) play?.run else null
        val page = RankingsPage(this,poster,config,round,round?.target ?: target(System.currentTimeMillis()/86400000L)) {
            window.insetsController?.hide(WindowInsets.Type.ime())
            root.removeView(rankingPage)
            rankingPage = null
            controls.visibility = View.VISIBLE
            layout()
            immersive()
        }
        controls.visibility = View.INVISIBLE
        rankingPage = page
        root.addView(page,FrameLayout.LayoutParams(-1,-1))
        enterPage(page)
        root.requestApplyInsets()
    }

    private fun dictionary() {
        if (wordsPage != null) return
        // Keep the paused simulation alive while the full-screen page takes over input.
        val page = WordsPage(this,poster,loader,glossary,spellings,
            play?.run?.found.orEmpty().asReversed().distinct(),
            { prefs.getStringSet("collection",emptySet()).orEmpty().sorted() }) {
            root.removeView(wordsPage)
            wordsPage = null
            controls.visibility = View.VISIBLE
            immersive()
        }
        controls.visibility = View.INVISIBLE
        wordsPage = page
        root.addView(page,FrameLayout.LayoutParams(-1,-1))
        enterPage(page)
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
            cloudProgress.schedule()
        }
        if (run.score > best) {
            best = run.score
            prefs.edit().putInt("best",best).apply()
            cloudProgress.schedule()
        }
        val key = "${run.active?.id}:${run.active?.letter}:${run.score}:${p.score}:${p.showingHint}:${run.hit}"
        val word = p.noteWord?.takeUnless(glossary::hides)
        if (status == key && noteWord == word) return
        status = key
        if (run.challenge) {
            val available = !run.hit && !p.showingHint
            val alongside = available && p.receipt.isNotEmpty()
            val left = if (alongside) (stage.w-stage.clueWidth)/2 else stage.w/2-22
            bulb?.let { button ->
                val params = button.layoutParams as FrameLayout.LayoutParams
                if (params.leftMargin != dp(left)) {
                    params.leftMargin = dp(left)
                    button.layoutParams = params
                }
                button.visibility = if (available) View.VISIBLE else View.INVISIBLE
            }
            if (!reduced && !run.hit && (clue?.visibility == View.VISIBLE) != p.showingHint) {
                val shown = if (p.showingHint) clue else bulb
                shown?.alpha = 0f
                shown?.animate()?.alpha(1f)?.setDuration(200)?.start()
            }
            clue?.visibility = if (p.showingHint) View.VISIBLE else View.INVISIBLE
            receipt?.apply {
                visibility = if (p.showingHint) View.INVISIBLE else View.VISIBLE
                setPadding(if (alongside) dp(48f) else 0,0,0,0)
            }

        }
        val visibleReceipt = p.receipt.split(" + ").filterNot(glossary::hides).joinToString(" + ")
        if (word == null) {
            noteWord = null
            receipt?.text = if (p.receipt.isEmpty()) "" else (if (p.daily) "DAILY ×2   " else "CLEARED   ") + visibleReceipt
        } else if (noteWord != word) {
            noteWord = word
            val view = receipt ?: return
            view.text = visibleReceipt + "   +" + number(p.earned)
            loader.execute {
                val meaning = glossary.lookup(word)?.second ?: return@execute
                runOnUiThread {
                    if (view !== receipt || word != noteWord || glossary.hides(word)) return@runOnUiThread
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
        board.contentDescription = "Score " + number(p.score) + ", next " + run.queue.take(2).joinToString { it[0].toString() }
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

    @Volatile var playAuthenticated = false
        private set

    override fun onResume() {
        super.onResume()
        if (gamesConfigured()) {
            com.google.android.gms.games.PlayGames.getGamesSignInClient(this)
                .isAuthenticated.addOnCompleteListener(this) { task ->
                    playAuthenticated = task.isSuccessful && task.result.isAuthenticated
                    rankingPage?.authenticationChanged(playAuthenticated)
                    cloudProgress.schedule(immediate = true)
                }
        }
        running = true
        loaded = false
        reduced = !ValueAnimator.areAnimatorsEnabled()
        syncSensors()
        last = 0
        Choreographer.getInstance().postFrameCallback(this)
    }

    override fun onPause() {
        cloudProgress.schedule(immediate = true)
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
        if (screen == Screen.SPLASH && splashDay != System.currentTimeMillis()/86400000L) loaded = false
        if (!loaded) { layout(); loaded = true; last = 0 }
        val dt = if (last == 0L) 0f else (now-last)/1e9f
        last = now
        if (wobble.step(dt)) settled = false
        if (rankingPage != null || wordsPage != null || (settled && screen != Screen.GAME)) return
        elapsed += min(dt,.09f)
        if (screen == Screen.GAME) {
            play?.tick(dt)
            updateStatus()
            board.invalidate()
            if (play?.over == true) show(Screen.OVER)
        }
        // Keep the final image of menu screens without repeatedly painting it.
        val submitted = vk.submit(scenes.getValue(poster),stage,screen,play,elapsed,reduced)
        settled = submitted && screen != Screen.GAME && (reduced || (screen != Screen.SPLASH && screen != Screen.PAUSE && elapsed >= 1.2f))
    }

    override fun onDestroy() {
        cloudProgress.stop()
        vk.close()
        audio.release()
        loader.shutdownNow()
        super.onDestroy()
    }
}
