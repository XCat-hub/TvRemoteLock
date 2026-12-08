package com.tvremotelock.tv

import android.app.Application
import com.tvremotelock.tv.command.CommandHandler
import com.tvremotelock.tv.engine.LockEngine
import com.tvremotelock.tv.storage.AuthStore
import com.tvremotelock.tv.storage.DeviceRelayStore
import com.tvremotelock.tv.storage.RuleStateStore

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

    override fun onCreate() {
        super.onCreate()
        ruleStateStore = RuleStateStore(this)
        authStore = AuthStore(this)
        deviceRelayStore = DeviceRelayStore(this)
        deviceRelayStore.ensureDeviceId()

        lockEngine = LockEngine()
        commandHandler = CommandHandler(lockEngine)
    }
}
