package com.tvremotelock.tv.accessibility

import android.content.Context

/**
 * 到时提醒：屏幕右上角不可获焦的小窗，剩 5 分钟和 1 分钟时各显示 10 秒。
 * 见 docs/implementation.md 5.4。
 */
class WarningToast(@Suppress("unused") private val context: Context) {
    fun show(@Suppress("unused") minutesLeft: Int) {
        // TODO(阶段 1): 显示右上角提醒小窗并在 10 秒后自动移除
    }

    fun hide() {
        // TODO(阶段 1): 移除提醒小窗
    }
}
