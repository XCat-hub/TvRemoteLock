package com.tvremotelock.tv.core

import android.content.Context
import com.tvremotelock.tv.engine.LockEngine

/**
 * 计时器：每秒检查亮屏/屏保/锁定状态，按单调时钟间隔累加用量（单次上限 10 秒），
 * 每 30 秒及关键事件落盘。见 docs/implementation.md 5.3。
 */
class UsageTimer(
    @Suppress("unused") private val context: Context,
    @Suppress("unused") private val engine: LockEngine,
) {
    fun start() {
        // TODO(阶段 1): 注册亮屏/息屏/屏保广播并启动每秒调度
    }

    fun stop() {
        // TODO(阶段 1): 停止调度并立即落盘
    }
}
