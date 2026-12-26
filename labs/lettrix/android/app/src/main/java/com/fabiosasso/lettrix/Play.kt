package com.fabiosasso.lettrix

import kotlin.math.*

const val PI_F = 3.1415927f
fun clamp(t: Float) = t.coerceIn(0f, 1f)
fun ease(t: Float) = 1 - (1 - clamp(t)).pow(3)
data class Pose(var letter: Char, var x: Float, var y: Float, var scale: Float = 1f,
                var sx: Float = 1f, var sy: Float = 1f, var rx: Float = 0f, var ry: Float = 0f,
                var roll: Float = 0f, var lift: Float = 0f, var accent: Boolean = false)
data class Award(val x: Float, val y: Float, val start: Float, val total: Int)
private data class Flight(val from: Float, val to: Float, val start: Float, val velocity: Float,
                          val gravity: Float, val column: Float? = null) {
    val speed = sqrt(velocity * velocity + 2 * gravity * max(0f, to - from))
    val end = start + (speed - velocity) / gravity
}
private data class Hit(val id: Int, val start: Float, val speed: Float, val strength: Float = 1f, val side: Int = 0)
enum class Cue(val volume: Float) { MOVE(.68f), FLIP(.85f), LAND(1f), POP(.9f), SCORE(1f), SETTLE(.57f) }
enum class Input { LEFT, RIGHT, FLIP, BACK, DROP }
private enum class Phase { FALL, LAND, EXTEND, MATCH, POP, COLLAPSE, OVER }

class Play(val run: Round, val reduced: Boolean = false, val cue: (Cue) -> Unit = {}) {
    private var phase = Phase.FALL
    private var deadline = 0f
    private var lock = Float.POSITIVE_INFINITY
    private var extended = false
    private var chain = 1
    private val flights = mutableMapOf<Int, Flight>()
    private val hits = mutableListOf<Hit>()
    private val pops = mutableListOf<Float>()
    private val settles = mutableListOf<Float>()
    private var impactAt = Float.POSITIVE_INFINITY
    private var pending: Input? = null
    private var previous = ' '
    private var flipAt = -1f
    private var spawnAt = 0f
    private var fallAt = .18f
    private var col = 2f
    private var lateral = 0f
    private var scoreAt = -1f
    private var previewKey = -1
    private var preview = emptyMap<Int,Int>()
    val ranks = mutableMapOf<Int,Int>()
    var popAt = -2f
    var time = 0f
    var direction = 1
    var award: Award? = null
    var daily = false
    private var hintUntil = 6f
    val showingHint get() = run.challenge && !run.hit && time < hintUntil
    fun revealHint() { hintUntil = time + 6f }
    var receipt = ""
    private var noteStart = 0f
    private var cleared = emptyList<String>()
    val noteWord: String? get() = if (award != null || cleared.isEmpty()) null
        else cleared[min(cleared.lastIndex, ((time - noteStart)/5).toInt())]
    var earned = 0
    var score = 0
    val over get() = phase == Phase.OVER
    val canPlay get() = phase == Phase.FALL || phase == Phase.EXTEND
    val advance get() = if (reduced) 1f else ease((time - spawnAt) / .25f)
    val turn get() = if (reduced) 1f else clamp((time - flipAt) / .184f)
    private val entry get() = if (reduced) 0f else .68f * (1 - ease((time - spawnAt) / .26f))

    fun input(action: Input) {
        if (!canPlay) {
            if (phase == Phase.LAND && run.ready.points == 0) pending = action
            return
        }
        val piece = run.active ?: return
        when (action) {
            Input.LEFT, Input.RIGHT -> {
                val c = piece.column + if (action == Input.LEFT) -1 else 1
                if (c !in 0..5 || piece.y > run.floor(c) + .11f) return
                piece.column = c
                piece.y = min(piece.y, run.floor(c).toFloat())
                if (piece.y < run.floor(c) && lock.isFinite()) {
                    piece.speed = 0f
                    lock = Float.POSITIVE_INFINITY
                }
                cue(Cue.MOVE)
            }
            Input.FLIP, Input.BACK -> {
                direction = if (action == Input.BACK) -1 else 1
                previous = piece.letter
                flipAt = time
                java.util.Collections.rotate(piece.faces, -direction)
                cue(Cue.FLIP)
            }
            Input.DROP -> land(piece, !lock.isFinite())
        }
    }

