package co.steale.dropcase

import android.content.Context
import android.graphics.*
import android.view.View
import kotlin.math.*

fun opaque(rgb: Int) = rgb or Color.BLACK

class Board(context: Context) : View(context) {
    var play: Play? = null
    var poster = Poster.GLOSS
    var stage = Stage(1f,1f)
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val dash = DashPathEffect(floatArrayOf(2f,3f),0f)
    private val diamond = Path().apply {
        moveTo(-1f,0f); lineTo(0f,-.56f); lineTo(1f,0f); lineTo(0f,.56f); close()
    }
    private val colors = intArrayOf(0xff4f21,0xb8300f,0xffa345,0xffe8a6)

    override fun onDraw(c: Canvas) {
        val s = stage
        val u = s.unit
        val density = resources.displayMetrics.density
        c.scale(density,density)
        val ink = opaque(poster.ink)
        paint.color = ink
        paint.style = Paint.Style.STROKE
        val game = play ?: return
        val run = game.run
        val matches = game.markers()
        c.translate(s.left,s.top)
        if (s.wide) {
            val radius = min(poster.radius,u*.35f)
            paint.style = Paint.Style.FILL
            paint.color = Color.WHITE
            paint.alpha = if (poster == Poster.PUNCH) 20 else 92
            c.drawRoundRect(-10f,-10f,6*u+10,10*u+10,radius,radius,paint)
            run.active?.let {
                paint.color = opaque(poster.guide)
                paint.alpha = 17
                c.drawRoundRect(it.column*u,0f,(it.column+1)*u,10*u,radius*.65f,radius*.65f,paint)
            }
            paint.color = ink
            paint.alpha = 26
            paint.strokeWidth = 1f
            paint.style = Paint.Style.STROKE
            c.drawRoundRect(-10f,-10f,6*u+10,10*u+10,radius,radius,paint)
        } else {
            paint.alpha = 110
            paint.strokeWidth = .8f
            for (col in 0..1) for (row in 0..1) {
                val x = col*6*u
                val y = row*10*u
                c.drawLine(x-5,y,x+5,y,paint)
                c.drawLine(x,y-5,x,y+5,paint)
            }
        }
        paint.style = Paint.Style.FILL
        paint.alpha = 46
        for (i in 0..59) c.drawCircle((i%6+.5f)*u,(i/6+.5f)*u,.7f,paint)
        paint.color = opaque(poster.guide)
        paint.strokeWidth = 2f
        for ((i,axis) in matches) {
            val x = i%6*u
            val y = i/6*u
            if (axis and 1 != 0) c.drawLine(x+u*.12f,y+u*.95f,x+u*.88f,y+u*.95f,paint)
            if (axis and 2 != 0) c.drawLine(x+u*.06f,y+u*.12f,x+u*.06f,y+u*.88f,paint)
        }
        run.active?.let { p ->
            val row = run.floor(p.column)
            if (game.canPlay && row - p.y >= .68f) {
                val x = (p.column+.5f)*u
                val y = (row+.5f)*u
                val r = u*.415f
                paint.style = Paint.Style.STROKE
                paint.pathEffect = dash
                paint.alpha = 125
                paint.strokeWidth = 1f
                c.drawRoundRect(x-r,y-r,x+r,y+r,6f,6f,paint)
                paint.pathEffect = null
                paint.alpha = 255
                paint.strokeWidth = 1.8f
                c.drawLine(x,y-7,x,y+7,paint)
                c.drawLine(x-6,y+1,x,y+7,paint)
                c.drawLine(x+6,y+1,x,y+7,paint)
            }
        }
        if (game.reduced) return
        paint.style = Paint.Style.FILL
        for ((cell,rank) in game.ranks) {
            val t = (game.time - game.popAt - rank*.045f - .135f) / .33f
            if (t !in 0f..1f) continue
            for (i in 0..6) {
                val v = sin((cell*19+i*13)*3.71f)
                val angle = i*(2*PI_F/7)+v*.24f
                val distance = .17f+(.37f+v*.13f)*ease(t)
                val r = (.041f+v*.014f)*(1-.65f*t)*u
                paint.color = opaque(when (poster) {
                    Poster.GLOSS -> colors[(cell+i)%4]
                    Poster.RELIEF -> 0x388c91
                    Poster.PUNCH -> 0xffda4b
                })
                paint.alpha = (255*clamp(t/.12f)*(1-t*t)).toInt()
                c.save()
                c.translate((cell%6+.5f+cos(angle)*distance)*u,(cell/6+.4f+sin(angle)*distance+t*t*.16f)*u)
                c.rotate((angle+2*t)*180/PI_F)
                c.scale(r,r)
                c.drawPath(diamond,paint)
                c.restore()
            }
        }
    }
}
