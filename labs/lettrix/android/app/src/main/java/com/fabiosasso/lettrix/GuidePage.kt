package com.fabiosasso.lettrix

import android.app.Activity
import android.graphics.Typeface
import android.view.*
import android.widget.*
import org.json.JSONObject
import kotlin.math.*

class Example(val x: Float, val y: Float, val unit: Float, val lesson: Int) {
    fun poses(age: Float): List<Pose> {
        val t = age % 3f
        val p = ((t - .53f) / .46f).coerceIn(0f,1f)
        val ease = p*p*(3-2*p)
        val bounce = ((t - .99f) / .42f).coerceIn(0f,1f)
        val pi = PI.toFloat()
        val hop = sin(bounce*pi)*(1-bounce)
        return "CAT".mapIndexedNotNull { i,ch ->
            val active = i == 2
            val pop = if (lesson == 3) ((t-1.84f-i*.075f)/.36f).coerceIn(0f,1f) else 0f
            if (pop >= 1) return@mapIndexedNotNull null
            val slide = active && lesson == 0
            val flip = active && lesson == 1
            val drop = active && lesson >= 2
            val col = if (slide) ease else i-1f
            var row = if (active) -.72f else .72f
            if (drop) row += 1.44f*p*p - .34f*hop
            val pulse = sin(pop*pi)
            val squash = if (drop) .17f*sin(bounce*4*pi)*(1-bounce) else 0f
            Pose(if (slide || (flip && p < .5f)) 'X' else ch,
                x+col*unit,y+(row-.32f*pulse)*unit,
                unit*minOf(1f,t*4,(3-t)*4)*(1+.21f*pulse-pop*pop),
                sx=1+squash,sy=1-squash,rx=-pop*1.6f,
                ry=if (flip) (ease - (if (p < .5f) 0 else 1))*pi else 0f,
                roll=if (active) -.16f*sin(pi*p) else 0f,
                accent=active || (lesson == 3 && t >= 1))
        }
    }
}

class GuidePage(host: Activity, poster: Poster, private val help: Boolean, private val play: Play,
                private val stage: Stage, private val back: () -> Unit, private val words: () -> Unit,
                private val replay: () -> Unit) : ReadingPage(host,poster) {
    private val guide = context.assets.open("guide.json").bufferedReader().use { JSONObject(it.readText()) }
    private val lessons = guide.getJSONArray("lessons")
    private val scroll = ScrollView(context)
    private val content = LinearLayout(context).apply { orientation = LinearLayout.VERTICAL }
    private var index = 0

    init {
        val labels = if (help) List(lessons.length()) { lessons.getJSONObject(it).getString("tab") }
                     else listOf("Points","Bonuses","Levels")
        header(if (help) "How to play" else "Info",labels,back,if (help) action("Replay",replay) else null,::select)
        if (help) {
            // Vulkan sits above the controls. Keep its viewport fixed while the text scrolls.
            val slot = View(context)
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
        select(0)
    }

    private fun select(i: Int) {
        index = i
        underline(i)
        content.removeAllViews()
        scroll.scrollTo(0,0)
        if (help) {
            stage.demo?.let { stage.demo = Example(it.x,it.y,it.unit,i) }
            replay()
            entry(lessons.getJSONObject(i))
            val last = i == lessons.length()-1
            content.addView(action(if (last) "Got it" else "Next   →") {
                if (last) back() else select(i+1)
            }.apply { textSize = 21f })
            if (last) content.addView(action("Words",words))
        } else if (i == 0) {
            row("Score  " + number(play.score),"Level  " + play.run.level)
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