    private fun land(p: Piece, hard: Boolean) {
        val row = run.floor(p.column)
        run.lock()
        deadline = time
        if (hard) {
            val f = Flight(p.y - entry, row.toFloat(), time, p.speed + 4.8f, 151f, col)
            flights[p.id] = f
            impact(p, row, f.speed, f.end)
            deadline = f.end
        }
        phase = Phase.LAND
        lock = Float.POSITIVE_INFINITY
    }

    private fun impact(p: Piece, row: Int, speed: Float, at: Float) {
        hits += Hit(p.id, at, speed)
        for (d in 0..min(3, 9 - row)) {
            val index = (row + d) * 6 + p.column
            if (d > 0) hits += Hit(run.board[index]?.id ?: break, at + d * .019f, speed, .76f.pow(d))
            if (d < 2) for (side in listOf(-1, 1)) {
                if (p.column + side !in 0..5) continue
                val id = run.board[index + side]?.id ?: continue
                hits += Hit(id, at + .012f + d * .021f, speed, if (d == 0) .42f else .22f, side)
            }
        }
        impactAt = at
    }

    private fun spawn(extending: Boolean = false) {
        if (run.full) { phase = Phase.OVER; return }
        run.spawn()
        phase = if (extending) Phase.EXTEND else Phase.FALL
        deadline = time + 1.25f
        spawnAt = time
        fallAt = time + .18f
        col = 2f
        lateral = 0f
        flipAt = -1f
        pending?.let { pending = null; input(it) }
    }

    fun tick(interval: Float) {
        if (over) return
        val dt = interval.coerceIn(0f, 1f / 30)
        time += dt
        award?.let {
            if (time - it.start >= .54f) {
                score = it.total
                scoreAt = time
                award = null
                cue(Cue.SCORE)
            }
        }
        if (time >= impactAt) { impactAt = Float.POSITIVE_INFINITY; cue(Cue.LAND) }
        if (settles.isNotEmpty() && time >= settles.first()) {
            settles.removeAll { it <= time + .04f }
            cue(Cue.SETTLE)
        }
        if (pops.isNotEmpty() && time >= pops.first()) {
            pops.removeAll { it <= time }
            cue(Cue.POP)
        }
        hits.removeAll { time - it.start >= .510f }
        flights.values.removeAll { it.end <= time }
        run.active?.let {
            val error = col - it.column
            val change = lateral + 37 * error
            val decay = exp(-37 * dt)
            col = it.column + (error + change * dt) * decay
            lateral = (lateral - 37 * change * dt) * decay
        }
        if (phase != Phase.FALL && time < deadline) return
        when (phase) {
            Phase.FALL -> {
                val p = run.active ?: return
                if (time >= lock) land(p, false)
                else if (!lock.isFinite() && time >= fallAt && drift(p, dt)) {
                    impact(p, run.floor(p.column), p.speed, time)
                    lock = time + max(245, 490 - 22 * run.level) / 1000f
                }
            }
            Phase.LAND -> when {
                run.ready.points == 0 -> { chain = 1; spawn() }
                !extended && run.canExtend() -> { extended = true; spawn(true) }
                else -> { pending = null; phase = Phase.MATCH; deadline = time + if (reduced) .045f else .155f }
            }
            Phase.MATCH, Phase.EXTEND -> {
                ranks.clear()
                for (word in run.ready.words) word.cells.forEachIndexed { i, cell -> ranks[cell] = min(i, ranks[cell] ?: i) }
                popAt = time
                phase = Phase.POP
                deadline = time + if (reduced) .11f else .40f + ranks.values.max() * .045f
                if (reduced) cue(Cue.POP) else pops += ranks.values.toSortedSet().map { time + .135f + it * .045f }
            }
            Phase.POP -> clear()
            Phase.COLLAPSE -> {
                if (run.ready.points > 0) {
                    chain++
                    phase = Phase.MATCH
                    deadline = time + if (reduced) .08f else .13f
                } else if (!run.full || award == null) {
                    chain = 1
                    // The waiting piece stays at the top throughout the clear.
                    if (run.active == null) spawn()
                    else { phase = Phase.FALL; fallAt = time + .18f }
                }
            }
            Phase.OVER -> Unit
        }
    }

