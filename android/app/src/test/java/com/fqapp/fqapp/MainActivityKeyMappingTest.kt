package com.fqapp.fqapp

import android.view.KeyEvent
import org.junit.Assert.assertEquals
import org.junit.Test

class MainActivityKeyMappingTest {
    @Test
    fun mapsPhysicalPageTurnKeysCorrectly() {
        assertEquals(1, pageTurnDirectionForKeyCode(KeyEvent.KEYCODE_VOLUME_DOWN))
        assertEquals(1, pageTurnDirectionForKeyCode(KeyEvent.KEYCODE_PAGE_DOWN))
        assertEquals(1, pageTurnDirectionForKeyCode(KeyEvent.KEYCODE_DPAD_RIGHT))

        assertEquals(-1, pageTurnDirectionForKeyCode(KeyEvent.KEYCODE_VOLUME_UP))
        assertEquals(-1, pageTurnDirectionForKeyCode(KeyEvent.KEYCODE_PAGE_UP))
        assertEquals(-1, pageTurnDirectionForKeyCode(KeyEvent.KEYCODE_DPAD_LEFT))

        assertEquals(0, pageTurnDirectionForKeyCode(KeyEvent.KEYCODE_BACK))
        assertEquals(0, pageTurnDirectionForKeyCode(KeyEvent.KEYCODE_DPAD_CENTER))
    }
}
