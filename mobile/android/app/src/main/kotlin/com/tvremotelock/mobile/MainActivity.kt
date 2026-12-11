package com.tvremotelock.mobile

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.net.wifi.WifiManager
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.net.Inet4Address
import java.nio.charset.StandardCharsets
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ConcurrentLinkedQueue
import java.util.concurrent.atomic.AtomicBoolean

class MainActivity : FlutterActivity() {
    companion object {
        private const val MULTICAST_CHANNEL = "com.tvremotelock.mobile/multicast"
        private const val NSD_CHANNEL = "com.tvremotelock.mobile/nsd"
        private const val SERVICE_TYPE = "_tvremotelock._tcp."
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private var multicastLock: WifiManager.MulticastLock? = null
    private var nsdManager: NsdManager? = null
    private var discoveryListener: NsdManager.DiscoveryListener? = null
    private var eventSink: EventChannel.EventSink? = null
    private val discoveredServices = ConcurrentHashMap<String, Map<String, Any>>()
    private val resolveQueue = ConcurrentLinkedQueue<NsdServiceInfo>()
    private val resolving = AtomicBoolean(false)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            MULTICAST_CHANNEL
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "acquire" -> {
                    try {
                        acquireMulticastLock()
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "release" -> {
                    releaseMulticastLock()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            NSD_CHANNEL
        ).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                eventSink = events
                startNsdDiscovery()
            }

            override fun onCancel(arguments: Any?) {
                stopNsdDiscovery()
                eventSink = null
            }
        })
    }

    override fun onDestroy() {
        stopNsdDiscovery()
        releaseMulticastLock()
        super.onDestroy()
    }

    private fun acquireMulticastLock() {
        if (multicastLock?.isHeld == true) return
        val wifiManager = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            ?: return
        val lock = wifiManager.createMulticastLock("tvremotelock_mdns")
        lock.setReferenceCounted(false)
        lock.acquire()
        multicastLock = lock
    }

    private fun releaseMulticastLock() {
        try {
            if (multicastLock?.isHeld == true) {
                multicastLock?.release()
            }
        } catch (_: Exception) {
            // Ignore lock release failures during teardown.
        } finally {
            multicastLock = null
        }
    }

    private fun startNsdDiscovery() {
        stopNsdDiscovery()
        discoveredServices.clear()
        resolveQueue.clear()
        resolving.set(false)

        val manager = applicationContext.getSystemService(Context.NSD_SERVICE) as? NsdManager
        if (manager == null) {
            emitError("nsd_unavailable", "Android NsdManager is unavailable")
            return
        }
        nsdManager = manager
        acquireMulticastLock()

        val listener = object : NsdManager.DiscoveryListener {
            override fun onStartDiscoveryFailed(serviceType: String?, errorCode: Int) {
                emitError("nsd_start_failed", "Discovery start failed: $errorCode")
                stopNsdDiscovery()
            }

            override fun onStopDiscoveryFailed(serviceType: String?, errorCode: Int) {
                // Ignore stop failures.
            }

            override fun onDiscoveryStarted(serviceType: String?) {
                emitCurrentList()
            }

            override fun onDiscoveryStopped(serviceType: String?) {
                // Stopped cleanly.
            }

            override fun onServiceFound(serviceInfo: NsdServiceInfo) {
                resolveQueue.add(serviceInfo)
                processNextResolve()
            }

            override fun onServiceLost(serviceInfo: NsdServiceInfo) {
                val removed = discoveredServices.remove(serviceInfo.serviceName)
                if (removed != null) {
                    emitCurrentList()
                }
            }
        }

        discoveryListener = listener
        try {
            manager.discoverServices(SERVICE_TYPE, NsdManager.PROTOCOL_DNS_SD, listener)
        } catch (e: Exception) {
            emitError("nsd_exception", e.message ?: "Failed to start NSD discovery")
        }
    }

    @Suppress("DEPRECATION")
    private fun processNextResolve() {
        if (!resolving.compareAndSet(false, true)) return
        val next = resolveQueue.poll()
        if (next == null) {
            resolving.set(false)
            return
        }
        val manager = nsdManager
        if (manager == null) {
            resolving.set(false)
            return
        }
        try {
            manager.resolveService(next, object : NsdManager.ResolveListener {
                override fun onResolveFailed(serviceInfo: NsdServiceInfo, errorCode: Int) {
                    resolving.set(false)
                    processNextResolve()
                }

                override fun onServiceResolved(serviceInfo: NsdServiceInfo) {
                    handleResolvedService(serviceInfo)
                    resolving.set(false)
                    processNextResolve()
                }
            })
        } catch (_: Exception) {
            resolving.set(false)
            processNextResolve()
        }
    }

    @Suppress("DEPRECATION")
    private fun handleResolvedService(serviceInfo: NsdServiceInfo) {
        val hostAddress = resolvePreferredHost(serviceInfo) ?: return
        val port = serviceInfo.port
        if (port <= 0) return

        val attrs = mutableMapOf<String, String>()
        try {
            for ((key, value) in serviceInfo.attributes) {
                if (value != null) {
                    attrs[key] = String(value, StandardCharsets.UTF_8)
                }
            }
        } catch (_: Exception) {
            // Attributes map may not be populated on some platforms.
        }

        val deviceId = attrs["deviceId"]?.takeIf { it.isNotBlank() } ?: serviceInfo.serviceName
        val deviceName = attrs["deviceName"]?.takeIf { it.isNotBlank() } ?: serviceInfo.serviceName
        val protocolVersion = attrs["protocolVersion"]?.toIntOrNull() ?: 1

        val record = mapOf<String, Any>(
            "serviceName" to serviceInfo.serviceName,
            "deviceId" to deviceId,
            "deviceName" to deviceName,
            "host" to hostAddress,
            "port" to port,
            "protocolVersion" to protocolVersion
        )
        discoveredServices[serviceInfo.serviceName] = record
        emitCurrentList()
    }

    @Suppress("DEPRECATION")
    private fun resolvePreferredHost(serviceInfo: NsdServiceInfo): String? {
        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            val addresses = serviceInfo.hostAddresses
            val ipv4 = addresses.firstOrNull { it is Inet4Address && !it.isLoopbackAddress }
            if (ipv4 != null) return ipv4.hostAddress
            val any = addresses.firstOrNull { !it.isLoopbackAddress }
            if (any != null) return any.hostAddress
        }
        return serviceInfo.host?.hostAddress
    }

    private fun stopNsdDiscovery() {
        val listener = discoveryListener
        discoveryListener = null
        if (listener != null) {
            try {
                nsdManager?.stopServiceDiscovery(listener)
            } catch (_: Exception) {
                // Ignore if already stopped.
            }
        }
        resolveQueue.clear()
        resolving.set(false)
        releaseMulticastLock()
    }

    private fun emitCurrentList() {
        val snapshot = discoveredServices.values.toList()
        mainHandler.post {
            eventSink?.success(snapshot)
        }
    }

    private fun emitError(code: String, message: String) {
        mainHandler.post {
            eventSink?.error(code, message, null)
        }
    }
}
