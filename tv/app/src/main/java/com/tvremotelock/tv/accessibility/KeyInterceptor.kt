package com.tvremotelock.tv.accessibility

import android.view.KeyEvent

/**
 * 锁定期间的遥控器按键过滤规则，见 docs/implementation.md 5.4。
 * 方向键、确认键、返回键、数字键放行给遮罩；其余导航/媒体/音量键吃掉。
 */
class KeyInterceptor {
    fun shouldConsume(event: KeyEvent, isLocked: Boolean): Boolean {
        if (!isLocked) return false
        return when (event.keyCode) {
            KeyEvent.KEYCODE_DPAD_UP,
            KeyEvent.KEYCODE_DPAD_DOWN,
            KeyEvent.KEYCODE_DPAD_LEFT,
            KeyEvent.KEYCODE_DPAD_RIGHT,
            KeyEvent.KEYCODE_DPAD_CENTER,
            KeyEvent.KEYCODE_ENTER,
            KeyEvent.KEYCODE_BACK,
            in KeyEvent.KEYCODE_0..KeyEvent.KEYCODE_9 -> false
            KeyEvent.KEYCODE_POWER -> false
            else -> true
        }
    }
}
