package com.tvremotelock.tv.core

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.Network
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.provider.Settings
import android.util.Log
import com.tvremotelock.tv.App
import com.tvremotelock.tv.R
import com.tvremotelock.tv.accessibility.LockAccessibilityService
import com.tvremotelock.tv.lan.LanServer
import com.tvremotelock.tv.lan.MdnsAdvertiser
import com.tvremotelock.tv.storage.DeviceRelayStore
import com.tvremotelock.tv.ui.HomeActivity

/**
 * 核心前台服务：负责进程保活，持有计时器、局域网接口服务、mDNS 广播、中继客户端的生命周期；
 * 定期检查自恢复授权并恢复无障碍服务；监听网络变化重新注册 mDNS 和触发中继立即重连。
 * 见 docs/implementation.md 5.4、5.5、5.6、5.7。
 */
class CoreService : Service() {
    private val mainHandler = Handler(Looper.getMainLooper())
    private lateinit var app: App
    private lateinit var usageTimer: UsageTimer
    private lateinit var mdnsAdvertiser: MdnsAdvertiser
    private var lanServer: LanServer? = null

    private var connectivityManager: ConnectivityManager? = null
    private var networkCallback: ConnectivityManager.NetworkCallback? = null
    private var legacyConnectivityReceiver: BroadcastReceiver? = null

    private var lastDeviceName: String = ""
    private var lastRelayEnabled: Boolean = false
    private var lastServerUrl: String = ""

    private val configChangeListener = DeviceRelayStore.ChangeListener {
        mainHandler.post { applyDeviceRelayConfig() }
    }

    private val selfHealRunnable = object : Runnable {
        override fun run() {
            attemptSelfHealAccessibility()
            mainHandler.postDelayed(this, SELF_HEAL_INTERVAL_MS)
        }
    }

    override fun onCreate() {
        super.onCreate()
        app = application as App

        startForegroundNotification()

        usageTimer = UsageTimer(this, app.lockEngine, app.ruleStateStore)
        usageTimer.start()

        mdnsAdvertiser = MdnsAdvertiser(this)
        startLanAndMdns()

        lastDeviceName = app.deviceRelayStore.deviceName
        lastRelayEnabled = app.deviceRelayStore.relayEnabled
        lastServerUrl = app.deviceRelayStore.serverUrl
        if (lastRelayEnabled) {
            app.relayClient.start(lastServerUrl)
        }
        app.deviceRelayStore.addChangeListener(configChangeListener)

        registerNetworkMonitoring()
        mainHandler.post(selfHealRunnable)
        Log.i(TAG, "CoreService started")
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // 确保前台通知已挂起，若局域网服务未启动则重拉
        if (lanServer == null || lanServer?.isAlive != true) {
            startLanAndMdns()
        }
        return START_STICKY
    }

    override fun onDestroy() {
        mainHandler.removeCallbacks(selfHealRunnable)
        app.deviceRelayStore.removeChangeListener(configChangeListener)
        unregisterNetworkMonitoring()

        if (::usageTimer.isInitialized) {
            usageTimer.stop()
        }
        if (::mdnsAdvertiser.isInitialized) {
            mdnsAdvertiser.unregister()
        }
        stopLanServer()
        app.relayClient.stop()
        Log.i(TAG, "CoreService destroyed")
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun startForegroundNotification() {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                NOTIFICATION_CHANNEL_ID,
                getString(R.string.notification_channel_name),
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                setShowBadge(false)
            }
            manager.createNotificationChannel(channel)
        }

