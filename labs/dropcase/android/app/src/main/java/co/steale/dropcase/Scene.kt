package co.steale.dropcase

import android.content.res.AssetManager
import org.json.JSONObject
import java.nio.ByteBuffer
import java.text.NumberFormat
import java.util.Locale
import kotlin.math.*

enum class Poster(val paper: Int, val ink: Int, val key: Int, val guide: Int, val radius: Float) {
    GLOSS(0xf5f0e5,0x181719,0xff562c,0xff562c,30f),
    RELIEF(0xe5e9ed,0x364955,0x9adcd0,0x23757b,4f),
    PUNCH(0xec4d32,0x120e0b,0xffda4b,0xfffae6,0f)
}
enum class Screen { SPLASH, GAME, PAUSE, OVER, HELP, INFO }
private val numbers = NumberFormat.getIntegerInstance(Locale.US)
fun number(value: Int): String = numbers.format(value)

class Stage(val w: Float, val h: Float) {
    var demo: Example? = null
    // All geometry is in window dp so a fold or split-screen resize leaves the round intact.
    val wide = w >= 610 && w >= h * 1.12f
    val hud = 1f + .6f * ((min(w,h)-500f)/350f).coerceIn(0f,1f)
    val logo = 15f * hud
    val headerY = 20f * hud
    val keys = h - (if (wide) 46f else 44f) * hud
    val caption = keys - 29f * hud
    val clueY = if (wide) keys - 12f * hud else caption - 37f
    private val available = (if (wide) caption - 29f else clueY - 28f) - 46f * hud
    val unit = max(1f,minOf((w-44)/6,available/10,if (wide) 100f else if (w >= 600) 92f else 65f))
    val left = (w - 6 * unit) / 2
    val top = 46f * hud + max(0f,available - 10 * unit) * (if (wide) .5f else .42f)
    val strip = if (wide) w-48 else minOf(520f,w-36,max(440f,6*unit))
    val edge = (w-strip)/2
    val scoreWidth = strip * (if (wide) .24f else .60f)
    val scoreSize = (unit * .58f).coerceIn(28f,37f) * hud
    val clueWidth = if (wide) min(520f,strip-2*(scoreWidth+10)) else strip
    val nextSize = min(35f,strip*.092f) * hud
    val next = w-edge-1.8f*nextSize
    val headerEdge = if (wide) edge else 17f
    val home = HomeLayout(w,h)
}

class HomeLayout(width: Float, height: Float) {
    private val compact = height < 480f
    val menuWidth = max(1f,min(346f,width-40f))
    val logoUnit = minOf(width/6.85f,height * if (compact) .075f else .11f,102f)
    val dailyHeight = if (compact) 72f else if (height < 660f) 88f else 98f
    val footerY = height - if (compact) 35f else 47f
    val dailyY = footerY - 23f - (if (compact) 10f else 14f) - dailyHeight/2
    val playY = min(height*.49f,dailyY-dailyHeight/2-27f-(if (compact) 10f else 18f))
    val subtitleHeight = if (compact) 28f else 32f
    val subtitleSize = if (compact) 18 else 21
    val subtitleY = playY - 27f - (if (compact) 20f else 34f) - subtitleHeight/2
    val logoY = subtitleY - subtitleHeight/2 - (if (compact) 4f else 8f) - logoUnit*.76f
}

private class Glyph(json: JSONObject) {
    val width = json.getDouble("width").toFloat()
    val slot = json.getInt("slot").toFloat()
    val first = json.getInt("offset").toFloat()
    val count = json.getInt("count").toFloat()
}

class Scene(assets: AssetManager, val style: Poster, private val wobble: DeviceWobble) {
    private val data = JSONObject(assets.open(style.name.lowercase() + ".json").bufferedReader().use { it.readText() })
    private val glyphs = data.getJSONObject("glyphs").let { obj ->
        obj.keys().asSequence().associate { it.first() to Glyph(obj.getJSONObject(it)) }
    }
    private val hopSeed = kotlin.random.Random.nextFloat()*100f
    private val title = data.getJSONArray("title").let { array ->
        List(array.length()) { i ->
            val item = array.getJSONObject(i)
            fun f(key: String) = item.getDouble(key).toFloat()
            Pose(item.getString("letter").first(),f("x"),f("y"),sx=f("sx"),sy=f("sy"),roll=f("rz"))
        }
    }

