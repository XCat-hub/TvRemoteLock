package com.tvremotelock.tv.storage

import android.content.Context

/**
 * 存储文件 2：鉴权（PIN 加盐哈希、局域网令牌哈希列表、PIN 输错次数与锁定截止时间）。
 * 见 docs/implementation.md 5.8、8.1。
 */
class AuthStore(context: Context) {
    private val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    fun hasPin(): Boolean = prefs.contains(KEY_PIN_HASH)

    // TODO(阶段 1): PIN 校验与锁定计数、令牌签发/校验/作废

    companion object {
        private const val PREFS_NAME = "auth"
        private const val KEY_PIN_HASH = "pin_hash"
    }
}
