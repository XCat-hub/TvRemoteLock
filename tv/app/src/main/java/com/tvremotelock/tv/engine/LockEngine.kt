package com.tvremotelock.tv.engine

/**
 * 锁定引擎：持有规则和当日用量，计算状态，是全应用唯一的状态来源。
 * 不依赖 Android，可用普通单元测试覆盖，见 docs/implementation.md 5.1、5.2。
 */
class LockEngine(
    initialRules: Rules = Rules(),
) {
    fun interface StateListener {
        fun onStateChanged(state: LockState, reason: LockReason?)
    }

    var rules: Rules = initialRules
        private set
    var manualLocked: Boolean = false
        private set
    var usedSeconds: Int = 0
        private set
    var bonusSeconds: Int = 0
        private set

    private val listeners = mutableListOf<StateListener>()

    fun addListener(listener: StateListener) {
        listeners.add(listener)
    }

    fun removeListener(listener: StateListener) {
        listeners.remove(listener)
    }

    /**
     * 按 5.2 顺序判定当前状态。
     * @param dayOfWeekIndex 0..6 对应周一到周日
     */
    fun evaluate(dayOfWeekIndex: Int): Pair<LockState, LockReason?> {
        if (!rules.enabled) return LockState.UNLOCKED to null
        if (manualLocked) return LockState.LOCKED to LockReason.MANUAL
        val limitMinutes = rules.dailyLimitMinutes.getOrNull(dayOfWeekIndex)
            ?: return LockState.UNLOCKED to null
        val remaining = limitMinutes * 60 + bonusSeconds - usedSeconds
        return when {
            remaining <= 0 -> LockState.LOCKED to LockReason.QUOTA
            remaining <= WARNING_THRESHOLD_SECONDS -> LockState.WARNING to null
            else -> LockState.UNLOCKED to null
        }
    }

    // TODO(阶段 1): 跨天归档、累加用量、加时补零规则、更新规则、手动锁定与解除、状态变化通知
    fun addUsageSeconds(deltaSeconds: Int) {
        if (deltaSeconds <= 0) return
        usedSeconds += deltaSeconds
    }

    fun addBonusMinutes(minutes: Int, dayOfWeekIndex: Int) {
        // TODO(阶段 1): 若加时前剩余为负，先补到 0 再加，见 5.2
        val limitMinutes = rules.dailyLimitMinutes.getOrNull(dayOfWeekIndex)
        if (limitMinutes != null) {
            val remaining = limitMinutes * 60 + bonusSeconds - usedSeconds
            if (remaining < 0) {
                bonusSeconds += -remaining
            }
        }
        bonusSeconds += minutes * 60
    }

    fun updateRules(newRules: Rules) {
        rules = newRules
    }

    fun setManualLock(locked: Boolean) {
        manualLocked = locked
    }

    companion object {
        const val WARNING_THRESHOLD_SECONDS = 5 * 60
    }
}
