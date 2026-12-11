package com.tvremotelock.tv.storage

import android.content.Context
import com.google.gson.JsonArray
import com.google.gson.JsonObject
import com.google.gson.JsonParser
import com.tvremotelock.tv.command.AuthService
import com.tvremotelock.tv.command.PinCrypto
import com.tvremotelock.tv.command.PinVerifyResult
import com.tvremotelock.tv.command.TvJsonCodec
import java.nio.charset.StandardCharsets
import java.security.MessageDigest

/**
 * 存储文件 2：鉴权（PIN 加盐哈希、局域网令牌哈希列表、PIN 输错次数与锁定截止时间）。
 * 电视界面与局域网接口共用同一防暴力计数与锁定状态。
 * 见 docs/implementation.md 5.8、8.1。
 */
class AuthStore(
    context: Context,
    private val nowMs: () -> Long = { System.currentTimeMillis() },
) : AuthService {
    private val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    private val lock = Any()

    override fun hasPin(): Boolean = synchronized(lock) {
        !prefs.getString(KEY_PIN_HASH, null).isNullOrBlank()
    }

    /**
     * 首次设置向导初始化 PIN（仅在尚未设置 PIN 或重置时调用）。
     */
    fun setInitialPin(pin: String) {
        require(PinCrypto.isValidPinFormat(pin)) { "PIN must be 4 to 6 digits" }
        synchronized(lock) {
            val hash = PinCrypto.hashPin(pin)
            prefs.edit()
                .putString(KEY_PIN_HASH, hash)
                .putInt(KEY_FAILED_ATTEMPTS, 0)
                .putLong(KEY_LOCKED_UNTIL_MS, 0L)
                .remove(KEY_LAN_TOKENS)
                .apply()
        }
    }

    override fun getLockoutRemainingSeconds(): Int = synchronized(lock) {
        val now = nowMs()
        val lockedUntil = prefs.getLong(KEY_LOCKED_UNTIL_MS, 0L)
        if (lockedUntil <= now) return 0
        ((lockedUntil - now + 999L) / 1000L).toInt().coerceAtLeast(1)
    }

    override fun verifyPin(pin: String): PinVerifyResult = synchronized(lock) {
        verifyPinLocked(pin)
    }

    override fun verifyPinAndIssueToken(pin: String): Pair<PinVerifyResult, String?> = synchronized(lock) {
        val result = verifyPinLocked(pin)
        if (result !is PinVerifyResult.Success) {
            return result to null
        }
        val rawToken = PinCrypto.generateRandomHex(TOKEN_BYTES)
        val tokenHash = PinCrypto.sha256Hex(rawToken)
        val now = nowMs()
        val expiresAt = now + TOKEN_TTL_MS
        val tokens = loadValidTokensLocked(now).toMutableList()
        tokens.add(TokenRecord(hash = tokenHash, expiresAt = expiresAt))
        while (tokens.size > MAX_TOKENS) {
            tokens.removeAt(0)
        }
        saveTokensLocked(tokens)
        PinVerifyResult.Success to rawToken
    }

    override fun changePin(oldPin: String, newPin: String): PinVerifyResult {
        require(PinCrypto.isValidPinFormat(newPin)) { "New PIN must be 4 to 6 digits" }
        return synchronized(lock) {
            val verify = verifyPinLocked(oldPin)
            if (verify !is PinVerifyResult.Success) {
                return verify
            }
            val newHash = PinCrypto.hashPin(newPin)
            prefs.edit()
                .putString(KEY_PIN_HASH, newHash)
                .putInt(KEY_FAILED_ATTEMPTS, 0)
                .putLong(KEY_LOCKED_UNTIL_MS, 0L)
                .remove(KEY_LAN_TOKENS) // 修改 PIN 清空全部局域网令牌
                .apply()
            PinVerifyResult.Success
        }
    }

    override fun verifyToken(token: String): Boolean = synchronized(lock) {
        if (token.isBlank()) return false
        val now = nowMs()
        val tokens = loadValidTokensLocked(now)
        val candidateHash = PinCrypto.sha256Hex(token).toByteArray(StandardCharsets.UTF_8)
        var matched = false
        for (record in tokens) {
            val storedBytes = record.hash.toByteArray(StandardCharsets.UTF_8)
            if (MessageDigest.isEqual(storedBytes, candidateHash)) {
                matched = true
            }
        }
        matched
    }

    fun revokeAllTokens() = synchronized(lock) {
        prefs.edit().remove(KEY_LAN_TOKENS).apply()
    }

    private fun verifyPinLocked(pin: String): PinVerifyResult {
        val storedHash = prefs.getString(KEY_PIN_HASH, null)
        if (storedHash.isNullOrBlank()) {
            return PinVerifyResult.NotConfigured
        }
        val now = nowMs()
        val lockedUntil = prefs.getLong(KEY_LOCKED_UNTIL_MS, 0L)
        if (lockedUntil > now) {
            val retrySeconds = ((lockedUntil - now + 999L) / 1000L).toInt().coerceAtLeast(1)
            return PinVerifyResult.LockedOut(retrySeconds)
        }

        // 若上次锁定已过期，先清零失败计数
        var failed = if (lockedUntil > 0L) 0 else prefs.getInt(KEY_FAILED_ATTEMPTS, 0)
        if (PinCrypto.verifyPinHash(pin, storedHash)) {
            prefs.edit()
                .putInt(KEY_FAILED_ATTEMPTS, 0)
                .putLong(KEY_LOCKED_UNTIL_MS, 0L)
                .apply()
            return PinVerifyResult.Success
        }

        failed += 1
        return if (failed >= MAX_FAILED_ATTEMPTS) {
            val newLockedUntil = now + LOCKOUT_DURATION_MS
            prefs.edit()
                .putInt(KEY_FAILED_ATTEMPTS, failed)
                .putLong(KEY_LOCKED_UNTIL_MS, newLockedUntil)
                .apply()
            PinVerifyResult.LockedOut((LOCKOUT_DURATION_MS / 1000L).toInt())
        } else {
            prefs.edit()
                .putInt(KEY_FAILED_ATTEMPTS, failed)
                .putLong(KEY_LOCKED_UNTIL_MS, 0L)
                .apply()
            PinVerifyResult.InvalidPin(MAX_FAILED_ATTEMPTS - failed)
        }
    }

    private data class TokenRecord(
        val hash: String,
        val expiresAt: Long,
    )

    private fun loadValidTokensLocked(now: Long): List<TokenRecord> {
        val raw = prefs.getString(KEY_LAN_TOKENS, null) ?: return emptyList()
        return try {
            val arr = JsonParser.parseString(raw).asJsonArray
            val valid = ArrayList<TokenRecord>(arr.size())
            var pruned = false
            for (el in arr) {
                if (!el.isJsonObject) {
                    pruned = true
                    continue
                }
                val obj = el.asJsonObject
                val hash = TvJsonCodec.exactStringOrNull(obj.get("hash"))
                val exp = obj.get("expiresAt")?.asLong
                if (hash != null && exp != null && exp > now) {
                    valid.add(TokenRecord(hash, exp))
                } else {
                    pruned = true
                }
            }
            if (pruned) {
                saveTokensLocked(valid)
            }
            valid
        } catch (_: Exception) {
            emptyList()
        }
    }

    private fun saveTokensLocked(tokens: List<TokenRecord>) {
        val arr = JsonArray()
        for (record in tokens) {
            arr.add(
                JsonObject().apply {
                    addProperty("hash", record.hash)
                    addProperty("expiresAt", record.expiresAt)
                },
            )
        }
        prefs.edit().putString(KEY_LAN_TOKENS, TvJsonCodec.gson.toJson(arr)).apply()
    }

    companion object {
        private const val PREFS_NAME = "auth"
        private const val KEY_PIN_HASH = "pin_hash"
        private const val KEY_FAILED_ATTEMPTS = "failed_attempts"
        private const val KEY_LOCKED_UNTIL_MS = "locked_until_ms"
        private const val KEY_LAN_TOKENS = "lan_tokens"

        const val MAX_FAILED_ATTEMPTS = 5
        const val LOCKOUT_DURATION_MS = 5L * 60L * 1000L
        const val TOKEN_TTL_MS = 90L * 24L * 60L * 60L * 1000L
        private const val TOKEN_BYTES = 32
        private const val MAX_TOKENS = 50
    }
}
