package com.tvremotelock.tv.accessibility

import android.accessibilityservice.AccessibilityService
import android.content.Context
import android.content.Intent
import android.media.AudioManager
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.KeyEvent
import android.view.accessibility.AccessibilityEvent
import com.tvremotelock.tv.App
import com.tvremotelock.tv.core.CoreService
import com.tvremotelock.tv.engine.LockEngine
import com.tvremotelock.tv.engine.LockReason
import com.tvremotelock.tv.engine.LockState
import java.util.concurrent.CopyOnWriteArrayList

/**
 * 无障碍服务：根据锁定引擎状态显示/移除遮罩、拦截按键、回桌面、静音。
 * 锁定期间每 3 秒自检一次确保遮罩仍在且仍为静音。
 * 见 docs/implementation.md 5.4。
 */
class LockAccessibilityService : AccessibilityService() {
    private val keyInterceptor = KeyInterceptor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private lateinit var lockOverlay: LockOverlay
    private lateinit var warningToast: WarningToast
    private lateinit var audioManager: AudioManager

    private var isLockApplied: Boolean = false
    private var wasMutedBeforeLock: Boolean = false

    private val stateListener = LockEngine.StateListener { state, reason ->
        mainHandler.post { applyEngineState(state, reason) }
    }

    private val warningListener = LockEngine.WarningListener { minutesLeft ->
        mainHandler.post {
            if (::warningToast.isInitialized) {
                warningToast.show(minutesLeft)
            }
        }
    }

    private val selfCheckRunnable = object : Runnable {
        override fun run() {
            val app = application as? App ?: return
            val (state, reason) = app.lockEngine.currentState()
            if (state == LockState.LOCKED) {
                val effectiveReason = reason ?: LockReason.QUOTA
                if (!lockOverlay.isShowing()) {
                    Log.i(TAG, "Self-check restoring missing lock overlay")
                    performGlobalAction(GLOBAL_ACTION_HOME)
                    lockOverlay.show(effectiveReason, app.lockEngine.usedSeconds)
                } else {
                    lockOverlay.updateInfo(effectiveReason, app.lockEngine.usedSeconds)
                }
                ensureMuted()
                mainHandler.postDelayed(this, SELF_CHECK_INTERVAL_MS)
            }
        }
    }

    override fun onServiceConnected() {
        super.onServiceConnected()
        val app = application as App
        audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager

        lockOverlay = LockOverlay(
            context = this,
            authService = app.authStore,
            onBonusSelected = { minutes ->
                app.lockEngine.addBonusMinutes(minutes)
                if (app.lockEngine.manualLocked) {
                    app.lockEngine.setManualLock(false)
                }
                app.notifyStatusMutated()
            },
            onManualUnlockSelected = {
                app.lockEngine.setManualLock(false)
                app.notifyStatusMutated()
            },
        )
        warningToast = WarningToast(this)

        setRunning(true)
        CoreService.start(this)

        app.lockEngine.addListener(stateListener)
        app.lockEngine.addWarningListener(warningListener)

        val (currentState, currentReason) = app.lockEngine.currentState()
        applyEngineState(currentState, currentReason)
        Log.i(TAG, "Accessibility service connected")
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (event == null || !::lockOverlay.isInitialized) return
        val app = application as? App ?: return
        val (state, reason) = app.lockEngine.currentState()
        if (state == LockState.LOCKED && !lockOverlay.isShowing()) {
            mainHandler.post {
                lockOverlay.show(reason ?: LockReason.QUOTA, app.lockEngine.usedSeconds)
                ensureMuted()
            }
        }
    }

    override fun onKeyEvent(event: KeyEvent?): Boolean {
        if (event == null) return false
        val app = application as? App ?: return false
        val isLocked = app.lockEngine.currentState().first == LockState.LOCKED
        return keyInterceptor.shouldConsume(event, isLocked)
    }

    override fun onInterrupt() {
        // 无障碍服务中断回调
    }

    override fun onUnbind(intent: Intent?): Boolean {
        cleanup()
        return super.onUnbind(intent)
    }

