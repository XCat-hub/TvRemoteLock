package com.tvremotelock.tv.storage

import android.content.Context
import android.os.Build
import com.tvremotelock.tv.command.PinCrypto
import java.util.UUID
import java.util.concurrent.CopyOnWriteArrayList

/**
 * 存储文件 3：设备与中继（deviceId、设备名、外网开关、服务端地址、密钥、绑定状态、账号掩码、向导状态）。
 * deviceId 在首次启动时生成，与是否开启外网控制无关，见 docs/implementation.md 5.8。
 */
class DeviceRelayStore(context: Context) {
    fun interface ChangeListener {
        fun onConfigChanged()
    }

    private val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    private val lock = Any()
    private val listeners = CopyOnWriteArrayList<ChangeListener>()

    fun addChangeListener(listener: ChangeListener) {
        listeners.addIfAbsent(listener)
    }

    fun removeChangeListener(listener: ChangeListener) {
        listeners.remove(listener)
    }

    fun ensureDeviceId(): String = synchronized(lock) {
        val existing = prefs.getString(KEY_DEVICE_ID, null)
        if (!existing.isNullOrBlank()) return existing
        val created = UUID.randomUUID().toString()
        prefs.edit().putString(KEY_DEVICE_ID, created).apply()
        created
    }

    fun ensureDeviceSecret(): String = synchronized(lock) {
        val existing = prefs.getString(KEY_DEVICE_SECRET, null)
        if (!existing.isNullOrBlank()) return existing
        val created = PinCrypto.generateRandomHex(SECRET_BYTES)
        prefs.edit().putString(KEY_DEVICE_SECRET, created).apply()
        created
    }

    var deviceName: String
        get() = synchronized(lock) {
            val saved = prefs.getString(KEY_DEVICE_NAME, null)
            if (!saved.isNullOrBlank()) {
                saved
            } else {
                Build.MODEL?.takeIf { it.isNotBlank() } ?: DEFAULT_DEVICE_NAME
            }
        }
        set(value) {
            val trimmed = value.trim().ifBlank { DEFAULT_DEVICE_NAME }
            synchronized(lock) {
                prefs.edit().putString(KEY_DEVICE_NAME, trimmed).apply()
            }
            notifyListeners()
        }

    var relayEnabled: Boolean
        get() = synchronized(lock) { prefs.getBoolean(KEY_RELAY_ENABLED, false) }
        set(value) {
            synchronized(lock) {
                prefs.edit().putBoolean(KEY_RELAY_ENABLED, value).apply()
            }
            notifyListeners()
        }

    var serverUrl: String
        get() = synchronized(lock) {
            val saved = prefs.getString(KEY_SERVER_URL, null)?.trim()
            if (!saved.isNullOrBlank()) normalizeUrl(saved) else DEFAULT_SERVER_URL
        }
        set(value) {
            val normalized = normalizeUrl(value)
            synchronized(lock) {
                prefs.edit().putString(KEY_SERVER_URL, normalized).apply()
            }
            notifyListeners()
        }

    var isBound: Boolean
        get() = synchronized(lock) { prefs.getBoolean(KEY_IS_BOUND, false) }
        private set(value) {
            synchronized(lock) {
                prefs.edit().putBoolean(KEY_IS_BOUND, value).apply()
            }
        }

    var accountMask: String?
        get() = synchronized(lock) { prefs.getString(KEY_ACCOUNT_MASK, null) }
        private set(value) {
            synchronized(lock) {
                if (value.isNullOrBlank()) {
                    prefs.edit().remove(KEY_ACCOUNT_MASK).apply()
                } else {
                    prefs.edit().putString(KEY_ACCOUNT_MASK, value).apply()
                }
            }
        }

    fun updateBindingState(bound: Boolean, mask: String?) {
        synchronized(lock) {
            val editor = prefs.edit().putBoolean(KEY_IS_BOUND, bound)
            if (bound && !mask.isNullOrBlank()) {
                editor.putString(KEY_ACCOUNT_MASK, mask)
            } else {
                editor.remove(KEY_ACCOUNT_MASK)
            }
            editor.apply()
        }
        notifyListeners()
    }

    var setupCompleted: Boolean
        get() = synchronized(lock) { prefs.getBoolean(KEY_SETUP_COMPLETED, false) }
        set(value) {
            synchronized(lock) {
                prefs.edit().putBoolean(KEY_SETUP_COMPLETED, value).apply()
            }
        }

    private fun notifyListeners() {
        for (listener in listeners) {
            listener.onConfigChanged()
        }
    }

    companion object {
        private const val PREFS_NAME = "device_and_relay"
        private const val KEY_DEVICE_ID = "device_id"
        private const val KEY_DEVICE_NAME = "device_name"
        private const val KEY_RELAY_ENABLED = "relay_enabled"
        private const val KEY_SERVER_URL = "server_url"
        private const val KEY_DEVICE_SECRET = "device_secret"
        private const val KEY_IS_BOUND = "is_bound"
        private const val KEY_ACCOUNT_MASK = "account_mask"
        private const val KEY_SETUP_COMPLETED = "setup_completed"

        private const val SECRET_BYTES = 32
        const val DEFAULT_DEVICE_NAME = "Android TV"
        const val DEFAULT_SERVER_URL = "https://tvremotelock.example.com"

        fun normalizeUrl(raw: String): String {
            var trimmed = raw.trim()
            while (trimmed.endsWith("/")) {
                trimmed = trimmed.dropLast(1)
            }
            return trimmed.ifBlank { DEFAULT_SERVER_URL }
        }
    }
}
