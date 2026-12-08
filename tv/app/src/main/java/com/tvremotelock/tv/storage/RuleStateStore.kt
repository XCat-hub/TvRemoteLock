package com.tvremotelock.tv.storage

import android.content.Context

/**
 * 存储文件 1：规则与状态（总开关、七天限额、手动锁定、当日日期/已用/加时、历史最多 90 天）。
 * 见 docs/implementation.md 5.8。
 */
class RuleStateStore(context: Context) {
    @Suppress("unused")
    private val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    // TODO(阶段 1): 读写 Rules、当日状态、历史 JSON

    companion object {
        private const val PREFS_NAME = "rules_and_state"
    }
}
