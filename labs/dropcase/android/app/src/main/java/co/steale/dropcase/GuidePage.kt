package co.steale.dropcase

import android.app.Activity
import android.graphics.*
import android.view.*
import android.widget.*
import org.json.JSONObject
import kotlin.math.*

class Example(val x: Float, val y: Float, val unit: Float, val lesson: Int) {
    fun poses(age: Float): List<Pose> {
        val t = age
        val p = if (lesson == 0) 0f else (t / .24f).coerceIn(0f,1f)
        val ease = p*p*(3-2*p)
        val bounce = ((t - .24f) / .36f).coerceIn(0f,1f)
        val pi = PI.toFloat()
        val hop = sin(bounce*pi)*(1-bounce)
        return "CAT".mapIndexed { i,ch ->
            val active = i == 2
            val pop = if (lesson == 3) ((t-.62f-i*.06f)/.36f).coerceIn(0f,1f) else 0f
            val slide = active && lesson <= 1
            val flip = active && lesson == 2
            val drop = active && lesson == 3
            val col = if (slide) ease else i-1f
            var row = if (active) -.72f else .72f
            if (drop) row += 1.44f*p*p - .34f*hop
            val pulse = sin(pop*pi)
            val squash = if (drop) .17f*sin(bounce*4*pi)*(1-bounce) else 0f
            Pose(if (slide || (flip && p < .5f)) 'X' else ch,
                x+col*unit,y+(row-.32f*pulse)*unit,
                unit*(1+.24f*pulse-.46f*pulse*pulse*pulse*pulse),
                sx=1+squash,sy=1-squash,rx=-pulse*.4f,
                ry=if (flip) (ease - (if (p < .5f) 0 else 1))*pi else 0f,
                roll=if (active) -.16f*sin(pi*p) else 0f,
                accent=active || (lesson == 3 && t >= .24f))
        }
    }
}

