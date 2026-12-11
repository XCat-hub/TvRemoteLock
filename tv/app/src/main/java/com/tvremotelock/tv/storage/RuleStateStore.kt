package com.tvremotelock.tv.storage

import android.content.Context
import com.google.gson.JsonArray
import com.google.gson.JsonNull
import com.google.gson.JsonObject
import com.google.gson.JsonParser
import com.tvremotelock.tv.command.TvJsonCodec
import com.tvremotelock.tv.engine.EngineSnapshot
import com.tvremotelock.tv.engine.HistoryEntry
import com.tvremotelock.tv.engine.LockEngine
import com.tvremotelock.tv.engine.Rules

/**
 * 存储文件 1：规则与状态（总开关、七天限额、手动锁定、当日日期/已用/加时、历史最多 90 天）。
 * 见 docs/implementation.md 5.8。
 */
class RuleStateStore(context: Context) {
    private val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    private val lock = Any()

    fun load(): EngineSnapshot? = synchronized(lock) {
        if (!prefs.contains(KEY_DATE) && !prefs.contains(KEY_ENABLED)) {
            return null
        }
        val enabled = prefs.getBoolean(KEY_ENABLED, true)
        val limits = decodeLimits(prefs.getString(KEY_DAILY_LIMITS, null))
        val manualLocked = prefs.getBoolean(KEY_MANUAL_LOCKED, false)
        val date = prefs.getString(KEY_DATE, "") ?: ""
        val usedSeconds = prefs.getInt(KEY_USED_SECONDS, 0).coerceAtLeast(0)
        val bonusSeconds = prefs.getInt(KEY_BONUS_SECONDS, 0).coerceAtLeast(0)
        val history = decodeHistory(prefs.getString(KEY_HISTORY_JSON, null))

        EngineSnapshot(
            rules = Rules(enabled = enabled, dailyLimitMinutes = limits),
            manualLocked = manualLocked,
            date = date,
            usedSeconds = usedSeconds,
            bonusSeconds = bonusSeconds,
            history = history,
        )
    }

    fun save(snapshot: EngineSnapshot) = synchronized(lock) {
        val limitsJson = encodeLimits(snapshot.rules.dailyLimitMinutes)
        val trimmedHistory = snapshot.history
            .sortedByDescending { it.date }
            .distinctBy { it.date }
            .take(LockEngine.MAX_HISTORY_DAYS)
        val historyJson = TvJsonCodec.gson.toJson(TvJsonCodec.encodeHistory(trimmedHistory))

        prefs.edit()
            .putBoolean(KEY_ENABLED, snapshot.rules.enabled)
            .putString(KEY_DAILY_LIMITS, limitsJson)
            .putBoolean(KEY_MANUAL_LOCKED, snapshot.manualLocked)
            .putString(KEY_DATE, snapshot.date)
            .putInt(KEY_USED_SECONDS, snapshot.usedSeconds.coerceAtLeast(0))
            .putInt(KEY_BONUS_SECONDS, snapshot.bonusSeconds.coerceAtLeast(0))
            .putString(KEY_HISTORY_JSON, historyJson)
            .apply()
    }

    private fun encodeLimits(limits: List<Int?>): String {
        val arr = JsonArray()
        for (i in 0 until 7) {
            val v = limits.getOrNull(i)
            if (v == null) arr.add(JsonNull.INSTANCE) else arr.add(v)
        }
        return TvJsonCodec.gson.toJson(arr)
    }

    private fun decodeLimits(raw: String?): List<Int?> {
        if (raw.isNullOrBlank()) return List(7) { null }
        return try {
            val arr = JsonParser.parseString(raw).asJsonArray
            if (arr.size() != 7) return List(7) { null }
            List(7) { i ->
                val el = arr.get(i)
                if (el == null || el.isJsonNull) null else el.asInt.coerceIn(0, 1440)
            }
        } catch (_: Exception) {
            List(7) { null }
        }
    }

    private fun decodeHistory(raw: String?): List<HistoryEntry> {
        if (raw.isNullOrBlank()) return emptyList()
        return try {
            val arr = JsonParser.parseString(raw).asJsonArray
            val list = ArrayList<HistoryEntry>(arr.size())
            for (el in arr) {
                if (!el.isJsonObject) continue
                val obj: JsonObject = el.asJsonObject
                val date = TvJsonCodec.exactStringOrNull(obj.get("date")) ?: continue
                val used = TvJsonCodec.exactIntOrNull(obj.get("usedSeconds")) ?: 0
                val limitEl = obj.get("limitMinutes")
                val limit = if (limitEl == null || limitEl.isJsonNull) null else TvJsonCodec.exactIntOrNull(limitEl)
                val bonus = TvJsonCodec.exactIntOrNull(obj.get("bonusSeconds")) ?: 0
                list.add(
                    HistoryEntry(
                        date = date,
                        usedSeconds = used.coerceAtLeast(0),
                        limitMinutes = limit,
                        bonusSeconds = bonus.coerceAtLeast(0),
                    ),
                )
            }
            list.sortedByDescending { it.date }
                .distinctBy { it.date }
                .take(LockEngine.MAX_HISTORY_DAYS)
        } catch (_: Exception) {
            emptyList()
        }
    }

    companion object {
        private const val PREFS_NAME = "rules_and_state"
        private const val KEY_ENABLED = "enabled"
        private const val KEY_DAILY_LIMITS = "daily_limits"
        private const val KEY_MANUAL_LOCKED = "manual_locked"
        private const val KEY_DATE = "current_date"
        private const val KEY_USED_SECONDS = "used_seconds"
        private const val KEY_BONUS_SECONDS = "bonus_seconds"
        private const val KEY_HISTORY_JSON = "history_json"
    }
}