    private fun drift(p: Piece, dt: Float): Boolean {
        val floor = run.floor(p.column).toFloat()
        var remaining = dt
        val gap = floor - .55f - p.y
        if (gap > 0) {
            val terminal = 1 / max(.295f, 1.02f * .89f.pow(run.level - 1))
            val relative = p.speed - terminal
            val decay = exp(-dt / .48f)
            val travel = terminal * dt + relative * .48f * (1 - decay)
            if (travel < gap) {
                p.y += travel
                p.speed = terminal + relative * decay
                return false
            }
            val glide = dt * gap / travel
            p.y = floor - .55f
            p.speed = terminal + relative * exp(-glide / .48f)
            remaining -= glide
        }
        val distance = max(0f, floor - p.y)
        val delta = p.speed * remaining + 21.5f * remaining * remaining
        if (delta >= distance) {
            p.speed = sqrt(p.speed * p.speed + 86 * distance)
            p.y = floor
            return true
        }
        p.y += delta
        p.speed += 43 * remaining
        return false
    }

    private fun clear() {
        val before = run.board.copyOf()
        val cells = run.ready.cells.keys
        val x = cells.sumOf { it % 6 }.toFloat() / cells.size + .5f
        val y = cells.sumOf { it / 6 }.toFloat() / cells.size + .5f
        cleared = run.ready.words.map { it.text }
        hintUntil = 0f
        noteStart = time
        receipt = cleared.joinToString(" + ")
        daily = !run.hit && run.target in cleared
        earned = run.clear(chain)
        previewKey = -1
        if (reduced) { score = run.score; cue(Cue.SCORE) }
        else award = Award(x, y, time, run.score)
        extended = false
        phase = Phase.COLLAPSE
        deadline = time + if (reduced) .075f else .15f
        if (reduced) return
        val stagger = IntArray(6)
        for (i in 59 downTo 0) {
            val tile = run.board[i] ?: continue
            val from = before.indexOf(tile) / 6
            if (from == i / 6) continue
            val f = Flight(from.toFloat(), (i / 6).toFloat(), time + stagger[i % 6]++ * .018f, 0f, 106f)
            flights[tile.id] = f
            hits += Hit(tile.id, f.end, f.speed)
            settles += f.end
            deadline = max(deadline, f.end + .18f)
        }
        settles.sort()
    }

    fun markers(): Map<Int,Int> {
        if (phase == Phase.LAND || phase == Phase.POP) return emptyMap()
        if (run.ready.points > 0) return run.ready.cells
        val p = run.active ?: return emptyMap()
        val cell = run.floor(p.column) * 6 + p.column
        val key = (p.id * 60 + cell) * 26 + (p.letter - 'A')
        if (key != previewKey) {
            previewKey = key
            preview = run.preview(cell, p.letter).cells.takeIf { cell in it } ?: emptyMap()
        }
        return preview
    }

    fun bounce(p: Pose, i: Int) {
        val age = time - scoreAt - min(i, 6) * .009f
        if (reduced || age !in 0f.. .465f) return
        var squash = 0f
        var hop = 0f
        when {
            age < .065f -> squash = .17f * (1 - ease(age / .065f))
            age < .275f -> { val t = (age - .065f) / .21f; hop = .92f * t * (1 - t) }
            age < .335f -> squash = .1f * sin((age - .275f) / .06f * PI_F)
            else -> { val t = clamp((age - .335f) / .13f); hop = .26f * t * (1 - t) }
        }
        p.y += (squash * .28f - hop) * p.scale
        p.rx += hop * .8f
        p.lift += hop * .85f
        p.sx *= 1 + squash * .35f
        p.sy *= 1 + hop * .16f - squash
    }

    private fun hand(id: Int) = if (sin(id * 73.39f) < 0) -1 else 1

    private fun vary(p: Pose, id: Int, gloss: Boolean) {
        p.roll += sin(id * 13.7f) * .065f
        p.rx += sin(id * 7.52f) * .063f
        p.ry += cos(id * 18.31f) * .052f
        if (reduced) return
        for (hit in hits) {
            val age = time - hit.start
            if (hit.id != id || age < 0 || (!gloss && age >= .395f)) continue
            val tail = if (gloss) clamp((.49f-age)/.13f) else 1f
            val strength = tail * hit.strength * min(1f, .42f + hit.speed * .038f)
            val ring = (if (gloss) 1.32f else 1f) * strength * exp(-age / (if (gloss) .130f else .102f)) * sin(age / .027f)
            if (hit.strength == 1f) {
                var elapsed = if (gloss) max(0f, age-.042f) else age
                var velocity = if (gloss) min(8.7f,5.3f+.15f*hit.speed) else min(7.2f, 4.25f + .125f * hit.speed)
                for (n in 0..(if (gloss) 2 else 1)) {
                    val duration = 2 * velocity / 98
                    if (elapsed < duration) {
                        val hop = (velocity - 49 * elapsed) * elapsed
                        p.y -= hop
                        p.lift += hop * .48f
                        break
                    }
                    elapsed -= duration
                    velocity *= if (gloss) .53f else .47f
                }
                val jelly = if (gloss) strength * .46f * exp(-age / .168f) * sin(age * PI_F / .085f)
                            else strength * .34f * exp(-age / .135f) * sin(age * PI_F / .071f)
                p.sx *= 1 + jelly * .75f
                p.sy *= 1 - jelly
                p.y += jelly * (if (gloss) .37f else .23f)
                p.roll += hand(id) * ring * .17f
                p.rx += ring * .18f
            } else {
                p.sx *= 1 + ring * .1f
                p.sy *= 1 - ring * .13f
                p.x += hit.side * ring * .092f
                p.y += ring * .071f
                p.roll += (if (hit.side == 0) hand(id) else hit.side) * ring * .11f
                p.rx -= ring * .106f
            }
        }
    }

