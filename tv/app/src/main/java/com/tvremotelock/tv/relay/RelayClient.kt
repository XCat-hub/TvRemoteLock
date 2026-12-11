package com.tvremotelock.tv.relay

import android.util.Log
import com.tvremotelock.tv.command.CommandHandler
import com.tvremotelock.tv.command.CommandRequest
import com.tvremotelock.tv.command.DeviceInfoProvider
import com.tvremotelock.tv.engine.LockEngine
import com.tvremotelock.tv.storage.DeviceRelayStore
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit
import kotlin.random.Random

/**
 * 中继客户端（OkHttp WebSocket）：仅在管理界面开启“外网控制”后启动；
 * 首次开启先向服务端幂等注册设备，再建立 /ws/device 长连接；
 * 维护 30s ping 心跳、1s..60s 指数退避重连、状态定时/变更上报、绑定码申请。
 * 见 docs/implementation.md 4.7、5.7。
 */
class RelayClient(
    private val commandHandler: CommandHandler,
    private val engine: LockEngine,
    private val deviceRelayStore: DeviceRelayStore,
    private val deviceInfo: DeviceInfoProvider,
) {
    enum class ConnectionState {
        DISABLED,
        DISCONNECTED,
        CONNECTING,
        CONNECTED,
        AUTH_ERROR,
    }

    data class BindCodeInfo(
        val code: String,
        val expiresAtMs: Long,
    )

    interface Listener {
        fun onConnectionStateChanged(state: ConnectionState, errorReason: String? = null) {}
        fun onBindCodeReceived(bindCode: BindCodeInfo) {}
        fun onBindingChanged(bound: Boolean, accountMask: String?) {}
    }

    private val client: OkHttpClient = OkHttpClient.Builder()
        .pingInterval(PING_INTERVAL_SECONDS, TimeUnit.SECONDS)
        .connectTimeout(15, TimeUnit.SECONDS)
        .writeTimeout(15, TimeUnit.SECONDS)
        .readTimeout(0, TimeUnit.MILLISECONDS)
        .build()

    private val scheduler: ScheduledExecutorService = Executors.newSingleThreadScheduledExecutor { r ->
        Thread(r, "RelayClient-Worker").apply { isDaemon = true }
    }

    private val lock = Any()
    private val listeners = CopyOnWriteArrayList<Listener>()

    @Volatile
    var connectionState: ConnectionState = ConnectionState.DISABLED
        private set

    @Volatile
    var lastErrorReason: String? = null
        private set

    @Volatile
    var lastBindCode: BindCodeInfo? = null
        private set

    private var running: Boolean = false
    private var currentServerUrl: String = ""
    private var registeredServerUrl: String? = null
    private var webSocket: WebSocket? = null
    private var isHelloAuthed: Boolean = false
    private var pendingBindCodeRequest: Boolean = false
    private var backoffSeconds: Long = INITIAL_BACKOFF_SECONDS
    private var reconnectFuture: ScheduledFuture<*>? = null
    private var statusPushFuture: ScheduledFuture<*>? = null
    private var connectionGeneration: Long = 0L

    fun addListener(listener: Listener) {
        listeners.addIfAbsent(listener)
    }

    fun removeListener(listener: Listener) {
        listeners.remove(listener)
    }

    fun start(serverUrl: String = deviceRelayStore.serverUrl) {
        val normalized = DeviceRelayStore.normalizeUrl(serverUrl)
        synchronized(lock) {
            if (running && currentServerUrl == normalized) {
                return
            }
            stopLocked(newState = ConnectionState.CONNECTING)
            running = true
            currentServerUrl = normalized
            backoffSeconds = INITIAL_BACKOFF_SECONDS
            lastErrorReason = null
            connectionGeneration += 1
            val gen = connectionGeneration
            scheduler.execute { connectSequence(gen) }
        }
    }

    fun stop() {
        synchronized(lock) {
            stopLocked(newState = ConnectionState.DISABLED)
        }
    }

    fun reconnectNow() {
        synchronized(lock) {
            if (!running) return
            reconnectFuture?.cancel(false)
            reconnectFuture = null
            backoffSeconds = INITIAL_BACKOFF_SECONDS
            closeSocketLocked()
            connectionGeneration += 1
            val gen = connectionGeneration
            setStateLocked(ConnectionState.CONNECTING, null)
            scheduler.execute { connectSequence(gen) }
        }
    }

    fun onNetworkAvailable() {
        synchronized(lock) {
            if (!running) return
            if (connectionState == ConnectionState.CONNECTED || connectionState == ConnectionState.CONNECTING) {
                return
            }
            reconnectFuture?.cancel(false)
            reconnectFuture = null
            backoffSeconds = INITIAL_BACKOFF_SECONDS
            connectionGeneration += 1
            val gen = connectionGeneration
            setStateLocked(ConnectionState.CONNECTING, null)
            scheduler.execute { connectSequence(gen) }
        }
    }

    fun pushStatus() {
        val ws = synchronized(lock) {
            if (running && isHelloAuthed) webSocket else null
        } ?: return
        scheduler.execute {
            val status = engine.buildStatus(
                deviceName = deviceInfo.deviceName(),
                protection = deviceInfo.protectionStatus(),
            )
            ws.send(RelayProtocol.encodeStatus(status))
        }
    }

    fun requestBindCode(): Boolean {
        val wsToSend: WebSocket?
        synchronized(lock) {
            if (!running) return false
            if (isHelloAuthed && webSocket != null) {
                wsToSend = webSocket
                pendingBindCodeRequest = false
            } else {
                wsToSend = null
                pendingBindCodeRequest = true
            }
        }
        if (wsToSend != null) {
            scheduler.execute {
                wsToSend.send(RelayProtocol.encodeGetBindCode())
            }
        }
        return true
    }

    private fun stopLocked(newState: ConnectionState) {
        running = false
        pendingBindCodeRequest = false
        reconnectFuture?.cancel(false)
        reconnectFuture = null
        statusPushFuture?.cancel(false)
        statusPushFuture = null
        connectionGeneration += 1
        closeSocketLocked()
        setStateLocked(newState, null)
    }

    private fun closeSocketLocked() {
        isHelloAuthed = false
        val ws = webSocket
        webSocket = null
        if (ws != null) {
            try {
                ws.close(1000, "Client closing")
            } catch (_: Exception) {
                ws.cancel()
            }
        }
    }

    private fun connectSequence(gen: Long) {
        val serverUrl: String
        val needRegister: Boolean
        synchronized(lock) {
            if (!running || gen != connectionGeneration) return
            serverUrl = currentServerUrl
            needRegister = registeredServerUrl != serverUrl
            setStateLocked(ConnectionState.CONNECTING, null)
        }

        val deviceId = deviceRelayStore.ensureDeviceId()
        val secret = deviceRelayStore.ensureDeviceSecret()
        val deviceName = deviceInfo.deviceName()
        val appVersion = deviceInfo.appVersion()

        if (needRegister) {
            val registered = registerDevice(serverUrl, deviceId, secret, deviceName, appVersion)
            if (!registered) {
                scheduleReconnect(gen)
                return
            }
            synchronized(lock) {
                if (!running || gen != connectionGeneration) return
                registeredServerUrl = serverUrl
            }
        }

        val wsUrl = RelayProtocol.toWebSocketUrl(serverUrl)
        val request = try {
            Request.Builder().url(wsUrl).build()
        } catch (e: Exception) {
            Log.w(TAG, "Invalid relay server URL: $wsUrl", e)
            scheduleReconnect(gen)
            return
        }

        val listener = object : WebSocketListener() {
            override fun onOpen(webSocket: WebSocket, response: Response) {
                synchronized(lock) {
                    if (!running || gen != connectionGeneration) {
                        webSocket.close(1000, "Stale connection")
                        return
                    }
                }
                val hello = RelayProtocol.encodeHello(
                    deviceId = deviceId,
                    secret = secret,
                    appVersion = appVersion,
                    protocolVersion = CommandHandler.PROTOCOL_VERSION,
                    deviceName = deviceInfo.deviceName(),
                )
                webSocket.send(hello)
            }

            override fun onMessage(webSocket: WebSocket, text: String) {
                scheduler.execute {
                    handleInboundMessage(gen, webSocket, text)
                }
            }

            override fun onClosing(webSocket: WebSocket, code: Int, reason: String) {
                webSocket.close(code, reason)
            }

            override fun onClosed(webSocket: WebSocket, code: Int, reason: String) {
                handleDisconnect(gen, "closed($code): $reason")
            }

            override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
                handleDisconnect(gen, t.message ?: "connection failure")
            }
        }

        synchronized(lock) {
            if (!running || gen != connectionGeneration) return
            webSocket = client.newWebSocket(request, listener)
        }
    }

    private fun registerDevice(
        serverUrl: String,
        deviceId: String,
        secret: String,
        deviceName: String,
        appVersion: String,
    ): Boolean {
        val registerUrl = "$serverUrl/api/device/register"
        val payload = RelayProtocol.encodeDeviceRegister(
            deviceId = deviceId,
            secret = secret,
            deviceName = deviceName,
            appVersion = appVersion,
        )
        return try {
            val req = Request.Builder()
                .url(registerUrl)
                .post(payload.toRequestBody(JSON_MEDIA_TYPE))
                .build()
            client.newCall(req).execute().use { resp ->
                if (resp.code == 200 || resp.code == 201) {
                    true
                } else {
                    Log.w(TAG, "Device register failed: HTTP ${resp.code}")
                    false
                }
            }
        } catch (e: Exception) {
            Log.w(TAG, "Device register error", e)
            false
        }
    }

    private fun handleInboundMessage(gen: Long, ws: WebSocket, text: String) {
        synchronized(lock) {
            if (!running || gen != connectionGeneration || webSocket !== ws) return
        }

        val message = RelayProtocol.decodeInbound(text) ?: return
        when (message) {
            is RelayInboundMessage.HelloOk -> {
                val shouldSendBindCode: Boolean
                synchronized(lock) {
                    if (!running || gen != connectionGeneration) return
                    isHelloAuthed = true
                    backoffSeconds = INITIAL_BACKOFF_SECONDS
                    shouldSendBindCode = pendingBindCodeRequest
                    pendingBindCodeRequest = false
                    setStateLocked(ConnectionState.CONNECTED, null)
                    startPeriodicStatusPushLocked(gen)
                }
                deviceRelayStore.updateBindingState(message.bound, message.accountMask)
                notifyBindingChanged(message.bound, message.accountMask)
                pushStatus()
                if (shouldSendBindCode) {
                    ws.send(RelayProtocol.encodeGetBindCode())
                }
            }

            is RelayInboundMessage.HelloError -> {
                Log.w(TAG, "Relay hello_error: ${message.reason}")
                synchronized(lock) {
                    if (gen != connectionGeneration) return
                    isHelloAuthed = false
                    registeredServerUrl = null // 允许下次重连重新注册
                    setStateLocked(ConnectionState.AUTH_ERROR, message.reason)
                }
            }

            is RelayInboundMessage.Request -> {
                val resp = commandHandler.handle(
                    CommandRequest(
                        method = message.method,
                        path = message.path,
                        query = message.query,
                        body = message.bodyJson,
                        fromRelay = true,
                    ),
                )
                val encoded = RelayProtocol.encodeResponse(
                    id = message.id,
                    status = resp.status,
                    bodyJson = resp.bodyJson,
                )
                ws.send(encoded)
            }

            is RelayInboundMessage.BindCode -> {
                val info = BindCodeInfo(code = message.code, expiresAtMs = message.expiresAt)
                lastBindCode = info
                for (listener in listeners) {
                    listener.onBindCodeReceived(info)
                }
            }

            is RelayInboundMessage.Bound -> {
                lastBindCode = null
                deviceRelayStore.updateBindingState(true, message.accountMask)
                notifyBindingChanged(true, message.accountMask)
            }

            is RelayInboundMessage.Unbound -> {
                deviceRelayStore.updateBindingState(false, null)
                notifyBindingChanged(false, null)
            }

            is RelayInboundMessage.Unknown -> {
                Log.d(TAG, "Ignoring unknown relay frame type: ${message.type}")
            }
        }
    }

    private fun handleDisconnect(gen: Long, reason: String) {
        Log.d(TAG, "Relay disconnected: $reason")
        synchronized(lock) {
            if (!running || gen != connectionGeneration) return
            isHelloAuthed = false
            webSocket = null
            statusPushFuture?.cancel(false)
            statusPushFuture = null
            if (connectionState != ConnectionState.AUTH_ERROR) {
                setStateLocked(ConnectionState.DISCONNECTED, null)
            }
        }
        scheduleReconnect(gen)
    }

    private fun scheduleReconnect(gen: Long) {
        synchronized(lock) {
            if (!running || gen != connectionGeneration) return
            reconnectFuture?.cancel(false)
            val baseDelayMs = backoffSeconds * 1000L
            val jitterFactor = 0.8 + Random.nextDouble() * 0.4 // ±20% 抖动
            val delayMs = (baseDelayMs * jitterFactor).toLong().coerceAtLeast(500L)
            backoffSeconds = (backoffSeconds * 2L).coerceAtMost(MAX_BACKOFF_SECONDS)

            reconnectFuture = scheduler.schedule(
                { connectSequence(gen) },
                delayMs,
                TimeUnit.MILLISECONDS,
            )
        }
    }

    private fun startPeriodicStatusPushLocked(gen: Long) {
        statusPushFuture?.cancel(false)
        statusPushFuture = scheduler.scheduleWithFixedDelay(
            {
                val isCurrent = synchronized(lock) {
                    running && gen == connectionGeneration && isHelloAuthed
                }
                if (isCurrent) {
                    pushStatus()
                }
            },
            STATUS_PUSH_INTERVAL_MINUTES,
            STATUS_PUSH_INTERVAL_MINUTES,
            TimeUnit.MINUTES,
        )
    }

    private fun setStateLocked(newState: ConnectionState, errorReason: String?) {
        val changed = connectionState != newState || lastErrorReason != errorReason
        connectionState = newState
        lastErrorReason = errorReason
        if (changed) {
            for (listener in listeners) {
                listener.onConnectionStateChanged(newState, errorReason)
            }
        }
    }

    private fun notifyBindingChanged(bound: Boolean, accountMask: String?) {
        for (listener in listeners) {
            listener.onBindingChanged(bound, accountMask)
        }
    }

    companion object {
        private const val TAG = "RelayClient"
        private const val PING_INTERVAL_SECONDS = 30L
        private const val INITIAL_BACKOFF_SECONDS = 1L
        private const val MAX_BACKOFF_SECONDS = 60L
        private const val STATUS_PUSH_INTERVAL_MINUTES = 5L
        private val JSON_MEDIA_TYPE = "application/json; charset=utf-8".toMediaType()
    }
}
