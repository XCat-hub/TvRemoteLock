package com.tvremotelock.tv.lan

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.util.Log
import com.tvremotelock.tv.command.CommandHandler
import java.net.Inet4Address
import java.net.NetworkInterface

/**
 * 局域网 mDNS 服务广播（_tvremotelock._tcp），附带 deviceId、设备名、协议版本。
 * 同时提供获取本机局域网 IPv4 地址的工具方法。
 * 见 docs/implementation.md 4.3、5.6。
 */
class MdnsAdvertiser(context: Context) {
    private val nsdManager: NsdManager? =
        context.applicationContext.getSystemService(Context.NSD_SERVICE) as? NsdManager
    private val lock = Any()
    private var activeListener: NsdManager.RegistrationListener? = null
    private var lastPort: Int = -1
    private var lastDeviceId: String = ""
    private var lastDeviceName: String = ""

    fun register(
        port: Int,
        deviceId: String,
        deviceName: String,
    ) {
        synchronized(lock) {
            unregisterLocked()
            val manager = nsdManager ?: return
            lastPort = port
            lastDeviceId = deviceId
            lastDeviceName = deviceName

            val serviceInfo = NsdServiceInfo().apply {
                serviceName = "TvRemoteLock-${deviceId.take(8)}"
                serviceType = SERVICE_TYPE
                setPort(port)
                setAttribute("deviceId", deviceId)
                setAttribute("deviceName", deviceName.take(64))
                setAttribute("protocolVersion", PROTOCOL_VERSION.toString())
            }

            val listener = object : NsdManager.RegistrationListener {
                override fun onServiceRegistered(info: NsdServiceInfo) {
                    Log.i(TAG, "mDNS registered: ${info.serviceName} on port $port")
                }

                override fun onRegistrationFailed(info: NsdServiceInfo, errorCode: Int) {
                    Log.w(TAG, "mDNS registration failed: code=$errorCode")
                }

                override fun onServiceUnregistered(info: NsdServiceInfo) {
                    Log.i(TAG, "mDNS unregistered: ${info.serviceName}")
                }

                override fun onUnregistrationFailed(info: NsdServiceInfo, errorCode: Int) {
                    Log.w(TAG, "mDNS unregistration failed: code=$errorCode")
                }
            }

            try {
                manager.registerService(serviceInfo, NsdManager.PROTOCOL_DNS_SD, listener)
                activeListener = listener
            } catch (e: Exception) {
                Log.w(TAG, "Failed to register mDNS service", e)
            }
        }
    }

    fun reregister() {
        synchronized(lock) {
            if (lastPort > 0 && lastDeviceId.isNotBlank()) {
                register(lastPort, lastDeviceId, lastDeviceName)
            }
        }
    }

    fun unregister() {
        synchronized(lock) {
            unregisterLocked()
            lastPort = -1
        }
    }

    private fun unregisterLocked() {
        val manager = nsdManager ?: return
        val listener = activeListener ?: return
        activeListener = null
        try {
            manager.unregisterService(listener)
        } catch (e: Exception) {
            Log.w(TAG, "Failed to unregister mDNS service", e)
        }
    }

    companion object {
        private const val TAG = "MdnsAdvertiser"
        const val SERVICE_TYPE = "_tvremotelock._tcp."
        const val PROTOCOL_VERSION = CommandHandler.PROTOCOL_VERSION

        /**
         * 返回本机局域网 IPv4 地址（优先以太网和 Wi-Fi 的内网地址）。
         */
        fun getLocalIpv4Address(): String? {
            return try {
                val interfaces = NetworkInterface.getNetworkInterfaces() ?: return null
                var fallback: String? = null
                while (interfaces.hasMoreElements()) {
                    val iface = interfaces.nextElement()
                    if (!iface.isUp || iface.isLoopback || iface.isVirtual) continue
                    val name = iface.name.lowercase()
                    if (name.startsWith("tun") || name.startsWith("tap") || name.startsWith("p2p")) continue
                    val addrs = iface.inetAddresses
                    while (addrs.hasMoreElements()) {
                        val addr = addrs.nextElement()
                        if (addr is Inet4Address && !addr.isLoopbackAddress && !addr.isLinkLocalAddress) {
                            val host = addr.hostAddress ?: continue
                            if (addr.isSiteLocalAddress && (name.startsWith("eth") || name.startsWith("wlan") || name.startsWith("en"))) {
                                return host
                            }
                            if (addr.isSiteLocalAddress && fallback == null) {
                                fallback = host
                            } else if (fallback == null) {
                                fallback = host
                            }
                        }
                    }
                }
                fallback
            } catch (_: Exception) {
                null
            }
        }
    }
}
