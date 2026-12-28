package co.steale.dropcase

import org.junit.Assert.*
import org.junit.Test

class StageTest {
    @Test fun boardAndClueFitPhoneFoldableAndTabletWindows() {
        val sizes = listOf(320 to 568, 393 to 852, 344 to 804, 740 to 850, 840 to 740,
            600 to 960, 1024 to 600, 1194 to 834, 1366 to 1024, 680 to 420, 320 to 350)
        for ((w,h) in sizes) {
            val s = Stage(w.toFloat(),h.toFloat())
            assertEquals(w/2f,s.left + 3*s.unit,.01f)
            assertTrue(s.left >= 0 && s.top >= s.headerY*2)
            assertTrue(s.clueY-24 >= s.top + 10*s.unit - .01f)
            assertTrue(s.keys + s.nextSize/2 < h)
            assertTrue(s.edge + s.scoreWidth < s.next)
            if (s.wide) {
                assertEquals(24f,s.edge,0f)
                assertTrue(s.edge + s.scoreWidth < (w-s.clueWidth)/2)
                assertTrue((w+s.clueWidth)/2 < s.next)
            } else {
                assertTrue(s.clueY+24 < s.caption)
            }
        }
    }

    @Test fun largeWindowControlsScaleWhilePhoneControlsKeepTheirSize() {
        val phone = Stage(390f,844f)
        val tablet = Stage(1366f,1024f)
        assertEquals(15f,phone.logo,0f)
        assertEquals(24f,tablet.logo,.01f)
        assertTrue(tablet.scoreSize > phone.scoreSize)
        assertTrue(tablet.nextSize > phone.nextSize)
        assertFalse(Stage(850f,840f).wide)
        assertTrue(tablet.wide)
    }
}
