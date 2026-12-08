package com.tvremotelock.tv.ui

import android.content.Context

/**
 * 遥控器数字键 / 方向键可操作的 4~6 位 PIN 输入弹窗（首页进入管理、锁屏解锁共用）。
 * 见 docs/implementation.md 5.4、5.9。
 */
class PinInputDialog(@Suppress("unused") private val context: Context) {
    fun show(@Suppress("unused") onSubmit: (pin: String) -> Unit) {
        // TODO(阶段 1): 构建数字键盘界面并回调输入的 PIN
    }
}
