package com.fabiosasso.lettrix

import org.junit.Assert.*
import org.junit.Test
import java.io.File
import kotlin.random.Random

class PlayTest {
    private fun game(vararg words: String) = Round(Lexicon(words.toSet(),emptyList()),Random(123))
    private fun Play.advanceUntil(condition: () -> Boolean) {
        repeat(300) {
            if (condition()) return
            tick(1f / 60)
        }
        fail("Timed out at " + time)
    }
    private fun Round.place(text: String, cell: Int, step: Int = 1) {
        text.forEachIndexed { i,ch -> board[cell+i*step] = Tile(ch,cell+i*step) }
    }

    @Test fun realOpeningsAndFirstWord() {
        val dir = File("../../ios/Resources")
        val lex = Lexicon(dir.resolve("words.txt").readLines().toSet(),
            dir.resolve("starters.txt").readText().trim().split(Regex("\\s+")))
        val starts = mutableSetOf<String>()
        repeat(20) { seed ->
            val run = Round(lex, Random(seed))
            val play = Play(run)
            assertTrue(run.board.all { it == null })
            val deals = listOf(run.active!!.faces) + run.queue.take(2)
            assertTrue(deals.all { it.toSet().size == 4 })
            for (i in 0..2) assertTrue(deals.joinToString("") { it[i].toString() } in lex.words)
            val first = deals.joinToString("") { it[0].toString() }
            starts += first
            repeat(3) { index ->
                repeat(index) { play.input(Input.RIGHT) }
                play.input(Input.DROP)
                if (index < 2) play.advanceUntil { play.canPlay }
            }
            play.advanceUntil { play.score > 0 }
            assertEquals(5100,play.score)
            assertEquals(listOf(first),run.found)
        }
        assertTrue(starts.size > 10)
    }

    @Test fun dailyChallengeStartsWithTheSameFacesAndSolves() {
        val start = listOf("ODTA","AMRN","REPM","USNT")
        val deck = DailyDeck(start,listOf("AEBC","EAHD","NQIE","TRGE","ILKB"),20813L)
        val run = Round(Lexicon(setOf("DRUM"),emptyList()),dailyDeck=deck)
        run.target = "DRUM"
        val answer = "DMRU"
        listOf(0,3,1,2).forEachIndexed { turn, col ->
            val piece = requireNotNull(run.active)
            assertEquals(start[turn],piece.faces.joinToString(""))
            piece.column = col
            while (piece.letter != answer[turn]) piece.faces.add(piece.faces.removeAt(0))
            run.lock()
            run.spawn()
        }
        assertEquals(5500,run.clear(1))
        assertEquals("0D3M1R2U!",run.moves.toString())
        assertEquals("EAHD",run.active!!.faces.joinToString(""))
        assertEquals("ODTA",deck.hand(0).joinToString(""))
    }

    @Test fun dailyWordAndReplay() {
        val run = game("CAT")
        run.target = "CAT"
        for (expected in listOf(5200,5100)) {
            "CAT".forEachIndexed { column, ch ->
                run.active = Piece(mutableListOf(ch),column).apply { this.column = column }
                run.lock()
            }
            assertEquals(expected,run.clear(1))
        }
        assertTrue(run.hit)
        assertEquals("0C1A2T!0C1A2T!",run.moves.toString())
    }

    @Test fun crossingAndLongestMatch() {
        val run = game("LUST","LUS","SUN")
        run.place("LUST",48)
        run.place("SUN",43,6)
        val match = run.scan(run.board)
        assertEquals(700,match.points)
        assertEquals(3,match.cells[49])
        run.board.fill(null)
        run.place("LUST",36,6)
        assertEquals(250,run.scan(run.board).points)
    }

    @Test fun fourFlipsAndNoDiagonalDrop() {
        val play = Play(game())
        val p = play.run.active!!
        val faces = p.faces.toList()
        repeat(4) { play.input(Input.FLIP) }
        assertEquals(faces,p.faces)
        play.input(Input.BACK)
        assertEquals(faces.last(),p.letter)
        play.input(Input.LEFT)
        play.input(Input.DROP)
        assertEquals(p.letter,play.run.board[55]?.letter)
    }

    @Test fun hardDropSquashesReboundsAndSettles() {
        val play = Play(game())
        play.input(Input.DROP)
        play.advanceUntil { play.canPlay }
        val poses = List(30) {
            play.tick(1f / 60)
            play.letters().first()
        }
        assertTrue(poses.any { it.sx > 1.1f && it.sy < .85f })
        assertTrue(poses.minOf { it.y } < 9.3f)
        assertEquals(9.5f, poses.last().y, .001f)
        assertEquals(1f, poses.last().sy, .001f)
    }

    @Test fun waitingPieceAndScoreHit() {
        val run = game("CAT","CATS")
        run.place("CA",54)
        run.active!!.faces[0] = 'T'
        run.queue[0][0] = 'S'
        val cues = mutableListOf<Cue>()
        val play = Play(run) { cues.add(it) }
        play.input(Input.DROP)
        play.advanceUntil { play.canPlay }
        val waiting = run.active!!
        play.advanceUntil { !play.canPlay }
        play.input(Input.DROP)
        play.advanceUntil { play.award != null }
        assertEquals(0,play.score)
        assertSame(waiting,run.active)
        assertEquals(0f,waiting.y,0f)
        val start = play.time
        play.advanceUntil { Cue.SCORE in cues }
        assertEquals(.54f,play.time-start,.017f)
        assertEquals(5100,play.score)
        assertEquals(3,cues.count { it == Cue.POP })
        assertEquals(1,cues.count { it == Cue.SCORE })
        assertTrue(waiting.y < .1f)
        val digit = Pose('5',0f,0f)
        play.bounce(digit,0)
        assertTrue(digit.sy < 1f)
    }

    @Test fun collapseMakesChain() {
        val run = game("CAT","DOG")
        run.place("CAT",54)
        run.place("DOG",48)
        run.ready = Match(listOf(Reading("CAT",listOf(54,55,56),1,100)))
        assertEquals(100,run.clear(1))
        assertEquals("DOG",run.ready.words.single().text)
        assertEquals(5200,run.clear(2))
        assertEquals(5300,run.score)
    }

    @Test fun fullColumnEndsRound() {
        val play = Play(game())
        repeat(10) {
            play.input(Input.DROP)
            play.advanceUntil { play.canPlay || play.over }
        }
        assertTrue(play.over)
    }
}