class GuidePage(host: Activity, poster: Poster, private val help: Boolean, private val play: Play?,
                private val stage: Stage, private val back: () -> Unit, private val words: () -> Unit,
                private val cue: (Cue) -> Unit, private val first: Boolean, reduced: Boolean,
                private val replay: () -> Unit) : ReadingPage(host,poster) {
    private val guide = context.assets.open("guide.json").bufferedReader().use { JSONObject(it.readText()) }
    private val lessons = guide.getJSONArray("lessons")
    private val scroll = ScrollView(context)
    private val content = LinearLayout(context).apply { orientation = LinearLayout.VERTICAL }
    private var index = if (help) stage.demo?.lesson ?: 0 else 0
    private val slot = object : View(context) {
        private val hand = Path().apply {
            moveTo(12f,30f)
            lineTo(3f,13f)
            quadTo(0f,6f,6f,5f)
            quadTo(9f,4f,12f,9f)
            lineTo(20f,21f)
            quadTo(21f,15f,27f,18f)
            quadTo(30f,13f,36f,17f)
            quadTo(40f,14f,44f,19f)
            lineTo(51f,30f)
            quadTo(57f,40f,50f,48f)
            lineTo(38f,56f)
            quadTo(31f,59f,22f,52f)
            lineTo(5f,42f)
            quadTo(-1f,36f,5f,32f)
            quadTo(8f,30f,15f,34f)
            close()
        }
        private val brush = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            strokeWidth = 3.5f
            strokeJoin = Paint.Join.ROUND
        }
        var start = 0L
        override fun onDraw(canvas: Canvas) {
            if (index >= 3) return
            val age = ((android.os.SystemClock.uptimeMillis()-start)%1800)/1000f
            val t = if (reduced) .5f else clamp((age-.38f)/.64f)
            val progress = t*t*(3-2*t)
            val unit = min(width/4.6f,height/3.5f)
            val scale = min(dp(46)/56f,unit*.88f/56f)*(if (index == 1) 1-.22f*sin(PI_F*progress) else 1f)
            val opacity = if (reduced) 255 else (255*clamp(min(age-.16f,1.55f-age)*6)).toInt()
            canvas.save()
            canvas.translate(width/2f + unit*(if (index == 0) progress else 1f),
                height/2f + unit*(-.38f + if (index == 2) 1.33f*progress else 0f))
            canvas.scale(scale,scale)
            brush.style = Paint.Style.FILL
            brush.color = Color.WHITE
            brush.alpha = opacity
            canvas.drawPath(hand,brush)
            brush.style = Paint.Style.STROKE
            brush.color = Color.BLACK
            brush.alpha = opacity
            canvas.drawPath(hand,brush)
            canvas.restore()
            if (!reduced) postInvalidateOnAnimation()
        }
    }
    private val moves = listOf(Input.RIGHT,Input.FLIP,Input.DROP)

    private fun practice(input: Input?) {
        if (input == null || moves.getOrNull(index) != input) return
        cue(listOf(Cue.MOVE,Cue.FLIP,Cue.LAND)[index])
        select(index+1)
    }

    private fun bindPractice() {
        repeat(tabs.childCount) { tabs.getChildAt(it).isClickable = false }
        val density = resources.displayMetrics.density
        var x = 0f
        var y = 0f
        var travel = 0f
        var tracking = false
        slot.isSoundEffectsEnabled = false
        slot.setOnClickListener { practice(moves.getOrNull(index)) }
        slot.setOnTouchListener { v, event ->
            if (event.actionMasked == MotionEvent.ACTION_DOWN) {
                x = event.x
                y = event.y
                travel = 0f
                tracking = true
            }
            val dx = (event.x-x)/density
            val dy = (event.y-y)/density
            travel = maxOf(travel,abs(dx),abs(dy))
            when (event.actionMasked) {
                MotionEvent.ACTION_CANCEL, MotionEvent.ACTION_POINTER_DOWN -> tracking = false
                MotionEvent.ACTION_UP -> if (tracking) {
                    tracking = false
                    val action = gestureInput(dx,dy,travel)
                    if (index == 1 && action == Input.FLIP) v.performClick() else practice(action)
                }
            }
            true
        }
    }

    init {
        val labels = if (help) List(lessons.length()) { lessons.getJSONObject(it).getString("tab") }
                     else listOf("Points","Bonuses","Levels")
        header(if (help) "How to play" else "Info",labels,back,if (help) action("Replay") { select(0) } else null,if (first) "Skip" else "‹  Back") { if (!help) select(it) }
        if (help) {
            // Vulkan sits above the controls. Keep its viewport fixed while the text scrolls.
            bindPractice()
            page.addView(slot,LinearLayout.LayoutParams(-1,dp(minOf(294,(stage.h*.32f).toInt()))))
            slot.addOnLayoutChangeListener { _,_,_,_,_,_,_,_,_ ->
                val density = resources.displayMetrics.density
                stage.demo = Example(stage.w/2,(page.top + slot.top + slot.height/2f)/density,
                    min(slot.width/4.6f,slot.height/3.5f)/density,index)
                replay()
            }
        }
        scroll.addView(content)
        page.addView(scroll,LinearLayout.LayoutParams(-1,0,1f))
        select(index)
    }

    private fun select(i: Int) {
        index = i
        slot.start = android.os.SystemClock.uptimeMillis()
        slot.invalidate()
        underline(i)
        content.removeAllViews()
        scroll.scrollTo(0,0)
        if (help) {
            stage.demo?.let { stage.demo = Example(it.x,it.y,it.unit,i) }
            replay()
            entry(lessons.getJSONObject(i))
            val last = i == lessons.length()-1
            slot.contentDescription = lessons.getJSONObject(i).getString("title")
            slot.isClickable = !last
            if (last) content.addView(action(if (first) "Play" else "Got it",back).apply { textSize = 21f })
            if (last && !first) content.addView(action("Words",words))
        } else if (i == 0) {
            if (play != null) row("Score  " + number(play.score),"Level  " + play.run.level)
            for (n in 3..10) row("$n letters",number(Round.pointsFor(n)) + " pts")
        } else {
            val entries = guide.getJSONArray(if (i == 1) "bonuses" else "levels")
            repeat(entries.length()) { entry(entries.getJSONObject(it)) }
        }
    }

    private fun rule() = content.addView(View(context).apply { setBackgroundColor(hairline) },-1,dp(1))
    private fun row(name: String, value: String) {
        val line = LinearLayout(context)
        line.addView(text(name,20),LinearLayout.LayoutParams(0,dp(52),1f))
        line.addView(text(value,20).apply { setTextColor(accent) },-2,dp(52))
        content.addView(line)
        rule()
    }
    private fun entry(item: JSONObject) {
        content.addView(text(item.getString("title"),if (help) 32 else 24).apply {
            setPadding(0,dp(16),0,dp(6))
            setTextColor(accent)
        })
        content.addView(text(item.getString("body"),17,Typeface.DEFAULT).apply {
            setLineSpacing(dp(3).toFloat(),1f)
            setPadding(0,0,0,dp(18))
        })
        rule()
    }
}
