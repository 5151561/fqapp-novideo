package com.fqapp.fqapp

import android.content.Context
import android.view.View
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.mockito.Mockito.mock
import org.mockito.Mockito.`when`

class EinkRefreshPluginTest {
    private lateinit var context: Context
    private lateinit var decorView: View

    @Before
    fun setUp() {
        context = mock(Context::class.java)
        decorView = mock(View::class.java)
        FakeHisenseEpdManager.clearCount = 0
        FakeOnyxApplyGc.applyCount = 0
        FakeOnyxInvalidate.lastView = null
        FakeOnyxInvalidate.lastMode = null
        FakeBigmeEpdManager.refreshCount = 0
        FakeMeebookEpdController.refreshCount = 0
    }

    @Test
    fun genericFallbackWhenNoVendorClassExists() {
        val driver = EpdRefreshDriver(classLoader = { null })
        assertFalse(driver.isSupported())
        assertEquals("generic", driver.vendor())
        assertFalse(driver.refresh(context, decorView))
    }

    @Test
    fun hisenseAdapterInvokesForceClearOnSystemService() {
        val service = FakeHisenseEpdManager()
        `when`(context.getSystemService("epd")).thenReturn(service)

        val driver = EpdRefreshDriver(
            classLoader = { name ->
                if (name == "com.hmct.epd.EpdManager") FakeHisenseEpdManager::class.java else null
            },
        )
        assertTrue(driver.isSupported())
        assertEquals("hisense", driver.vendor())
        assertTrue(driver.refresh(context, null))
        assertEquals(1, FakeHisenseEpdManager.clearCount)
    }

    @Test
    fun onyxAdapterInvokesApplyGCOnce() {
        val driver = EpdRefreshDriver(
            classLoader = { name ->
                if (name == "android.onyx.hardware.device.EpdController") {
                    FakeOnyxApplyGc::class.java
                } else {
                    null
                }
            },
        )
        assertTrue(driver.isSupported())
        assertEquals("onyx", driver.vendor())
        assertTrue(driver.refresh(context, null))
        assertEquals(1, FakeOnyxApplyGc.applyCount)
    }

    @Test
    fun onyxAdapterInvokesInvalidateWithDecorViewAndGcMode() {
        val driver = EpdRefreshDriver(
            classLoader = { name ->
                if (name == "android.onyx.hardware.device.EpdController") {
                    FakeOnyxInvalidate::class.java
                } else {
                    null
                }
            },
        )
        assertTrue(driver.isSupported())
        assertEquals("onyx", driver.vendor())
        // Without an attached Activity decorView, invalidate cannot run and fails gracefully.
        assertFalse(driver.refresh(context, null))
        assertTrue(driver.refresh(context, decorView))
        assertSame(decorView, FakeOnyxInvalidate.lastView)
        assertEquals(FakeUpdateMode.GC, FakeOnyxInvalidate.lastMode)
    }

    @Test
    fun bigmeAdapterInvokesXrzEpdManager() {
        val service = FakeBigmeEpdManager()
        `when`(context.getSystemService("epd")).thenReturn(service)

        val driver = EpdRefreshDriver(
            classLoader = { name ->
                if (name == "com.xrz.epd.EpdManager") FakeBigmeEpdManager::class.java else null
            },
        )
        assertTrue(driver.isSupported())
        assertEquals("bigme", driver.vendor())
        assertTrue(driver.refresh(context, decorView))
        assertEquals(1, FakeBigmeEpdManager.refreshCount)
    }

    @Test
    fun meebookAdapterInvokesBoyueOrWidgetEpdController() {
        val driver = EpdRefreshDriver(
            classLoader = { name ->
                if (name == "android.widget.EpdController") {
                    FakeMeebookEpdController::class.java
                } else {
                    null
                }
            },
        )
        assertTrue(driver.isSupported())
        assertEquals("meebook", driver.vendor())
        assertTrue(driver.refresh(context, decorView))
        assertEquals(1, FakeMeebookEpdController.refreshCount)
    }

    class FakeHisenseEpdManager {
        @Suppress("unused")
        fun forceClear() {
            clearCount++
        }

        companion object {
            var clearCount = 0
        }
    }

    class FakeOnyxApplyGc {
        companion object {
            var applyCount = 0

            @JvmStatic
            @Suppress("unused")
            fun applyGCOnce() {
                applyCount++
            }
        }
    }

    enum class FakeUpdateMode {
        DU,
        GC,
    }

    class FakeOnyxInvalidate {
        companion object {
            var lastView: View? = null
            var lastMode: FakeUpdateMode? = null

            @JvmStatic
            @Suppress("unused")
            fun invalidate(view: View, mode: FakeUpdateMode) {
                lastView = view
                lastMode = mode
            }
        }
    }

    class FakeBigmeEpdManager {
        @Suppress("unused")
        fun fullRefresh() {
            refreshCount++
        }

        companion object {
            var refreshCount = 0
        }
    }

    class FakeMeebookEpdController {
        companion object {
            var refreshCount = 0

            @JvmStatic
            @Suppress("unused")
            fun refreshScreen(view: View) {
                lastView = view
                refreshCount++
            }

            var lastView: View? = null
        }
    }
}
