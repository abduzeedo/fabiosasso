package com.fabiosasso.lettrix

import kotlin.math.min
import kotlin.random.Random

data class Lexicon(val words: Set<String>, val starters: List<String>)
data class Tile(val letter: Char, val id: Int)
class Piece(val faces: MutableList<Char>, val id: Int) {
    var column = 2
    var y = 0f
    var speed = 0f
    val letter get() = faces.first()
}
data class Reading(val text: String, val cells: List<Int>, val axis: Int, var points: Int)
class Match(val words: List<Reading>) {
    val cells = mutableMapOf<Int, Int>()
    init {
        for (word in words) for (cell in word.cells) cells[cell] = (cells[cell] ?: 0) or word.axis
        for (word in words) if (word.cells.any { cells[it] == 3 }) word.points *= 2
    }
    val points = words.sumOf { it.points }
}

class DailyDeck(private val start: List<String>, private val deck: List<String>, val day: Long) {
    fun hand(turn: Int): MutableList<Char> {
        val faces = start.getOrNull(turn) ?: deck[((day * 37 + turn - start.size) % deck.size).toInt()]
        return faces.toMutableList()
    }
}

class Round(private val lexicon: Lexicon, private val rng: Random = Random.Default,
            private val dailyDeck: DailyDeck? = null) {
    val challenge = dailyDeck != null
    private var turn = 0
    companion object {
        private const val VOWELS = "AAAEEEEEIIIOOOUU"
        private const val CONSONANTS = "BBCCDDFGGHHJKLLLMMNNNNPQRRRRSSSSTTTTTVWWXYYZ"
        private const val POOL = VOWELS + CONSONANTS
        fun pointsFor(length: Int) = points[length]
        private val points = intArrayOf(0,0,0,100,250,500,1000,2000,4000,8000,16000)
        private val lanes = List(10) { r -> List(6) { r * 6 + it } } +
            List(6) { c -> List(10) { it * 6 + c } }
    }
    val board = arrayOfNulls<Tile>(60)
    val found = mutableListOf<String>()
    private val bag = mutableListOf<Char>()
    private var serial = 60
    private var dry = 0
    val level get() = min(12, 1 + found.size / 5)
    val full get() = (0..5).any { board[it] != null }
    val roundID = java.util.UUID.randomUUID().toString()
    val day = dailyDeck?.day ?: System.currentTimeMillis() / 86400000L
    var target = ""
    var hit = false
    val moves = StringBuilder()
    var score = 0
    var ready = Match(emptyList())
    var active: Piece? = null
    val queue = if (challenge) MutableList(3) { deal() } else opening()
    init { spawn() }

    private fun deal(): MutableList<Char> {
        dailyDeck?.let { return it.hand(turn++) }
        if (bag.isEmpty()) {
            bag.addAll(("AAABCDEEEEFGHIIIJKLLMNNNOOOPRRRSSSTTTTUUW" + "QXVYZ".random(rng)).toList())
            bag.shuffle(rng)
        }
        val first = bag.removeAt(bag.lastIndex)
        val other = if (first in VOWELS) CONSONANTS else VOWELS
        val faces = mutableListOf(first, other.random(rng))
        repeat(2) { faces.add(POOL.filterNot { it in faces }.random(rng)) }
        return faces
    }

    private fun opening(): MutableList<MutableList<Char>> {
        val candidates = lexicon.starters.filter { it.length == 3 && it in lexicon.words }.toMutableList()
        val faces = MutableList(3) { mutableListOf<Char>() }
        repeat(3) {
            val word = candidates.randomOrNull(rng) ?: return MutableList(3) { deal() }
            for (i in 0..2) faces[i].add(word[i])
            candidates.removeAll { next -> (0..2).any { next[it] in faces[it] } }
        }
        for (letters in faces) {
            val options = when (letters.count { it in VOWELS }) {
                0 -> VOWELS
                3 -> CONSONANTS
                else -> POOL
            }
            letters.add(options.filterNot { it in letters }.random(rng))
        }
        return faces
    }

    fun floor(col: Int) = ((0..9).firstOrNull { board[it * 6 + col] != null } ?: 10) - 1

    fun spawn() {
        if (full) return
        val faces = queue.removeAt(0)
        queue.add(deal())
        if (!challenge && dry >= (if (level < 4) 3 else 5)) {
            rescue(faces)?.let { faces[3] = it }
            dry = 0
        }
        active = Piece(faces, serial++)
    }

    private fun rescue(faces: List<Char>): Char? {
        val possible = mutableSetOf<Char>()
        for (c in 0..5) for (letter in 'A'..'Z') {
            if (letter in possible) continue
            val index = floor(c) * 6 + c
            if (preview(index, letter).points == 0) continue
            if (letter in faces) return null
            possible.add(letter)
        }
        return possible.randomOrNull(rng)
    }

    fun preview(index: Int, letter: Char): Match {
        val trial = board.copyOf()
        trial[index] = Tile(letter, -1)
        return scan(trial)
    }

    fun lock() {
        val piece = active ?: return
        moves.append(piece.column).append(piece.letter)
        board[floor(piece.column) * 6 + piece.column] = Tile(piece.letter, piece.id)
        active = null
        ready = scan(board)
        dry = if (ready.points == 0) dry + 1 else 0
    }

    // Highest scoring non-overlapping segmentation of each row and column.
    fun scan(tiles: Array<Tile?>): Match {
        val words = mutableListOf<Reading>()
        for ((axis, lane) in lanes.withIndex()) {
            val scores = IntArray(lane.size + 1)
            val best = Array<List<Reading>>(lane.size + 1) { emptyList() }
            for (end in 1..lane.size) {
                scores[end] = scores[end - 1]
                best[end] = best[end - 1]
                var text = ""
                for (start in end - 1 downTo 0) {
                    val tile = tiles[lane[start]] ?: break
                    text = tile.letter + text
                    val value = points[end - start]
                    val total = scores[start] + value
                    if (value > 0 && total > scores[end] && text in lexicon.words) {
                        scores[end] = total
                        best[end] = best[start] + Reading(text, lane.subList(start, end), if (axis < 10) 1 else 2, value)
                    }
                }
            }
            words += best.last()
        }
        return Match(words)
    }

    fun canExtend(): Boolean {
        if (full || ready.points == 0) return false
        for (col in 0..5) for (letter in queue.first()) {
            val cell = floor(col) * 6 + col
            val trial = preview(cell, letter)
            if (trial.points > ready.points && trial.words.any { cell in it.cells && it.cells.any(ready.cells::containsKey) }) return true
        }
        return false
    }

    fun clear(chain: Int): Int {
        for (col in 0..5) {
            var dest = 54 + col
            for (i in dest downTo col step 6) {
                val tile = board[i]
                board[i] = null
                if (tile != null && i !in ready.cells) {
                    board[dest] = tile
                    dest -= 6
                }
            }
        }
        moves.append('!')
        val extra = if (hit) 0 else ready.words.firstOrNull { it.text == target }?.points ?: 0
        if (extra > 0) hit = true
        val earned = (ready.points + extra) * chain + if (board.all { it == null }) 5000 else 0
        score += earned
        found += ready.words.map { it.text }
        ready = scan(board)
        return earned
    }
}
