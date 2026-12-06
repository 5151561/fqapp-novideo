package com.fqapp.fqapp

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ReaderStatusDeduplicatorTest {
    @Test
    fun suppressesRedundantBroadcastsWithinSameMinuteAndBatteryState() {
        val dedup = ReaderStatusDeduplicator()
        val minuteStart = 1_789_027_200_000L // divisible by 60_000

        // Initial emission passes.
        assertTrue(dedup.shouldEmit("s1", 67, false, minuteStart, force = true))
        // Repeated battery voltage/temp broadcasts in the same minute are suppressed.
        assertFalse(dedup.shouldEmit("s1", 67, false, minuteStart + 5_000L))
        assertFalse(dedup.shouldEmit("s1", 67, false, minuteStart + 59_999L))

        // Battery percent change emits.
        assertTrue(dedup.shouldEmit("s1", 66, false, minuteStart + 59_999L))
        assertFalse(dedup.shouldEmit("s1", 66, false, minuteStart + 59_999L))

        // Charging state change emits.
        assertTrue(dedup.shouldEmit("s1", 66, true, minuteStart + 59_999L))
        assertFalse(dedup.shouldEmit("s1", 66, true, minuteStart + 59_999L))

        // Minute boundary emits.
        assertTrue(dedup.shouldEmit("s1", 66, true, minuteStart + 60_000L))
        assertFalse(dedup.shouldEmit("s1", 66, true, minuteStart + 61_000L))
    }

    @Test
    fun forceAndResetAlwaysAllowEmission() {
        val dedup = ReaderStatusDeduplicator()
        val ts = 1_789_027_200_000L

        assertTrue(dedup.shouldEmit("s1", 50, false, ts, force = true))
        // Force (e.g. onListen / start / timezone change) always emits.
        assertTrue(dedup.shouldEmit("s1", 50, false, ts, force = true))
        // Session change emits.
        assertTrue(dedup.shouldEmit("s2", 50, false, ts))
        // Reset allows same tuple to emit again.
        dedup.reset()
        assertTrue(dedup.shouldEmit("s2", 50, false, ts))
    }
}
