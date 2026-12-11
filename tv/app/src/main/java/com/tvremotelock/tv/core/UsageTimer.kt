package com.tvremotelock.tv.core

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import com.tvremotelock.tv.engine.LockEngine
import com.tvremotelock.tv.engine.LockState
import com.tvremotelock.tv.storage.RuleStateStore

/**
 * 计时器：每秒检查亮屏/屏保/锁定状态，按单调时钟间隔累加用量（单次上限 10 秒），
 * 每 30 秒及息屏/停止时立即落盘；息屏时暂停定时检查，亮屏时恢复。
 * 见 docs/implementation.md 5.3。
 */
class UsageTimer(
    private val context: Context,
    private val engine: LockEngine,
    private val ruleStateStore: RuleStateStore,
) {
    private val appContext = context.applicationContext
    private val powerManager = appContext.getSystemService(Context.POWER_SERVICE) as PowerManager
    private val handler = Handler(Looper.getMainLooper())

    private var started: Boolean = false
    private var isScreenInteractive: Boolean = true
    private var isDreaming: Boolean = false
    private var lastTickElapsedMs: Long = 0L
    private var lastPersistElapsedMs: Long = 0L
    private var pendingMs: Long = 0L
    private var dirty: Boolean = false

    private val screenReceiver = object : BroadcastReceiver() {
        override fun onReceive(ctx: Context?, intent: Intent?) {
            when (intent?.action) {
                Intent.ACTION_SCREEN_ON -> handleScreenOn()
                Intent.ACTION_SCREEN_OFF -> handleScreenOff()
                Intent.ACTION_DREAMING_STARTED -> {
                    isDreaming = true
                    flushPendingAndPersist(immediate = true)
                }
                Intent.ACTION_DREAMING_STOPPED -> {
                    isDreaming = false
                    lastTickElapsedMs = SystemClock.elapsedRealtime()
                    pendingMs = 0L
                }
            }
        }
    }

    private val tickRunnable = object : Runnable {
        override fun run() {
            if (!started || !isScreenInteractive) return
            onTick()
            if (started && isScreenInteractive) {
                handler.postDelayed(this, TICK_INTERVAL_MS)
            }
        }
    }

    fun start() {
        if (started) return
        started = true
        isScreenInteractive = powerManager.isInteractive
        isDreaming = false
        val now = SystemClock.elapsedRealtime()
        lastTickElapsedMs = now
        lastPersistElapsedMs = now
        pendingMs = 0L

        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_ON)
            addAction(Intent.ACTION_SCREEN_OFF)
            addAction(Intent.ACTION_DREAMING_STARTED)
            addAction(Intent.ACTION_DREAMING_STOPPED)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            appContext.registerReceiver(screenReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            appContext.registerReceiver(screenReceiver, filter)
        }

        engine.evaluateAndNotify()
        if (isScreenInteractive) {
            handler.postDelayed(tickRunnable, TICK_INTERVAL_MS)
        }
    }

    fun stop() {
        if (!started) return
        started = false
        handler.removeCallbacks(tickRunnable)
        try {
            appContext.unregisterReceiver(screenReceiver)
        } catch (_: Exception) {
            // ignore
        }
        flushPendingAndPersist(immediate = true)
    }

    private fun handleScreenOn() {
        isScreenInteractive = true
        isDreaming = false
        val now = SystemClock.elapsedRealtime()
        lastTickElapsedMs = now
        pendingMs = 0L
        engine.evaluateAndNotify()
        handler.removeCallbacks(tickRunnable)
        if (started) {
            handler.postDelayed(tickRunnable, TICK_INTERVAL_MS)
        }
    }

    private fun handleScreenOff() {
        flushPendingAndPersist(immediate = true)
        isScreenInteractive = false
        isDreaming = false
        handler.removeCallbacks(tickRunnable)
    }

    private fun onTick() {
        val now = SystemClock.elapsedRealtime()
        val rawDeltaMs = (now - lastTickElapsedMs).coerceAtLeast(0L)
        lastTickElapsedMs = now
        val clampedDeltaMs = rawDeltaMs.coerceAtMost(MAX_TICK_DELTA_MS)

        val interactiveNow = powerManager.isInteractive
        if (!interactiveNow) {
            handleScreenOff()
            return
        }

        val currentState = engine.evaluateAndNotify().first
        if (!isDreaming && currentState != LockState.LOCKED) {
            pendingMs += clampedDeltaMs
            val deltaSeconds = (pendingMs / 1000L).toInt()
            if (deltaSeconds > 0) {
                pendingMs %= 1000L
                engine.addUsageSeconds(deltaSeconds)
                dirty = true
            }
        } else {
            pendingMs = 0L
        }

        if (dirty && now - lastPersistElapsedMs >= PERSIST_INTERVAL_MS) {
            persistNow(now)
        }
    }

    private fun flushPendingAndPersist(immediate: Boolean) {
        val now = SystemClock.elapsedRealtime()
        if (isScreenInteractive && !isDreaming && engine.currentState().first != LockState.LOCKED) {
            val deltaMs = (now - lastTickElapsedMs).coerceIn(0L, MAX_TICK_DELTA_MS)
            pendingMs += deltaMs
            val deltaSeconds = (pendingMs / 1000L).toInt()
            if (deltaSeconds > 0) {
                pendingMs %= 1000L
                engine.addUsageSeconds(deltaSeconds)
                dirty = true
            }
        }
        lastTickElapsedMs = now
        if (immediate || dirty) {
            persistNow(now)
        }
    }

    private fun persistNow(nowElapsedMs: Long) {
        ruleStateStore.save(engine.snapshot())
        dirty = false
        lastPersistElapsedMs = nowElapsedMs
    }

    companion object {
        private const val TICK_INTERVAL_MS = 1_000L
        private const val MAX_TICK_DELTA_MS = 10_000L
        private const val PERSIST_INTERVAL_MS = 30_000L
    }
}