    override fun onDestroy() {
        cleanup()
        super.onDestroy()
    }

    private fun cleanup() {
        mainHandler.removeCallbacks(selfCheckRunnable)
        val app = application as? App
        app?.lockEngine?.removeListener(stateListener)
        app?.lockEngine?.removeWarningListener(warningListener)
        if (isLockApplied) {
            leaveLockedState()
        }
        if (::lockOverlay.isInitialized) lockOverlay.hide()
        if (::warningToast.isInitialized) warningToast.hide()
        setRunning(false)
    }

    private fun applyEngineState(state: LockState, reason: LockReason?) {
        val app = application as? App ?: return
        if (state == LockState.LOCKED) {
            enterLockedState(reason ?: LockReason.QUOTA, app.lockEngine.usedSeconds)
        } else {
            leaveLockedState()
        }
    }

    private fun enterLockedState(reason: LockReason, usedSeconds: Int) {
        if (!::lockOverlay.isInitialized) return
        if (!isLockApplied) {
            isLockApplied = true
            wasMutedBeforeLock = isStreamMusicMuted()
            // 按 5.2 顺序：回桌面 -> 显示遮罩 -> 静音
            performGlobalAction(GLOBAL_ACTION_HOME)
            if (::warningToast.isInitialized) warningToast.hide()
            lockOverlay.show(reason, usedSeconds)
            ensureMuted()
        } else {
            if (!lockOverlay.isShowing()) {
                performGlobalAction(GLOBAL_ACTION_HOME)
                lockOverlay.show(reason, usedSeconds)
            } else {
                lockOverlay.updateInfo(reason, usedSeconds)
            }
            ensureMuted()
        }
        mainHandler.removeCallbacks(selfCheckRunnable)
        mainHandler.postDelayed(selfCheckRunnable, SELF_CHECK_INTERVAL_MS)
    }

    private fun leaveLockedState() {
        mainHandler.removeCallbacks(selfCheckRunnable)
        if (!isLockApplied) return
        isLockApplied = false
        if (::lockOverlay.isInitialized) {
            lockOverlay.hide()
        }
        if (!wasMutedBeforeLock) {
            restoreUnmute()
        }
    }

    private fun isStreamMusicMuted(): Boolean {
        if (!::audioManager.isInitialized) return false
        return try {
            audioManager.isStreamMute(AudioManager.STREAM_MUSIC)
        } catch (_: Exception) {
            false
        }
    }

    private fun ensureMuted() {
        if (!::audioManager.isInitialized) return
        try {
            if (!audioManager.isStreamMute(AudioManager.STREAM_MUSIC)) {
                audioManager.adjustStreamVolume(AudioManager.STREAM_MUSIC, AudioManager.ADJUST_MUTE, 0)
            }
        } catch (e: Exception) {
            Log.w(TAG, "Failed to mute STREAM_MUSIC", e)
        }
    }

    private fun restoreUnmute() {
        if (!::audioManager.isInitialized) return
        try {
            audioManager.adjustStreamVolume(AudioManager.STREAM_MUSIC, AudioManager.ADJUST_UNMUTE, 0)
        } catch (e: Exception) {
            Log.w(TAG, "Failed to unmute STREAM_MUSIC", e)
        }
    }

    companion object {
        private const val TAG = "LockAccessibilitySvc"
        private const val SELF_CHECK_INTERVAL_MS = 3_000L

        @Volatile
        var isRunning: Boolean = false
            private set

        private val runningListeners = CopyOnWriteArrayList<(Boolean) -> Unit>()

        fun addRunningListener(listener: (Boolean) -> Unit) {
            runningListeners.addIfAbsent(listener)
        }

        fun removeRunningListener(listener: (Boolean) -> Unit) {
            runningListeners.remove(listener)
        }

        private fun setRunning(running: Boolean) {
            if (isRunning == running) return
            isRunning = running
            for (listener in runningListeners) {
                listener(running)
            }
        }
    }
}
