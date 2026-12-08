package com.tvremotelock.tv.engine

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class LockEngineTest {
    @Test
    fun disabledMasterSwitchAlwaysUnlocks() {
        val engine = LockEngine(Rules(enabled = false, dailyLimitMinutes = List(7) { 0 }))
        engine.setManualLock(true)
        val (state, reason) = engine.evaluate(dayOfWeekIndex = 0)
        assertEquals(LockState.UNLOCKED, state)
        assertNull(reason)
    }

    @Test
    fun quotaWarningAndLock() {
        val engine = LockEngine(Rules(enabled = true, dailyLimitMinutes = List(7) { 10 }))
        assertEquals(LockState.UNLOCKED to null, engine.evaluate(0))

        engine.addUsageSeconds(6 * 60)
        assertEquals(LockState.WARNING to null, engine.evaluate(0))

        engine.addUsageSeconds(4 * 60)
        assertEquals(LockState.LOCKED to LockReason.QUOTA, engine.evaluate(0))
    }

    @Test
    fun bonusFromNegativeRemainingCoversDeficitFirst() {
        val engine = LockEngine(Rules(enabled = true, dailyLimitMinutes = List(7) { 10 }))
        engine.addUsageSeconds(15 * 60)
        engine.addBonusMinutes(5, dayOfWeekIndex = 0)
        // 补回 -5 分钟后再加 5 分钟，应剩余 5 分钟（WARNING，而非 LOCKED）
        assertEquals(LockState.WARNING to null, engine.evaluate(0))
    }
}