    // Shared mesh offsets and widths come from the same catalogs used in Metal.
    private fun typeset(text: String, width: Float, unit: Float, x: Float, y: Float, center: Boolean): List<Pose> {
        val gap = .079f
        fun widthOf(ch: Char) = if (ch == '+') .49f else glyphs.getValue(ch).width * if (ch == ',') .41f else 1f
        val total = text.fold(-gap) { sum, ch -> sum + widthOf(ch) + gap }
        val size = min(unit, width / total)
        var left = if (center) x - total * size / 2 else x
        val out = mutableListOf<Pose>()
        text.forEachIndexed { i, ch ->
            val advance = size * widthOf(ch)
            val mid = left + advance / 2
            left += advance + size * gap
            if (ch == '+') {
                val stroke = Pose('I', mid, y, size, .68f, .57f, lift=.04f)
                out += stroke
                out += stroke.copy(roll=PI_F/2, lift=.052f)
            } else {
                val comma = ch == ','
                out += Pose(ch, mid, y + if (comma) size * .345f else 0f,
                    if (comma) size * .41f else size, roll=sin(i * 2.4f - .8f) * .049f, lift=.04f, accent=comma)
            }
        }
        return out
    }

    private fun game(s: Stage, play: Play): List<Pose> {
        val out = play.letters(style == Poster.GLOSS)
        for ((index,p) in out.withIndex()) {
            wobble.apply(p,index,1f)
            p.x = s.left + p.x * s.unit
            p.y = s.top + p.y * s.unit
            p.scale *= s.unit
        }
        for (p in title) out += p.copy(x=s.headerEdge + (p.x + .5f) * s.logo, y=s.headerY + (p.y - .45f) * s.logo, scale=s.logo)
        val score = typeset(number(play.score), s.scoreWidth, s.scoreSize, s.edge, s.keys, false)
        score.forEachIndexed { i, p -> play.bounce(p,i) }
        out += score
        play.award?.let { a ->
            val phase = clamp((play.time - a.start) / .54f)
            val travel = clamp((phase - .18f) / .82f)
            val t = travel * travel * (3 - 2 * travel)
            val arc = sin(t * PI_F)
            val shrink = 1 - .96f * t.pow(4)
            val size = min(36f,s.unit * .62f) * (.65f + .35f * ease(phase / .18f)) * shrink
            val width = s.w * .32f * shrink
            val target = (score.first().x + score.last().x) / 2
            val x = ((s.left + a.x * s.unit) * (1-t) + target * t).coerceIn(width / 2,s.w - width / 2)
            val y = max(40f,(s.top + a.y * s.unit - 15) * (1-t) + s.keys * t - min(67f,s.unit*1.2f)*arc)
            for (p in typeset("+" + number(play.earned),width,size,x,y,true)) {
                p.accent = true
                p.ry -= .2f * arc
                p.lift += .24f + .35f * arc
                out += p
            }
        }
        val next = s.nextSize
        val advance = play.advance
        out += Pose(play.run.queue[0][0],s.next + (1.4f - advance) * next,s.keys,next * (.79f + .21f * advance),roll=-.055f)
        out += Pose(play.run.queue[1][0],s.next + 1.4f * next,s.keys,next * .79f * min(1f,advance * 2),ry=(advance-1)*1.2f,roll=.062f)
        return out
    }

