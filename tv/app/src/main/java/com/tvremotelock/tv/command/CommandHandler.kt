package com.tvremotelock.tv.command

import com.google.gson.JsonObject
import com.tvremotelock.tv.engine.LockEngine
import com.tvremotelock.tv.engine.Rules

data class CommandRequest(
    val method: String,
    val path: String,
    val query: Map<String, String> = emptyMap(),
    val body: String? = null,
    val fromRelay: Boolean = false,
)

data class CommandResponse(
    val status: Int,
    val bodyJson: String,
)

/**
 * 指令处理层：实现 docs/implementation.md 4.4 与 protocol/tv-api.md 的全部 10 个接口，
 * 输入输出与传输方式无关。局域网接口服务和中继客户端都把请求交给这里。不依赖 Android。
 */
class CommandHandler(
    private val engine: LockEngine,
    private val authService: AuthService,
    private val deviceInfo: DeviceInfoProvider,
    private val onStatusMutated: (() -> Unit)? = null,
) {
    fun handle(request: CommandRequest): CommandResponse {
        val method = request.method.uppercase()
        val path = request.path.ifEmpty { "/" }
        val key = "$method $path"
        return when (key) {
            "GET /info" -> handleInfo()
            "POST /auth/login" -> handleAuthLogin(request)
            "POST /auth/pin" -> handleAuthPin(request)
            "GET /status" -> handleStatus()
            "GET /rules" -> handleGetRules()
            "PUT /rules" -> handlePutRules(request)
            "POST /bonus" -> handleBonus(request)
            "POST /lock" -> handleLock()
            "POST /unlock" -> handleUnlock()
            "GET /history" -> handleHistory(request)
            else -> errorResponse(404, "not_found", "Unknown path: $key")
        }
    }

    private fun handleInfo(): CommandResponse {
        val json = TvJsonCodec.encodeInfo(
            deviceId = deviceInfo.deviceId(),
            deviceName = deviceInfo.deviceName(),
            appVersion = deviceInfo.appVersion(),
            protocolVersion = PROTOCOL_VERSION,
        )
        return okJson(json)
    }

    private fun handleAuthLogin(request: CommandRequest): CommandResponse {
        if (request.fromRelay) {
            return errorResponse(400, "invalid_argument", "Login is only available on LAN")
        }
        val body = TvJsonCodec.parseJsonObject(request.body)
            ?: return errorResponse(400, "invalid_argument", "Request body must be a JSON object")
        val pin = TvJsonCodec.exactStringOrNull(body.get("pin"))
            ?: return errorResponse(400, "invalid_argument", "Missing or invalid pin")
        if (!PinCrypto.isValidPinFormat(pin)) {
            return errorResponse(400, "invalid_argument", "PIN must be 4 to 6 digits")
        }

        val (result, token) = authService.verifyPinAndIssueToken(pin)
        return when (result) {
            is PinVerifyResult.Success -> {
                val obj = JsonObject().apply { addProperty("token", token!!) }
                okJson(obj)
            }
            is PinVerifyResult.LockedOut -> errorResponse(
                status = 429,
                error = "pin_locked",
                message = "Too many failed PIN attempts",
                retryAfterSeconds = result.retryAfterSeconds,
            )
            is PinVerifyResult.InvalidPin,
            is PinVerifyResult.NotConfigured,
            -> errorResponse(401, "unauthorized", "Invalid PIN")
        }
    }

    private fun handleAuthPin(request: CommandRequest): CommandResponse {
        val body = TvJsonCodec.parseJsonObject(request.body)
            ?: return errorResponse(400, "invalid_argument", "Request body must be a JSON object")
        val oldPin = TvJsonCodec.exactStringOrNull(body.get("oldPin"))
            ?: return errorResponse(400, "invalid_argument", "Missing or invalid oldPin")
        val newPin = TvJsonCodec.exactStringOrNull(body.get("newPin"))
            ?: return errorResponse(400, "invalid_argument", "Missing or invalid newPin")
        if (!PinCrypto.isValidPinFormat(oldPin) || !PinCrypto.isValidPinFormat(newPin)) {
            return errorResponse(400, "invalid_argument", "PIN must be 4 to 6 digits")
        }

        return when (val result = authService.changePin(oldPin, newPin)) {
            is PinVerifyResult.Success -> {
                val obj = JsonObject().apply { addProperty("ok", true) }
                okJson(obj)
            }
            is PinVerifyResult.LockedOut -> errorResponse(
                status = 429,
                error = "pin_locked",
                message = "Too many failed PIN attempts",
                retryAfterSeconds = result.retryAfterSeconds,
            )
            is PinVerifyResult.InvalidPin,
            is PinVerifyResult.NotConfigured,
            -> errorResponse(401, "unauthorized", "Invalid old PIN")
        }
    }

    private fun handleStatus(): CommandResponse {
        val status = engine.buildStatus(
            deviceName = deviceInfo.deviceName(),
            protection = deviceInfo.protectionStatus(),
        )
        return okJson(TvJsonCodec.encodeStatus(status))
    }

    private fun handleGetRules(): CommandResponse {
        return okJson(TvJsonCodec.encodeRules(engine.rules))
    }

    private fun handlePutRules(request: CommandRequest): CommandResponse {
        val body = TvJsonCodec.parseJsonObject(request.body)
            ?: return errorResponse(400, "invalid_argument", "Request body must be a JSON object")
        val enabled = TvJsonCodec.exactBooleanOrNull(body.get("enabled"))
            ?: return errorResponse(400, "invalid_argument", "enabled must be a boolean")
        val limitsElement = body.get("dailyLimitMinutes")
        if (limitsElement == null || !limitsElement.isJsonArray) {
            return errorResponse(400, "invalid_argument", "dailyLimitMinutes must be an array of 7 items")
        }
        val arr = limitsElement.asJsonArray
        if (arr.size() != 7) {
            return errorResponse(400, "invalid_argument", "dailyLimitMinutes must have length 7")
        }
        val parsed = ArrayList<Int?>(7)
        for (i in 0 until 7) {
            val item = arr.get(i)
            if (item == null || item.isJsonNull) {
                parsed.add(null)
            } else {
                val minutes = TvJsonCodec.exactIntOrNull(item)
                if (minutes == null || minutes !in 0..MAX_DAILY_LIMIT_MINUTES) {
                    return errorResponse(
                        400,
                        "invalid_argument",
                        "dailyLimitMinutes[$i] must be null or integer in 0..1440",
                    )
                }
                parsed.add(minutes)
            }
        }

        engine.updateRules(Rules(enabled = enabled, dailyLimitMinutes = parsed))
        onStatusMutated?.invoke()
        return handleStatus()
    }

    private fun handleBonus(request: CommandRequest): CommandResponse {
        val body = TvJsonCodec.parseJsonObject(request.body)
            ?: return errorResponse(400, "invalid_argument", "Request body must be a JSON object")
        val minutes = TvJsonCodec.exactIntOrNull(body.get("minutes"))
        if (minutes == null || minutes !in MIN_BONUS_MINUTES..MAX_BONUS_MINUTES) {
            return errorResponse(400, "invalid_argument", "minutes must be an integer in 1..180")
        }

        engine.addBonusMinutes(minutes)
        onStatusMutated?.invoke()
        return handleStatus()
    }

    private fun handleLock(): CommandResponse {
        engine.setManualLock(true)
        onStatusMutated?.invoke()
        return handleStatus()
    }

    private fun handleUnlock(): CommandResponse {
        engine.setManualLock(false)
        onStatusMutated?.invoke()
        return handleStatus()
    }

    private fun handleHistory(request: CommandRequest): CommandResponse {
        val rawDays = request.query["days"]
        val days = if (rawDays.isNullOrBlank()) {
            DEFAULT_HISTORY_DAYS
        } else {
            val parsed = rawDays.toIntOrNull()
            if (parsed == null || parsed !in 1..LockEngine.MAX_HISTORY_DAYS) {
                return errorResponse(400, "invalid_argument", "days must be an integer in 1..90")
            }
            parsed
        }
        val history = engine.getHistory(days)
        return CommandResponse(200, TvJsonCodec.gson.toJson(TvJsonCodec.encodeHistory(history)))
    }

    private fun okJson(obj: JsonObject): CommandResponse =
        CommandResponse(200, TvJsonCodec.gson.toJson(obj))

    private fun errorResponse(
        status: Int,
        error: String,
        message: String,
        retryAfterSeconds: Int? = null,
    ): CommandResponse = CommandResponse(
        status = status,
        bodyJson = TvJsonCodec.encodeError(error, message, retryAfterSeconds),
    )

    companion object {
        const val PROTOCOL_VERSION = 1
        const val MAX_DAILY_LIMIT_MINUTES = 1440
        const val MIN_BONUS_MINUTES = 1
        const val MAX_BONUS_MINUTES = 180
        const val DEFAULT_HISTORY_DAYS = 30
    }
}
