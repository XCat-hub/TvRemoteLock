package com.tvremotelock.tv.command

import com.google.gson.Gson
import com.google.gson.GsonBuilder
import com.google.gson.JsonArray
import com.google.gson.JsonElement
import com.google.gson.JsonNull
import com.google.gson.JsonObject
import com.google.gson.JsonParser
import com.tvremotelock.tv.engine.HistoryEntry
import com.tvremotelock.tv.engine.Rules
import com.tvremotelock.tv.engine.TvStatus

/**
 * 电视接口 JSON 编解码工具（纯 Kotlin + Gson，保证与 protocol/examples/tv/ 示例文件字段完全一致）。
 */
object TvJsonCodec {
    val gson: Gson = GsonBuilder().serializeNulls().create()

    fun encodeInfo(
        deviceId: String,
        deviceName: String,
        appVersion: String,
        protocolVersion: Int,
    ): JsonObject = JsonObject().apply {
        addProperty("deviceId", deviceId)
        addProperty("deviceName", deviceName)
        addProperty("appVersion", appVersion)
        addProperty("protocolVersion", protocolVersion)
    }

    fun encodeStatus(status: TvStatus): JsonObject = JsonObject().apply {
        addProperty("date", status.date)
        addProperty("enabled", status.enabled)
        if (status.limitMinutes == null) {
            add("limitMinutes", JsonNull.INSTANCE)
        } else {
            addProperty("limitMinutes", status.limitMinutes)
        }
        addProperty("usedSeconds", status.usedSeconds)
        addProperty("bonusSeconds", status.bonusSeconds)
        if (status.remainingSeconds == null) {
            add("remainingSeconds", JsonNull.INSTANCE)
        } else {
            addProperty("remainingSeconds", status.remainingSeconds)
        }
        addProperty("state", status.state.wireName)
        if (status.lockReason == null) {
            add("lockReason", JsonNull.INSTANCE)
        } else {
            addProperty("lockReason", status.lockReason.wireName)
        }
        add(
            "protection",
            JsonObject().apply {
                addProperty("accessibility", status.protection.accessibility)
                addProperty("selfHeal", status.protection.selfHeal)
            },
        )
        addProperty("deviceName", status.deviceName)
        addProperty("deviceTimeMs", status.deviceTimeMs)
    }

    fun encodeRules(rules: Rules): JsonObject = JsonObject().apply {
        addProperty("enabled", rules.enabled)
        val arr = JsonArray()
        for (limit in rules.dailyLimitMinutes) {
            if (limit == null) arr.add(JsonNull.INSTANCE) else arr.add(limit)
        }
        add("dailyLimitMinutes", arr)
    }

    fun encodeHistory(entries: List<HistoryEntry>): JsonArray = JsonArray().apply {
        for (entry in entries) {
            add(
                JsonObject().apply {
                    addProperty("date", entry.date)
                    addProperty("usedSeconds", entry.usedSeconds)
                    if (entry.limitMinutes == null) {
                        add("limitMinutes", JsonNull.INSTANCE)
                    } else {
                        addProperty("limitMinutes", entry.limitMinutes)
                    }
                    addProperty("bonusSeconds", entry.bonusSeconds)
                },
            )
        }
    }

    fun encodeError(
        error: String,
        message: String,
        retryAfterSeconds: Int? = null,
    ): String {
        val obj = JsonObject().apply {
            addProperty("error", error)
            addProperty("message", message)
            if (retryAfterSeconds != null) {
                addProperty("retryAfterSeconds", retryAfterSeconds)
            }
        }
        return gson.toJson(obj)
    }

    fun parseJsonObject(raw: String?): JsonObject? {
        if (raw.isNullOrBlank()) return null
        return try {
            val element = JsonParser.parseString(raw)
            if (element.isJsonObject) element.asJsonObject else null
        } catch (_: Exception) {
            null
        }
    }

    fun exactIntOrNull(element: JsonElement?): Int? {
        if (element == null || !element.isJsonPrimitive) return null
        val prim = element.asJsonPrimitive
        if (!prim.isNumber) return null
        return try {
            val bd = prim.asBigDecimal
            if (bd.stripTrailingZeros().scale() > 0) return null
            bd.intValueExact()
        } catch (_: Exception) {
            null
        }
    }

    fun exactBooleanOrNull(element: JsonElement?): Boolean? {
        if (element == null || !element.isJsonPrimitive) return null
        val prim = element.asJsonPrimitive
        return if (prim.isBoolean) prim.asBoolean else null
    }

    fun exactStringOrNull(element: JsonElement?): String? {
        if (element == null || !element.isJsonPrimitive) return null
        val prim = element.asJsonPrimitive
        return if (prim.isString) prim.asString else null
    }
}
