package com.tvremotelock.tv.engine

// 电视接口数据结构，见 docs/implementation.md 4.5 与 protocol/tv-api.md

enum class LockState(val wireName: String) {
    UNLOCKED("unlocked"),
    WARNING("warning"),
    LOCKED("locked"),
}

enum class LockReason(val wireName: String) {
    QUOTA("quota"),
    MANUAL("manual"),
}

data class ProtectionStatus(
    val accessibility: Boolean = false,
    val selfHeal: Boolean = false,
)

/**
 * 规则：dailyLimitMinutes 长度为 7，下标 0..6 对应周一到周日。
 * null 表示不限制，0 表示禁止观看，1..1440 为当日限额分钟数。
 */
data class Rules(
    val enabled: Boolean = true,
    val dailyLimitMinutes: List<Int?> = List(7) { null },
)

data class TvStatus(
    val date: String,
    val enabled: Boolean,
    val limitMinutes: Int?,
    val usedSeconds: Int,
    val bonusSeconds: Int,
    val remainingSeconds: Int?,
    val state: LockState,
    val lockReason: LockReason?,
    val protection: ProtectionStatus,
    val deviceName: String,
    val deviceTimeMs: Long,
)

data class HistoryEntry(
    val date: String,
    val usedSeconds: Int,
    val limitMinutes: Int?,
    val bonusSeconds: Int,
)
