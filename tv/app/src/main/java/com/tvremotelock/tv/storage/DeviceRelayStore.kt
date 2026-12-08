package com.tvremotelock.tv.storage

import android.content.Context
import android.os.Build
import java.util.UUID

/**
 * 存储文件 3：设备与中继（deviceId、设备名、外网开关、服务端地址、密钥、绑定状态、账号掩码）。
 * deviceId 在首次启动时生成，与是否开启外网控制无关，见 docs/implementation.md 5.8。
 */
class DeviceRelayStore(context: Context) {
    private val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    fun ensureDeviceId(): String {
        val existing = prefs.getString(KEY_DEVICE_ID, null)
        if (!existing.isNullOrBlank()) return existing
        val created = UUID.randomUUID().toString()
        prefs.edit().putString(KEY_DEVICE_ID, created).apply()
        return created
    }

    var deviceName: String
        get() = prefs.getString(KEY_DEVICE_NAME, null) ?: Build.MODEL
        set(value) = prefs.edit().putString(KEY_DEVICE_NAME, value).apply()

    var relayEnabled: Boolean
        get() = prefs.getBoolean(KEY_RELAY_ENABLED, false)
        set(value) = prefs.edit().putBoolean(KEY_RELAY_ENABLED, value).apply()

    // TODO(阶段 2): 服务端地址、密钥、绑定状态、账号掩码

    companion object {
        private const val PREFS_NAME = "device_and_relay"
        private const val KEY_DEVICE_ID = "device_id"
        private const val KEY_DEVICE_NAME = "device_name"
        private const val KEY_RELAY_ENABLED = "relay_enabled"
    }
}
