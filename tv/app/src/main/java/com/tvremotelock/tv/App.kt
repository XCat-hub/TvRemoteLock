package com.tvremotelock.tv

import android.app.Application
import com.tvremotelock.tv.accessibility.LockAccessibilityService
import com.tvremotelock.tv.command.CommandHandler
import com.tvremotelock.tv.command.DeviceInfoProvider
import com.tvremotelock.tv.core.CoreService
import com.tvremotelock.tv.engine.LockEngine
import com.tvremotelock.tv.engine.ProtectionStatus
import com.tvremotelock.tv.relay.RelayClient
import com.tvremotelock.tv.storage.AuthStore
import com.tvremotelock.tv.storage.DeviceRelayStore
import com.tvremotelock.tv.storage.RuleStateStore
import java.util.concurrent.CopyOnWriteArrayList

/**
 * 应用入口，持有各模块单例，见 docs/implementation.md 5.1。
 */
class App : Application() {
    lateinit var ruleStateStore: RuleStateStore
        private set
    lateinit var authStore: AuthStore
        private set
    lateinit var deviceRelayStore: DeviceRelayStore
        private set
    lateinit var lockEngine: LockEngine
        private set
    lateinit var commandHandler: CommandHandler
        private set
    lateinit var relayClient: RelayClient
        private set

    @Volatile
    var lanPort: Int = -1
        private set

    private val lanPortListeners = CopyOnWriteArrayList<(Int) -> Unit>()

    val deviceInfoProvider: DeviceInfoProvider = object : DeviceInfoProvider {
        override fun deviceId(): String = deviceRelayStore.ensureDeviceId()
        override fun deviceName(): String = deviceRelayStore.deviceName
        override fun appVersion(): String = BuildConfig.VERSION_NAME
        override fun protectionStatus(): ProtectionStatus = ProtectionStatus(
            accessibility = LockAccessibilityService.isRunning,
            selfHeal = CoreService.isSelfHealGranted(this@App),
        )
    }

    override fun onCreate() {
        super.onCreate()
        ruleStateStore = RuleStateStore(this)
        authStore = AuthStore(this)
        deviceRelayStore = DeviceRelayStore(this)
        deviceRelayStore.ensureDeviceId()

        val savedSnapshot = ruleStateStore.load()
        lockEngine = LockEngine(initialSnapshot = savedSnapshot)
        lockEngine.addPersistListener { snapshot ->
            ruleStateStore.save(snapshot)
        }
        lockEngine.addListener { _, _ ->
            if (::relayClient.isInitialized) {
                relayClient.pushStatus()
            }
        }
        // 首次启动或跨天后立刻保存一次基线快照
        ruleStateStore.save(lockEngine.snapshot())

        commandHandler = CommandHandler(
            engine = lockEngine,
            authService = authStore,
            deviceInfo = deviceInfoProvider,
            onStatusMutated = { notifyStatusMutated() },
        )

        relayClient = RelayClient(
            commandHandler = commandHandler,
            engine = lockEngine,
            deviceRelayStore = deviceRelayStore,
            deviceInfo = deviceInfoProvider,
        )

        LockAccessibilityService.addRunningListener {
            relayClient.pushStatus()
        }
    }

    fun updateLanPort(port: Int) {
        lanPort = port
        for (listener in lanPortListeners) {
            listener(port)
        }
    }

    fun addLanPortListener(listener: (Int) -> Unit) {
        lanPortListeners.addIfAbsent(listener)
    }

    fun removeLanPortListener(listener: (Int) -> Unit) {
        lanPortListeners.remove(listener)
    }

    fun notifyStatusMutated() {
        ruleStateStore.save(lockEngine.snapshot())
        if (::relayClient.isInitialized) {
            relayClient.pushStatus()
        }
    }
}
