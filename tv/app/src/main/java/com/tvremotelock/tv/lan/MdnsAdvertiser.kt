package com.tvremotelock.tv.lan

import android.content.Context

/**
 * 局域网 mDNS 服务广播（_tvremotelock._tcp），附带 deviceId、设备名、协议版本。
 * 见 docs/implementation.md 4.3、5.6。
 */
class MdnsAdvertiser(@Suppress("unused") private val context: Context) {
    fun register(
        @Suppress("unused") port: Int,
        @Suppress("unused") deviceId: String,
        @Suppress("unused") deviceName: String,
    ) {
        // TODO(阶段 1): 使用 NsdManager 注册 _tvremotelock._tcp，并在网络变化时重新注册
    }

    fun unregister() {
        // TODO(阶段 1): 注销 mDNS 服务
    }

    companion object {
        const val SERVICE_TYPE = "_tvremotelock._tcp."
        const val PROTOCOL_VERSION = 1
    }
}