    fun letters(gloss: Boolean = true): MutableList<Pose> {
        val out = mutableListOf<Pose>()
        val stack = FloatArray(6) { 10.5f }
        for (i in 59 downTo 0) {
            val tile = run.board[i] ?: continue
            val c = i % 6
            val p = Pose(tile.letter, c + .5f, i / 6 + .5f)
            if (!reduced) flights[tile.id]?.let { f ->
                val t = clamp((time - f.start) / max(f.end - f.start, .001f))
                val arc = sin(t * PI_F)
                val dt = max(0f, time - f.start)
                p.x += ((f.column ?: c.toFloat()) - c) * (1 - ease(t))
                p.y = min(f.to, f.from + f.velocity * dt + f.gravity * dt * dt / 2) + .5f
                p.roll = arc * .32f * hand(tile.id)
                p.rx = arc * .22f
                p.ry = -arc * .115f * hand(tile.id)
                p.lift = arc * .12f
                p.accent = f.column != null
                p.sy += .22f * arc
                p.sx -= .095f * arc
            }
            vary(p, tile.id, gloss)
            p.y = min(p.y, stack[c] - .944f)
            stack[c] = p.y
            if (phase == Phase.POP && i in ranks) {
                val t = clamp(if (reduced) (time - popAt) / .1f else (time - popAt - ranks.getValue(i) * .045f) / .4f)
                if (t >= 1) continue
                p.accent = true
                val vanish = clamp((t - .18f) / .82f)
                p.scale = (1 + .1f * sin(t * PI_F)) * (1 - vanish * vanish * (3 - 2 * vanish))
                if (!reduced) {
                    val ripple = sin(t * 2 * PI_F) * (1 - t)
                    p.sx *= 1 + .17f * ripple
                    p.sy *= 1 - .12f * ripple
                    p.y -= sin(t * PI_F) * .34f
                    p.rx -= t * 1.6f
                    p.roll += t * hand(tile.id) * .32f
                }
            }
            out.add(p)
        }
        run.active?.let { piece ->
            val p = Pose(piece.letter, (if (reduced) piece.column.toFloat() else col) + .5f,
                (if (reduced) floor(piece.y) else piece.y) + .5f, accent = true)
            if (!reduced) {
                val age = time - spawnAt
                val air = clamp((run.floor(piece.column) - piece.y) / .9f)
                val swing = sin(age * 2.56f + piece.id * .57f)
                p.y -= entry
                p.roll = air * (.12f * swing + .035f * sin(age * 5.5f)) + (lateral * .018f).coerceIn(-.21f,.21f)
                p.rx = air * .105f * cos(age * 2.8f) + .34f * (1 - clamp(age / .26f))
                p.ry = air * .105f * swing
                p.lift = .38f * air
                if (turn < 1) {
                    val angle = PI_F * (1 - cos(PI_F * turn)) / 2
                    p.ry += direction * (if (angle < PI_F / 2) angle else angle - PI_F)
                    if (angle < PI_F / 2) p.letter = previous
                    p.lift += .33f * sin(angle)
                }
            }
            vary(p, piece.id, gloss)
            out.add(p)
        }
        return out
    }
}

fun gestureInput(dx: Float, dy: Float, travel: Float): Input? = when {
    dy >= 22 && dy >= kotlin.math.abs(dx)*.9f -> Input.DROP
    kotlin.math.abs(dx) >= 18 && kotlin.math.abs(dx) > kotlin.math.abs(dy) -> if (dx < 0) Input.LEFT else Input.RIGHT
    travel < 10 -> Input.FLIP
    else -> null
}
