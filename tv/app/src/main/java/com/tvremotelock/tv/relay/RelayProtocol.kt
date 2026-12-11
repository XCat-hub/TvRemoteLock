package com.tvremotelock.tv.relay

import com.google.gson.JsonElement
import com.google.gson.JsonNull
import com.google.gson.JsonObject
import com.google.gson.JsonParser
import com.tvremotelock.tv.command.TvJsonCodec
import com.tvremotelock.tv.engine.TvStatus

/**
 * 中继 WebSocket JSON 帧编解码（纯 Kotlin，不依赖 Android）。
 * 严格遵循 protocol/relay.md 与 protocol/examples/relay/ 示例文件。
 */
sealed class RelayInboundMessage {
    data class HelloOk(
        val bound: Boolean,
        val accountMask: String?,
        val serverTimeMs: Long,
    ) : RelayInboundMessage()

    data class HelloError(
        val reason: String,
    ) : RelayInboundMessage()

    data class Request(
        val id: String,
        val method: String,
        val path: String,
        val query: Map<String, String>,
        val bodyJson: String?,
    ) : RelayInboundMessage()

    data class BindCode(
        val code: String,
        val expiresAt: Long,
    ) : RelayInboundMessage()

    data class Bound(
        val accountMask: String,
    ) : RelayInboundMessage()

    data object Unbound : RelayInboundMessage()

    data class Unknown(val type: String) : RelayInboundMessage()
}

object RelayProtocol {
    fun encodeDeviceRegister(
        deviceId: String,
        secret: String,
        deviceName: String,
        appVersion: String,
    ): String {
        val obj = JsonObject().apply {
            addProperty("deviceId", deviceId)
            addProperty("secret", secret)
            addProperty("deviceName", deviceName)
            addProperty("appVersion", appVersion)
        }
        return TvJsonCodec.gson.toJson(obj)
    }

    fun encodeHello(
        deviceId: String,
        secret: String,
        appVersion: String,
        protocolVersion: Int,
        deviceName: String? = null,
    ): String {
        val obj = JsonObject().apply {
            addProperty("type", "hello")
            addProperty("deviceId", deviceId)
            addProperty("secret", secret)
            addProperty("appVersion", appVersion)
            addProperty("protocolVersion", protocolVersion)
            if (!deviceName.isNullOrBlank()) {
                addProperty("deviceName", deviceName)
            }
        }
        return TvJsonCodec.gson.toJson(obj)
    }

    fun encodeResponse(
        id: String,
        status: Int,
        bodyJson: String,
    ): String {
        val bodyElement: JsonElement = try {
            if (bodyJson.isBlank()) JsonObject() else JsonParser.parseString(bodyJson)
        } catch (_: Exception) {
            JsonObject()
        }
        val obj = JsonObject().apply {
            addProperty("type", "response")
            addProperty("id", id)
            addProperty("status", status)
            add("body", bodyElement)
        }
        return TvJsonCodec.gson.toJson(obj)
    }

    fun encodeStatus(status: TvStatus): String {
        val obj = JsonObject().apply {
            addProperty("type", "status")
            add("status", TvJsonCodec.encodeStatus(status))
        }
        return TvJsonCodec.gson.toJson(obj)
    }

    fun encodeGetBindCode(): String {
        val obj = JsonObject().apply {
            addProperty("type", "get_bind_code")
        }
        return TvJsonCodec.gson.toJson(obj)
    }

    fun decodeInbound(rawJson: String): RelayInboundMessage? {
        val obj = TvJsonCodec.parseJsonObject(rawJson) ?: return null
        val type = TvJsonCodec.exactStringOrNull(obj.get("type")) ?: return null
        return when (type) {
            "hello_ok" -> {
                val bound = TvJsonCodec.exactBooleanOrNull(obj.get("bound")) ?: false
                val maskEl = obj.get("accountMask")
                val accountMask = if (maskEl == null || maskEl.isJsonNull) {
                    null
                } else {
                    TvJsonCodec.exactStringOrNull(maskEl)
                }
                val serverTimeMs = obj.get("serverTimeMs")?.takeIf { it.isJsonPrimitive }?.asLong ?: 0L
                RelayInboundMessage.HelloOk(
                    bound = bound,
                    accountMask = accountMask,
                    serverTimeMs = serverTimeMs,
                )
            }

            "hello_error" -> {
                val reason = TvJsonCodec.exactStringOrNull(obj.get("reason")) ?: "unknown"
                RelayInboundMessage.HelloError(reason = reason)
            }

            "request" -> {
                val id = TvJsonCodec.exactStringOrNull(obj.get("id")) ?: return null
                val method = TvJsonCodec.exactStringOrNull(obj.get("method")) ?: return null
                val path = TvJsonCodec.exactStringOrNull(obj.get("path")) ?: return null
                val query = LinkedHashMap<String, String>()
                val queryEl = obj.get("query")
                if (queryEl != null && queryEl.isJsonObject) {
                    for ((k, v) in queryEl.asJsonObject.entrySet()) {
                        if (v != null && !v.isJsonNull) {
                            query[k] = if (v.isJsonPrimitive) v.asString else v.toString()
                        }
                    }
                }
                val bodyEl = obj.get("body")
                val bodyJson = if (bodyEl == null || bodyEl is JsonNull || bodyEl.isJsonNull) {
                    null
                } else {
                    TvJsonCodec.gson.toJson(bodyEl)
                }
                RelayInboundMessage.Request(
                    id = id,
                    method = method,
                    path = path,
                    query = query,
                    bodyJson = bodyJson,
                )
            }

            "bind_code" -> {
                val code = TvJsonCodec.exactStringOrNull(obj.get("code")) ?: return null
                val expiresAt = obj.get("expiresAt")?.takeIf { it.isJsonPrimitive }?.asLong ?: 0L
                RelayInboundMessage.BindCode(code = code, expiresAt = expiresAt)
            }

            "bound" -> {
                val mask = TvJsonCodec.exactStringOrNull(obj.get("accountMask")) ?: ""
                RelayInboundMessage.Bound(accountMask = mask)
            }

            "unbound" -> RelayInboundMessage.Unbound

            else -> RelayInboundMessage.Unknown(type)
        }
    }

    fun toWebSocketUrl(serverBaseUrl: String): String {
        val trimmed = serverBaseUrl.trim().trimEnd('/')
        val wsBase = when {
            trimmed.startsWith("https://", ignoreCase = true) -> "wss://" + trimmed.substring(8)
            trimmed.startsWith("http://", ignoreCase = true) -> "ws://" + trimmed.substring(7)
            trimmed.startsWith("wss://", ignoreCase = true) ||
                trimmed.startsWith("ws://", ignoreCase = true) -> trimmed
            else -> "wss://$trimmed"
        }
        return "$wsBase/ws/device"
    }
}
