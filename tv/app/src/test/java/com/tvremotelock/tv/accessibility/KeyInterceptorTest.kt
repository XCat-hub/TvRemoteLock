package com.tvremotelock.tv.accessibility

import android.view.KeyEvent
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class KeyInterceptorTest {
    private val interceptor = KeyInterceptor()

    @Test
    fun unlockedAllowsEveryKey() {
        val keys = listOf(
            KeyEvent.KEYCODE_HOME,
            KeyEvent.KEYCODE_MENU,
            KeyEvent.KEYCODE_APP_SWITCH,
            KeyEvent.KEYCODE_VOLUME_UP,
            KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE,
            KeyEvent.KEYCODE_DPAD_CENTER,
            KeyEvent.KEYCODE_POWER,
        )
        for (keyCode in keys) {
            assertFalse("Key $keyCode should not be consumed when unlocked", interceptor.shouldConsumeKeyCode(keyCode, isLocked = false))
        }
    }

    @Test
    fun lockedAllowsOverlayNavigationDigitsAndPower() {
        val allowed = listOf(
            KeyEvent.KEYCODE_DPAD_UP,
            KeyEvent.KEYCODE_DPAD_DOWN,
            KeyEvent.KEYCODE_DPAD_LEFT,
            KeyEvent.KEYCODE_DPAD_RIGHT,
            KeyEvent.KEYCODE_DPAD_CENTER,
            KeyEvent.KEYCODE_ENTER,
            KeyEvent.KEYCODE_NUMPAD_ENTER,
            KeyEvent.KEYCODE_BACK,
            KeyEvent.KEYCODE_DEL,
            KeyEvent.KEYCODE_POWER,
        ) + (KeyEvent.KEYCODE_0..KeyEvent.KEYCODE_9).toList() +
            (KeyEvent.KEYCODE_NUMPAD_0..KeyEvent.KEYCODE_NUMPAD_9).toList()

        for (keyCode in allowed) {
            assertFalse("Key $keyCode should be allowed when locked", interceptor.shouldConsumeKeyCode(keyCode, isLocked = true))
        }
    }

    @Test
    fun lockedConsumesNavigationMediaVolumeAndSystemKeys() {
        val blocked = listOf(
            KeyEvent.KEYCODE_HOME,
            KeyEvent.KEYCODE_MENU,
            KeyEvent.KEYCODE_APP_SWITCH,
            KeyEvent.KEYCODE_SEARCH,
            KeyEvent.KEYCODE_ASSIST,
            KeyEvent.KEYCODE_VOICE_ASSIST,
            KeyEvent.KEYCODE_SETTINGS,
            KeyEvent.KEYCODE_TV_INPUT,
            KeyEvent.KEYCODE_CHANNEL_UP,
            KeyEvent.KEYCODE_CHANNEL_DOWN,
            KeyEvent.KEYCODE_MEDIA_PLAY,
            KeyEvent.KEYCODE_MEDIA_PAUSE,
            KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE,
            KeyEvent.KEYCODE_VOLUME_UP,
            KeyEvent.KEYCODE_VOLUME_DOWN,
            KeyEvent.KEYCODE_VOLUME_MUTE,
        )
        for (keyCode in blocked) {
            assertTrue("Key $keyCode should be consumed when locked", interceptor.shouldConsumeKeyCode(keyCode, isLocked = true))
        }
    }
}
