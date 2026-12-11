package com.tvremotelock.tv.command

import com.tvremotelock.tv.engine.ProtectionStatus
import java.nio.charset.StandardCharsets
import java.security.MessageDigest
import java.security.NoSuchAlgorithmException
import java.security.SecureRandom
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.PBEKeySpec

sealed class PinVerifyResult {
    data object Success : PinVerifyResult()
    data class InvalidPin(val remainingAttempts: Int) : PinVerifyResult()
    data class LockedOut(val retryAfterSeconds: Int) : PinVerifyResult()
    data object NotConfigured : PinVerifyResult()
}

interface AuthService {
    fun hasPin(): Boolean
    fun verifyPin(pin: String): PinVerifyResult
    fun verifyPinAndIssueToken(pin: String): Pair<PinVerifyResult, String?>
    fun changePin(oldPin: String, newPin: String): PinVerifyResult
    fun verifyToken(token: String): Boolean
    fun getLockoutRemainingSeconds(): Int
}

interface DeviceInfoProvider {
    fun deviceId(): String
    fun deviceName(): String
    fun appVersion(): String
    fun protectionStatus(): ProtectionStatus
}

object PinCrypto {
    private const val ALG_PBKDF2 = "pbkdf2_sha256"
    private const val ALG_SHA256_ITER = "sha256_iter"
    private const val SALT_BYTES = 16
    private const val TOKEN_BYTES = 32
    private const val ITERATIONS = 10_000
    private const val KEY_LENGTH_BITS = 256
    private val PIN_REGEX = Regex("^\\d{4,6}$")
    private val secureRandom = SecureRandom()

    fun isValidPinFormat(pin: String): Boolean = PIN_REGEX.matches(pin)

    fun hashPin(pin: String): String {
        val salt = ByteArray(SALT_BYTES)
        secureRandom.nextBytes(salt)
        return try {
            val hash = pbkdf2(pin, salt, ITERATIONS)
            "$ALG_PBKDF2$$ITERATIONS$${toHex(salt)}$${toHex(hash)}"
        } catch (_: NoSuchAlgorithmException) {
            val hash = sha256Iterated(pin, salt, ITERATIONS)
            "$ALG_SHA256_ITER$$ITERATIONS$${toHex(salt)}$${toHex(hash)}"
        }
    }

    fun verifyPinHash(pin: String, stored: String): Boolean {
        val parts = stored.split("$")
        if (parts.size != 4) return false
        val alg = parts[0]
        val iterations = parts[1].toIntOrNull() ?: return false
        if (iterations <= 0) return false
        val salt = fromHex(parts[2]) ?: return false
        val expected = fromHex(parts[3]) ?: return false

        val actual = when (alg) {
            ALG_PBKDF2 -> try {
                pbkdf2(pin, salt, iterations)
            } catch (_: NoSuchAlgorithmException) {
                return false
            }
            ALG_SHA256_ITER -> sha256Iterated(pin, salt, iterations)
            else -> return false
        }
        return MessageDigest.isEqual(expected, actual)
    }

    fun generateRandomHex(numBytes: Int = TOKEN_BYTES): String {
        val bytes = ByteArray(numBytes)
        secureRandom.nextBytes(bytes)
        return toHex(bytes)
    }

    fun sha256Hex(value: String): String {
        val digest = MessageDigest.getInstance("SHA-256")
        return toHex(digest.digest(value.toByteArray(StandardCharsets.UTF_8)))
    }

    private fun pbkdf2(pin: String, salt: ByteArray, iterations: Int): ByteArray {
        val spec = PBEKeySpec(pin.toCharArray(), salt, iterations, KEY_LENGTH_BITS)
        return try {
            val skf = SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256")
            skf.generateSecret(spec).encoded
        } finally {
            spec.clearPassword()
        }
    }

    private fun sha256Iterated(pin: String, salt: ByteArray, iterations: Int): ByteArray {
        val digest = MessageDigest.getInstance("SHA-256")
        digest.update(salt)
        var current = digest.digest(pin.toByteArray(StandardCharsets.UTF_8))
        repeat(iterations - 1) {
            digest.reset()
            digest.update(salt)
            current = digest.digest(current)
        }
        return current
    }

    fun toHex(bytes: ByteArray): String {
        val sb = StringBuilder(bytes.size * 2)
        for (b in bytes) {
            val v = b.toInt() and 0xFF
            sb.append(HEX_CHARS[v ushr 4])
            sb.append(HEX_CHARS[v and 0x0F])
        }
        return sb.toString()
    }

    fun fromHex(hex: String): ByteArray? {
        if (hex.length % 2 != 0) return null
        val out = ByteArray(hex.length / 2)
        for (i in out.indices) {
            val hi = hexDigit(hex[i * 2])
            val lo = hexDigit(hex[i * 2 + 1])
            if (hi < 0 || lo < 0) return null
            out[i] = ((hi shl 4) or lo).toByte()
        }
        return out
    }

    private fun hexDigit(c: Char): Int = when (c) {
        in '0'..'9' -> c - '0'
        in 'a'..'f' -> c - 'a' + 10
        in 'A'..'F' -> c - 'A' + 10
        else -> -1
    }

    private val HEX_CHARS = "0123456789abcdef".toCharArray()
}
