package com.tvremotelock.tv.accessibility

import android.view.KeyEvent

/**
 * 锁定期间的遥控器按键过滤规则，见 docs/implementation.md 5.4。
 * 方向键、确认键、返回键、数字键放行给遮罩；电源键不拦截；
 * 主页、菜单、最近任务、搜索、语音、设置、信号源、频道、媒体键、音量键等其余按键吃掉。
 */
class KeyInterceptor {
    fun shouldConsume(event: KeyEvent, isLocked: Boolean): Boolean =
        shouldConsumeKeyCode(event.keyCode, isLocked)

    fun shouldConsumeKeyCode(keyCode: Int, isLocked: Boolean): Boolean {
        if (!isLocked) return false
        return when (keyCode) {
            KeyEvent.KEYCODE_DPAD_UP,
            KeyEvent.KEYCODE_DPAD_DOWN,
            KeyEvent.KEYCODE_DPAD_LEFT,
            KeyEvent.KEYCODE_DPAD_RIGHT,
            KeyEvent.KEYCODE_DPAD_CENTER,
            KeyEvent.KEYCODE_ENTER,
            KeyEvent.KEYCODE_NUMPAD_ENTER,
            KeyEvent.KEYCODE_BACK,
            KeyEvent.KEYCODE_DEL,
            in KeyEvent.KEYCODE_0..KeyEvent.KEYCODE_9,
            in KeyEvent.KEYCODE_NUMPAD_0..KeyEvent.KEYCODE_NUMPAD_9 -> false
            KeyEvent.KEYCODE_POWER -> false
            else -> true
        }
    }
}
