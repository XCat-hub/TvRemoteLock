package com.tvremotelock.tv.accessibility

import android.content.Context

/**
 * 锁屏遮罩（TYPE_ACCESSIBILITY_OVERLAY）：全屏不透明可获焦，显示锁定原因、今日已用与“家长解锁”入口。
 * 见 docs/implementation.md 5.4。
 */
class LockOverlay(@Suppress("unused") private val context: Context) {
    fun show() {
        // TODO(阶段 0/1): 通过 WindowManager 添加 TYPE_ACCESSIBILITY_OVERLAY 全屏视图
    }

    fun hide() {
        // TODO(阶段 0/1): 移除遮罩视图
    }

    fun isShowing(): Boolean = false
}
