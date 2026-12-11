package com.tvremotelock.tv.engine

import java.util.Calendar
import java.util.Locale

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

/**
 * 持久化快照，用于 RuleStateStore 读写完整引擎状态。
 */
data class EngineSnapshot(
    val rules: Rules = Rules(),
    val manualLocked: Boolean = false,
    val date: String = "",
    val usedSeconds: Int = 0,
    val bonusSeconds: Int = 0,
    val history: List<HistoryEntry> = emptyList(),
)

/**
 * 可注入时钟，使 LockEngine 在纯 JVM 单元测试中可精确控制日期与时间。
 */
interface EngineClock {
    fun currentTimeMs(): Long
    fun todayDate(): String
    fun dayOfWeekIndex(): Int
}

object SystemEngineClock : EngineClock {
    override fun currentTimeMs(): Long = System.currentTimeMillis()

    override fun todayDate(): String {
        val cal = Calendar.getInstance()
        return formatDate(
            cal.get(Calendar.YEAR),
            cal.get(Calendar.MONTH) + 1,
            cal.get(Calendar.DAY_OF_MONTH),
        )
    }

    override fun dayOfWeekIndex(): Int {
        val cal = Calendar.getInstance()
        return calendarDayToMondayZero(cal.get(Calendar.DAY_OF_WEEK))
    }

    fun formatDate(year: Int, monthOneBased: Int, dayOfMonth: Int): String =
        String.format(Locale.US, "%04d-%02d-%02d", year, monthOneBased, dayOfMonth)

    /**
     * Calendar.MONDAY(2)..SUNDAY(1) -> 0..6 (周一到周日)
     */
    fun calendarDayToMondayZero(calendarDayOfWeek: Int): Int =
        (calendarDayOfWeek + 5) % 7

    /**
     * 将 YYYY-MM-DD 解析为周一=0..周日=6 的下标；解析失败返回 0。
     */
    fun dayOfWeekIndexForDate(date: String): Int {
        val parts = date.split("-")
        if (parts.size != 3) return 0
        val year = parts[0].toIntOrNull() ?: return 0
        val month = parts[1].toIntOrNull() ?: return 0
        val day = parts[2].toIntOrNull() ?: return 0
        val cal = Calendar.getInstance().apply {
            clear()
            set(year, month - 1, day)
        }
        return calendarDayToMondayZero(cal.get(Calendar.DAY_OF_WEEK))
    }
}
