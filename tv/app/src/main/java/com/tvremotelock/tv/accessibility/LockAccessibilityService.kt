package com.tvremotelock.tv.accessibility

import android.accessibilityservice.AccessibilityService
import android.view.KeyEvent
import android.view.accessibility.AccessibilityEvent

/**
 * 无障碍服务：根据锁定引擎状态显示/移除遮罩、拦截按键、回桌面、静音。
 * 见 docs/implementation.md 5.4。
 */
class LockAccessibilityService : AccessibilityService() {
    private val keyInterceptor = KeyInterceptor()
    private lateinit var lockOverlay: LockOverlay
    private lateinit var warningToast: WarningToast

    override fun onServiceConnected() {
        super.onServiceConnected()
        lockOverlay = LockOverlay(this)
        warningToast = WarningToast(this)
        // TODO(阶段 1): 启动 CoreService，订阅 LockEngine 状态变化，锁定期间每 3 秒自检遮罩和静音
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        // TODO(阶段 1): 监听窗口状态变化（阶段 4 可扩展应用白名单与防卸载）
    }

    override fun onKeyEvent(event: KeyEvent?): Boolean {
        if (event == null) return false
        val isLocked = false // TODO(阶段 1): 从 LockEngine 读取当前锁定状态
        return keyInterceptor.shouldConsume(event, isLocked)
    }

    override fun onInterrupt() {
        // 无障碍服务中断回调
    }

    override fun onDestroy() {
        if (::lockOverlay.isInitialized) lockOverlay.hide()
        if (::warningToast.isInitialized) warningToast.hide()
        super.onDestroy()
    }
}