    var tapTime = -10f
    var tapPosition = 0f
    private fun animateTitle(p: Pose,i: Int,count: Int,u: Float,time: Float) {
        val beat = max(0f,time-.38f)/.70f
        val cycle = floor(beat)
        val lead = (abs(sin(cycle*17.13f+hopSeed))*997).toInt()%count
        val distance = (i-lead+count)%count
        val fraction = clamp((beat-cycle-distance*.12f)/.56f)
        val jump = sin(PI_F*fraction)*when(distance) { 0 -> 1f; 1 -> .55f; else -> 0f }
        val tilt = if (lead%2 == 0) 1f else -1f
        val phase = time*4.1f-i*.9f
        p.y += u*(.041f*sin(phase)-.205f*jump)
        p.roll += .02f*cos(phase)+tilt*.13f*jump
        p.ry += .14f*jump*tilt
        val stretch = .12f*jump*cos(4*PI_F*(fraction-.5f))
        p.sx *= 1-stretch
        p.sy *= 1+stretch
        val f = clamp((time-tapTime-abs(i-(tapPosition*count).toInt())*.038f)/.59f)
        val ring = sin(f*PI_F*6)*(1-f)*(1-f)
        when(style) {
            Poster.GLOSS -> {
                p.sx *= 1+ring*.32f
                p.sy *= 1-ring*.29f
                p.roll += ring*.32f
            }
            Poster.RELIEF -> {
                val lift = sin(f*PI_F)
                p.y -= lift*u*.28f
                p.ry += lift*.65f
                p.lift += lift*.32f
            }
            Poster.PUNCH -> {
                p.x += u*ring*.17f
                p.roll += ring*.23f
                p.sy *= 1+abs(ring)*.26f
            }
        }
    }

    fun write(buffer: ByteBuffer, s: Stage, screen: Screen, play: Play?, time: Float, reduced: Boolean): Int {
        val poses = when (screen) {
            Screen.GAME -> game(s,requireNotNull(play))
            Screen.SPLASH -> title.mapIndexed { i, p ->
                val u = s.home.logoUnit
                val t = if (reduced) 1f else clamp((time - i*.028f)/.42f)
                val lift = sin(t*PI_F)*(1-t)
                p.copy(x=s.w/2+(p.x-2.5f)*u,y=s.home.logoY+(p.y-.45f-.34f*(1-ease(t)))*u,
                    scale=u*(.78f+.22f*ease(t)),rx=lift*.55f,ry=-lift*.28f,lift=lift*.23f).also {
                    if (!reduced) animateTitle(it,i,title.size,u,time)
                    wobble.apply(it,i,u)
                }
            }
            Screen.PAUSE -> {
                typeset(if (play == null) "SETTINGS" else "PAUSED",minOf(s.w*.83f,s.h*.52f,500f),128f,s.w/2,s.h*.21f,true).also { word ->
                    word.forEachIndexed { i,p ->
                        val offset = i-(word.size-1)/2f
                        val age = time-i*.045f
                        val drop = if (reduced) 1f else clamp(age/.22f)
                        val t = if (reduced) 1f else clamp((age-.22f)/.32f)
                        val hop = sin(t*PI_F)*(1-t)*.32f
                        val squeeze = sin(t*4*PI_F)*(1-t)*.18f
                        p.accent = i == 2
                        p.roll += offset*.075f
                        p.y += p.scale*(offset*offset*.045f-.14f-hop-.52f*(1-drop*drop))
                        p.rx -= (1-drop)*.7f
                        p.sx *= 1+squeeze
                        p.sy *= 1-squeeze
                        if (!reduced) animateTitle(p,i,word.size,p.scale,time)
                    }
                }
            }
            Screen.OVER -> {
                val text = number(requireNotNull(play).score)
                typeset(text,min(s.w-52,510f),min(128f,s.h*.16f),s.w/2,s.h*.34f,true).also { word ->
                    if (!reduced) word.forEachIndexed { i,p ->
                        val t = clamp((time-i*.028f)/.26f)
                        p.y -= p.scale * (.33f*(1-t*t)+sin(t*PI_F)*.04f)
                        p.rx -= (1-t)*.62f
                    }
                }
            }
            Screen.HELP -> s.demo?.poses(if (reduced) 1.5f else time).orEmpty()
            Screen.INFO -> emptyList()
        }
        val gloss = style == Poster.GLOSS
        val floats = buffer.asFloatBuffer()
        for (p in poses) {
            val g = glyphs.getValue(p.letter)
            floats.put(p.x).put(p.y).put(p.scale).put(p.lift)
            floats.put(if (gloss) p.rx+.028f else p.rx).put(if (gloss) p.ry-.035f else p.ry).put(-p.roll).put(g.slot)
            floats.put(s.w).put(s.h).put(p.sx).put(p.sy)
            floats.put(style.ordinal.toFloat()).put(if (p.accent) 1f else 0f).put(0f).put(0f)
            floats.put(g.first).put(g.count)
        }
        return poses.size
    }
}