        val openIntent = Intent(this, HomeActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pendingFlags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        val pendingIntent = PendingIntent.getActivity(this, 0, openIntent, pendingFlags)

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, NOTIFICATION_CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        val notification = builder
            .setContentTitle(getString(R.string.notification_title))
            .setContentText(getString(R.string.notification_text))
            .setSmallIcon(R.drawable.ic_notification)
            .setContentIntent(pendingIntent)
            .setOngoing(true)
            .build()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun startLanAndMdns() {
        stopLanServer()
        try {
            val server = LanServer.startWithFallback(
                commandHandler = app.commandHandler,
                tokenValidator = { token -> app.authStore.verifyToken(token) },
            )
            lanServer = server
            val port = server.listeningPort
            app.updateLanPort(port)
            mdnsAdvertiser.register(
                port = port,
                deviceId = app.deviceRelayStore.ensureDeviceId(),
                deviceName = app.deviceRelayStore.deviceName,
            )
            Log.i(TAG, "LAN server listening on port $port")
        } catch (e: Exception) {
            Log.e(TAG, "Failed to start LAN server", e)
            app.updateLanPort(-1)
        }
    }

    private fun stopLanServer() {
        val server = lanServer ?: return
        lanServer = null
        try {
            server.stop()
        } catch (_: Exception) {
            // ignore
        }
        app.updateLanPort(-1)
    }

    private fun applyDeviceRelayConfig() {
        val newName = app.deviceRelayStore.deviceName
        val newRelayEnabled = app.deviceRelayStore.relayEnabled
        val newServerUrl = app.deviceRelayStore.serverUrl

        if (newName != lastDeviceName) {
            lastDeviceName = newName
            val port = app.lanPort
            if (port > 0) {
                mdnsAdvertiser.register(
                    port = port,
                    deviceId = app.deviceRelayStore.ensureDeviceId(),
                    deviceName = newName,
                )
            }
            if (newRelayEnabled) {
                app.relayClient.pushStatus()
            }
        }

        if (newRelayEnabled != lastRelayEnabled || (newRelayEnabled && newServerUrl != lastServerUrl)) {
            lastRelayEnabled = newRelayEnabled
            lastServerUrl = newServerUrl
            if (newRelayEnabled) {
                app.relayClient.start(newServerUrl)
            } else {
                app.relayClient.stop()
            }
        }
    }

    private fun registerNetworkMonitoring() {
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return
        connectivityManager = cm
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            val callback = object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) {
                    mainHandler.post { handleNetworkChanged() }
                }

                override fun onLost(network: Network) {
                    mainHandler.post {
                        if (app.lanPort > 0) {
                            mdnsAdvertiser.reregister()
                        }
                    }
                }
            }
            try {
                cm.registerDefaultNetworkCallback(callback)
                networkCallback = callback
            } catch (e: Exception) {
                Log.w(TAG, "Failed to register network callback", e)
            }
        } else {
            val receiver = object : BroadcastReceiver() {
                override fun onReceive(ctx: Context?, intent: Intent?) {
                    handleNetworkChanged()
                }
            }
            @Suppress("DEPRECATION")
            val filter = IntentFilter(ConnectivityManager.CONNECTIVITY_ACTION)
            @Suppress("UnspecifiedRegisterReceiverFlag")
            registerReceiver(receiver, filter)
            legacyConnectivityReceiver = receiver
        }
    }

    private fun unregisterNetworkMonitoring() {
        val cm = connectivityManager
        val cb = networkCallback
        if (cm != null && cb != null) {
            try {
                cm.unregisterNetworkCallback(cb)
            } catch (_: Exception) {
                // ignore
            }
            networkCallback = null
        }
        val legacy = legacyConnectivityReceiver
        if (legacy != null) {
            try {
                unregisterReceiver(legacy)
            } catch (_: Exception) {
                // ignore
            }
            legacyConnectivityReceiver = null
        }
    }

    private fun handleNetworkChanged() {
        if (app.lanPort > 0) {
            mdnsAdvertiser.reregister()
        }
        if (app.deviceRelayStore.relayEnabled) {
            app.relayClient.onNetworkAvailable()
        }
    }

    private fun attemptSelfHealAccessibility() {
        if (LockAccessibilityService.isRunning) return
        if (!isSelfHealGranted(this)) return

        val serviceComponent = "$packageName/${LockAccessibilityService::class.java.name}"
        try {
            val existing = Settings.Secure.getString(
                contentResolver,
                Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES,
            ).orEmpty()
            val components = existing.split(':')
                .map { it.trim() }
                .filter { it.isNotEmpty() }
                .toMutableList()
            if (!components.any { it.equals(serviceComponent, ignoreCase = true) }) {
                components.add(serviceComponent)
                Settings.Secure.putString(
                    contentResolver,
                    Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES,
                    components.joinToString(":"),
                )
            }
            Settings.Secure.putInt(contentResolver, Settings.Secure.ACCESSIBILITY_ENABLED, 1)
            Log.i(TAG, "Self-heal re-enabled accessibility service")
        } catch (e: Exception) {
            Log.w(TAG, "Self-heal failed", e)
        }
    }

    companion object {
        private const val TAG = "CoreService"
        private const val NOTIFICATION_CHANNEL_ID = "tvremotelock_core"
        private const val NOTIFICATION_ID = 1001
        private const val SELF_HEAL_INTERVAL_MS = 15_000L

        fun isSelfHealGranted(context: Context): Boolean =
            context.checkSelfPermission(Manifest.permission.WRITE_SECURE_SETTINGS) ==
                PackageManager.PERMISSION_GRANTED

        fun start(context: Context) {
            val appCtx = context.applicationContext
            val intent = Intent(appCtx, CoreService::class.java)
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    appCtx.startForegroundService(intent)
                } else {
                    appCtx.startService(intent)
                }
            } catch (e: Exception) {
                Log.w(TAG, "Failed to start CoreService", e)
            }
        }
    }
}
