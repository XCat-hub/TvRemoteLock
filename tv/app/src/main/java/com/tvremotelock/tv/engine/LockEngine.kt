package com.tvremotelock.tv.engine

import java.util.concurrent.CopyOnWriteArrayList

/**
 * 锁定引擎：持有规则和当日用量，计算状态，是全应用唯一的状态来源。
 * 不依赖 Android，线程安全，可用普通单元测试覆盖，见 docs/implementation.md 5.1、5.2。
 */
class LockEngine(
    initialRules: Rules = Rules(),
    private val clock: EngineClock = SystemEngineClock,
    initialSnapshot: EngineSnapshot? = null,
) {
    fun interface StateListener {
        fun onStateChanged(state: LockState, reason: LockReason?)
    }

    fun interface WarningListener {
        fun onWarning(minutesLeft: Int)
    }

    fun interface PersistListener {
        fun onPersistNeeded(snapshot: EngineSnapshot)
    }

    private val lock = Any()

    private var _rules: Rules = initialSnapshot?.rules ?: initialRules
    private var _manualLocked: Boolean = initialSnapshot?.manualLocked ?: false
    private var _currentDate: String =
        initialSnapshot?.date?.takeIf { it.isNotBlank() } ?: clock.todayDate()
    private var _usedSeconds: Int = (initialSnapshot?.usedSeconds ?: 0).coerceAtLeast(0)
    private var _bonusSeconds: Int = (initialSnapshot?.bonusSeconds ?: 0).coerceAtLeast(0)
    private val _history: MutableList<HistoryEntry> =
        (initialSnapshot?.history ?: emptyList())
            .sortedByDescending { it.date }
            .distinctBy { it.date }
            .take(MAX_HISTORY_DAYS)
            .toMutableList()

    private var lastNotifiedState: Pair<LockState, LockReason?>
    private var warned5Min: Boolean = false
    private var warned1Min: Boolean = false

    private val stateListeners = CopyOnWriteArrayList<StateListener>()
    private val warningListeners = CopyOnWriteArrayList<WarningListener>()
    private val persistListeners = CopyOnWriteArrayList<PersistListener>()

    init {
        synchronized(lock) {
            checkDayRolloverLocked()
            val dayIdx = clock.dayOfWeekIndex()
            lastNotifiedState = evaluateLocked(dayIdx)
            val rawRem = rawRemainingLocked(dayIdx)
            if (initialSnapshot != null && rawRem != null && _rules.enabled && !_manualLocked) {
                warned5Min = rawRem <= WARNING_5_MIN_SECONDS
                warned1Min = rawRem <= WARNING_1_MIN_SECONDS
            }
        }
    }

    val rules: Rules
        get() = synchronized(lock) { _rules }

    val manualLocked: Boolean
        get() = synchronized(lock) { _manualLocked }

    val currentDate: String
        get() = synchronized(lock) { _currentDate }

    val usedSeconds: Int
        get() = synchronized(lock) { _usedSeconds }

    val bonusSeconds: Int
        get() = synchronized(lock) { _bonusSeconds }

    fun addListener(listener: StateListener) {
        stateListeners.addIfAbsent(listener)
    }

    fun removeListener(listener: StateListener) {
        stateListeners.remove(listener)
    }

    fun addWarningListener(listener: WarningListener) {
        warningListeners.addIfAbsent(listener)
    }

    fun removeWarningListener(listener: WarningListener) {
        warningListeners.remove(listener)
    }

    fun addPersistListener(listener: PersistListener) {
        persistListeners.addIfAbsent(listener)
    }

    fun removePersistListener(listener: PersistListener) {
        persistListeners.remove(listener)
    }

    /**
     * 按 5.2 顺序判定指定星期下标下的状态（纯计算，不触发副作用）。
     * @param dayOfWeekIndex 0..6 对应周一到周日
     */
    fun evaluate(dayOfWeekIndex: Int): Pair<LockState, LockReason?> = synchronized(lock) {
        evaluateLocked(dayOfWeekIndex)
    }

    /**
     * 检查跨天并重新判定当前状态；如有状态变化或提醒事件或跨天，触发对应回调。
     */
    fun evaluateAndNotify(): Pair<LockState, LockReason?> {
        var stateChanged: Pair<LockState, LockReason?>? = null
        var warningMinutes: Int? = null
        var persistSnapshot: EngineSnapshot? = null
        val current: Pair<LockState, LockReason?>

        synchronized(lock) {
            val rolledOver = checkDayRolloverLocked()
            val dayIdx = clock.dayOfWeekIndex()
            current = evaluateLocked(dayIdx)
            if (current != lastNotifiedState) {
                lastNotifiedState = current
                stateChanged = current
                if (current.first == LockState.LOCKED) {
                    persistSnapshot = snapshotLocked()
                }
            }
            if (rolledOver) {
                persistSnapshot = snapshotLocked()
            }
            warningMinutes = checkWarningLocked(dayIdx)
        }

        dispatchCallbacks(stateChanged, warningMinutes, persistSnapshot)
        return current
    }

    fun currentState(): Pair<LockState, LockReason?> = evaluateAndNotify()

    /**
     * 累加观看秒数，并检查跨天、状态变化与到时提醒。
     */
    fun addUsageSeconds(deltaSeconds: Int): Pair<LockState, LockReason?> {
        var stateChanged: Pair<LockState, LockReason?>? = null
        var warningMinutes: Int? = null
        var persistSnapshot: EngineSnapshot? = null
        val current: Pair<LockState, LockReason?>

        synchronized(lock) {
            val rolledOver = checkDayRolloverLocked()
            if (deltaSeconds > 0) {
                _usedSeconds += deltaSeconds
            }
            val dayIdx = clock.dayOfWeekIndex()
            current = evaluateLocked(dayIdx)
            if (current != lastNotifiedState) {
                lastNotifiedState = current
                stateChanged = current
                if (current.first == LockState.LOCKED) {
                    persistSnapshot = snapshotLocked()
                }
            }
            if (rolledOver) {
                persistSnapshot = snapshotLocked()
            }
            warningMinutes = checkWarningLocked(dayIdx)
        }

        dispatchCallbacks(stateChanged, warningMinutes, persistSnapshot)
        return current
    }

    /**
     * 当日加时（分钟）。若加时前剩余为负，先补到 0 再加，保证能看满所加分钟数。
     */
    fun addBonusMinutes(
        minutes: Int,
        dayOfWeekIndex: Int? = null,
    ): Pair<LockState, LockReason?> {
        require(minutes > 0) { "Bonus minutes must be positive" }
        var stateChanged: Pair<LockState, LockReason?>? = null
        var warningMinutes: Int? = null
        var persistSnapshot: EngineSnapshot? = null
        val current: Pair<LockState, LockReason?>

        synchronized(lock) {
            checkDayRolloverLocked()
            val dayIdx = dayOfWeekIndex ?: clock.dayOfWeekIndex()
            val limitMinutes = _rules.dailyLimitMinutes.getOrNull(dayIdx)
            if (limitMinutes != null) {
                val rawRemaining = limitMinutes * 60 + _bonusSeconds - _usedSeconds
                if (rawRemaining < 0) {
                    _bonusSeconds += -rawRemaining
                }
            }
            _bonusSeconds += minutes * 60

            // 若加时后剩余重新高于阈值，允许再次回落时重新触发提醒
            val newRaw = rawRemainingLocked(dayIdx)
            if (newRaw != null) {
                if (newRaw > WARNING_5_MIN_SECONDS) {
                    warned5Min = false
                    warned1Min = false
                } else if (newRaw > WARNING_1_MIN_SECONDS) {
                    warned1Min = false
                }
            }

            current = evaluateLocked(dayIdx)
            if (current != lastNotifiedState) {
                lastNotifiedState = current
                stateChanged = current
            }
            warningMinutes = checkWarningLocked(dayIdx)
            persistSnapshot = snapshotLocked()
        }

        dispatchCallbacks(stateChanged, warningMinutes, persistSnapshot)
        return current
    }

    fun updateRules(newRules: Rules): Pair<LockState, LockReason?> {
        require(newRules.dailyLimitMinutes.size == 7) { "dailyLimitMinutes must have length 7" }
        var stateChanged: Pair<LockState, LockReason?>? = null
        var warningMinutes: Int? = null
        var persistSnapshot: EngineSnapshot? = null
        val current: Pair<LockState, LockReason?>

        synchronized(lock) {
            checkDayRolloverLocked()
            _rules = newRules.copy(dailyLimitMinutes = newRules.dailyLimitMinutes.toList())
            val dayIdx = clock.dayOfWeekIndex()

            val newRaw = rawRemainingLocked(dayIdx)
            if (newRaw == null || newRaw > WARNING_5_MIN_SECONDS) {
                warned5Min = false
                warned1Min = false
            } else if (newRaw > WARNING_1_MIN_SECONDS) {
                warned1Min = false
            }

            current = evaluateLocked(dayIdx)
            if (current != lastNotifiedState) {
                lastNotifiedState = current
                stateChanged = current
            }
            warningMinutes = checkWarningLocked(dayIdx)
            persistSnapshot = snapshotLocked()
        }

        dispatchCallbacks(stateChanged, warningMinutes, persistSnapshot)
        return current
    }

    fun setManualLock(locked: Boolean): Pair<LockState, LockReason?> {
        var stateChanged: Pair<LockState, LockReason?>? = null
        var warningMinutes: Int? = null
        var persistSnapshot: EngineSnapshot? = null
        val current: Pair<LockState, LockReason?>

        synchronized(lock) {
            checkDayRolloverLocked()
            _manualLocked = locked
            val dayIdx = clock.dayOfWeekIndex()
            current = evaluateLocked(dayIdx)
            if (current != lastNotifiedState) {
                lastNotifiedState = current
                stateChanged = current
            }
            warningMinutes = checkWarningLocked(dayIdx)
            persistSnapshot = snapshotLocked()
        }

        dispatchCallbacks(stateChanged, warningMinutes, persistSnapshot)
        return current
    }

    fun buildStatus(
        deviceName: String,
        protection: ProtectionStatus,
    ): TvStatus {
        var stateChanged: Pair<LockState, LockReason?>? = null
        var persistSnapshot: EngineSnapshot? = null
        val status: TvStatus

        synchronized(lock) {
            val rolledOver = checkDayRolloverLocked()
            val dayIdx = clock.dayOfWeekIndex()
            val eval = evaluateLocked(dayIdx)
            if (eval != lastNotifiedState) {
                lastNotifiedState = eval
                stateChanged = eval
            }
            if (rolledOver) {
                persistSnapshot = snapshotLocked()
            }
            val limitMinutes = _rules.dailyLimitMinutes.getOrNull(dayIdx)
            val remainingSeconds = rawRemainingLocked(dayIdx)?.coerceAtLeast(0)
            status = TvStatus(
                date = _currentDate,
                enabled = _rules.enabled,
                limitMinutes = limitMinutes,
                usedSeconds = _usedSeconds,
                bonusSeconds = _bonusSeconds,
                remainingSeconds = remainingSeconds,
                state = eval.first,
                lockReason = eval.second,
                protection = protection,
                deviceName = deviceName,
                deviceTimeMs = clock.currentTimeMs(),
            )
        }

        dispatchCallbacks(stateChanged, null, persistSnapshot)
        return status
    }

    fun getHistory(days: Int = 30): List<HistoryEntry> {
        var stateChanged: Pair<LockState, LockReason?>? = null
        var persistSnapshot: EngineSnapshot? = null
        val result: List<HistoryEntry>

        synchronized(lock) {
            val rolledOver = checkDayRolloverLocked()
            if (rolledOver) {
                val dayIdx = clock.dayOfWeekIndex()
                val eval = evaluateLocked(dayIdx)
                if (eval != lastNotifiedState) {
                    lastNotifiedState = eval
                    stateChanged = eval
                }
                persistSnapshot = snapshotLocked()
            }
            result = _history.take(days.coerceIn(1, MAX_HISTORY_DAYS))
        }

        dispatchCallbacks(stateChanged, null, persistSnapshot)
        return result
    }

    fun snapshot(): EngineSnapshot = synchronized(lock) {
        snapshotLocked()
    }

    private fun snapshotLocked(): EngineSnapshot = EngineSnapshot(
        rules = _rules.copy(dailyLimitMinutes = _rules.dailyLimitMinutes.toList()),
        manualLocked = _manualLocked,
        date = _currentDate,
        usedSeconds = _usedSeconds,
        bonusSeconds = _bonusSeconds,
        history = _history.toList(),
    )

    private fun checkDayRolloverLocked(): Boolean {
        val today = clock.todayDate()
        if (today == _currentDate) return false

        if (_currentDate.isNotBlank()) {
            val prevDayIdx = SystemEngineClock.dayOfWeekIndexForDate(_currentDate)
            val prevLimit = _rules.dailyLimitMinutes.getOrNull(prevDayIdx)
            val archived = HistoryEntry(
                date = _currentDate,
                usedSeconds = _usedSeconds,
                limitMinutes = prevLimit,
                bonusSeconds = _bonusSeconds,
            )
            _history.removeAll { it.date == archived.date }
            _history.add(0, archived)
            _history.sortByDescending { it.date }
            while (_history.size > MAX_HISTORY_DAYS) {
                _history.removeAt(_history.lastIndex)
            }
        }

        _currentDate = today
        _usedSeconds = 0
        _bonusSeconds = 0
        warned5Min = false
        warned1Min = false
        // manualLocked 按 5.2 规定跨天保留
        return true
    }

    private fun rawRemainingLocked(dayOfWeekIndex: Int): Int? {
        val limitMinutes = _rules.dailyLimitMinutes.getOrNull(dayOfWeekIndex) ?: return null
        return limitMinutes * 60 + _bonusSeconds - _usedSeconds
    }

    private fun evaluateLocked(dayOfWeekIndex: Int): Pair<LockState, LockReason?> {
        if (!_rules.enabled) return LockState.UNLOCKED to null
        if (_manualLocked) return LockState.LOCKED to LockReason.MANUAL
        val rawRemaining = rawRemainingLocked(dayOfWeekIndex)
            ?: return LockState.UNLOCKED to null
        return when {
            rawRemaining <= 0 -> LockState.LOCKED to LockReason.QUOTA
            rawRemaining <= WARNING_THRESHOLD_SECONDS -> LockState.WARNING to null
            else -> LockState.UNLOCKED to null
        }
    }

    private fun checkWarningLocked(dayOfWeekIndex: Int): Int? {
        if (!_rules.enabled || _manualLocked) return null
        val rawRemaining = rawRemainingLocked(dayOfWeekIndex) ?: return null
        if (rawRemaining <= 0) return null

        if (rawRemaining > WARNING_5_MIN_SECONDS) {
            warned5Min = false
            warned1Min = false
            return null
        }

        if (rawRemaining <= WARNING_1_MIN_SECONDS) {
            if (!warned1Min) {
                warned1Min = true
                warned5Min = true
                return 1
            }
            return null
        }

        // rawRemaining in 61..300
        warned1Min = false
        if (!warned5Min) {
            warned5Min = true
            return 5
        }
        return null
    }

    private fun dispatchCallbacks(
        stateChanged: Pair<LockState, LockReason?>?,
        warningMinutes: Int?,
        persistSnapshot: EngineSnapshot?,
    ) {
        if (persistSnapshot != null) {
            for (listener in persistListeners) {
                listener.onPersistNeeded(persistSnapshot)
            }
        }
        if (stateChanged != null) {
            for (listener in stateListeners) {
                listener.onStateChanged(stateChanged.first, stateChanged.second)
            }
        }
        if (warningMinutes != null) {
            for (listener in warningListeners) {
                listener.onWarning(warningMinutes)
            }
        }
    }

    companion object {
        const val WARNING_5_MIN_SECONDS = 5 * 60
        const val WARNING_1_MIN_SECONDS = 1 * 60
        const val WARNING_THRESHOLD_SECONDS = WARNING_5_MIN_SECONDS
        const val MAX_HISTORY_DAYS = 90
    }
}
