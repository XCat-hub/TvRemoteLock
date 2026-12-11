package com.tvremotelock.tv.engine

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors

class FakeClock(
    var date: String = "2026-12-08",
    var timeMs: Long = 1796700000000L,
) : EngineClock {
    override fun currentTimeMs(): Long = timeMs
    override fun todayDate(): String = date
    override fun dayOfWeekIndex(): Int = SystemEngineClock.dayOfWeekIndexForDate(date)
}

class LockEngineTest {

    @Test
    fun priority1_disabledMasterSwitchAlwaysUnlocks() {
        val clock = FakeClock("2026-12-07") // Monday (0)
        val engine = LockEngine(
            initialRules = Rules(enabled = false, dailyLimitMinutes = List(7) { 0 }),
            clock = clock,
        )
        engine.setManualLock(true)
        assertEquals(LockState.UNLOCKED to null, engine.evaluate(0))
        assertEquals(LockState.UNLOCKED to null, engine.currentState())
    }

    @Test
    fun priority2_manualLockOverridesUnlimitedAndQuota() {
        val clock = FakeClock("2026-12-07")
        val engine = LockEngine(
            initialRules = Rules(enabled = true, dailyLimitMinutes = List(7) { null }),
            clock = clock,
        )
        engine.setManualLock(true)
        assertEquals(LockState.LOCKED to LockReason.MANUAL, engine.evaluate(0))

        engine.setManualLock(false)
        assertEquals(LockState.UNLOCKED to null, engine.evaluate(0))
    }

    @Test
    fun priority3_unlimitedDayIsUnlocked() {
        val clock = FakeClock("2026-12-07")
        val engine = LockEngine(
            initialRules = Rules(enabled = true, dailyLimitMinutes = listOf(null, 60, 60, 60, 60, 60, 60)),
            clock = clock,
        )
        engine.addUsageSeconds(10_000)
        assertEquals(LockState.UNLOCKED to null, engine.evaluate(0))
        val status = engine.buildStatus("Living Room TV", ProtectionStatus())
        assertNull(status.limitMinutes)
        assertNull(status.remainingSeconds)
    }

    @Test
    fun priority4to6_quotaUnlockedWarningAndLocked() {
        val clock = FakeClock("2026-12-07")
        val engine = LockEngine(
            initialRules = Rules(enabled = true, dailyLimitMinutes = List(7) { 10 }),
            clock = clock,
        )
        // Priority 6: remaining = 600s (> 300s) -> UNLOCKED
        assertEquals(LockState.UNLOCKED to null, engine.evaluate(0))

        // Priority 5: remaining = 300s (<= 300s) -> WARNING
        engine.addUsageSeconds(5 * 60)
        assertEquals(LockState.WARNING to null, engine.evaluate(0))

        // Priority 4: remaining = 0s (<= 0) -> LOCKED(QUOTA)
        engine.addUsageSeconds(5 * 60)
        assertEquals(LockState.LOCKED to LockReason.QUOTA, engine.evaluate(0))

        // 0-minute rule locks immediately
        engine.updateRules(Rules(enabled = true, dailyLimitMinutes = List(7) { 0 }))
        assertEquals(LockState.LOCKED to LockReason.QUOTA, engine.evaluate(0))
    }

    @Test
    fun bonusFromNegativeRemainingCoversDeficitFirst() {
        val clock = FakeClock("2026-12-07")
        val engine = LockEngine(
            initialRules = Rules(enabled = true, dailyLimitMinutes = List(7) { 10 }),
            clock = clock,
        )
        engine.addUsageSeconds(15 * 60) // raw remaining = -300s
        assertEquals(LockState.LOCKED to LockReason.QUOTA, engine.evaluate(0))

        engine.addBonusMinutes(5, dayOfWeekIndex = 0)
        // 补回 300s 亏空后再加 300s = 600s bonus -> 剩余正好 300s (WARNING)
        assertEquals(600, engine.bonusSeconds)
        assertEquals(LockState.WARNING to null, engine.evaluate(0))
        val status = engine.buildStatus("TV", ProtectionStatus())
        assertEquals(300, status.remainingSeconds)
    }

    @Test
    fun warningEventsFireAt5MinAnd1MinAndRetriggerAfterBonus() {
        val clock = FakeClock("2026-12-07")
        val engine = LockEngine(
            initialRules = Rules(enabled = true, dailyLimitMinutes = List(7) { 10 }),
            clock = clock,
        )
        val warnings = mutableListOf<Int>()
        engine.addWarningListener { warnings.add(it) }

        // 剩余 301s -> 不触发
        engine.addUsageSeconds(299)
        assertTrue(warnings.isEmpty())

        // 剩余 300s -> 触发 5 分钟提醒一次
        engine.addUsageSeconds(1)
        assertEquals(listOf(5), warnings)

        // 剩余 299s -> 同日不重复触发
        engine.addUsageSeconds(1)
        assertEquals(listOf(5), warnings)

        // 剩余 60s -> 触发 1 分钟提醒一次
        engine.addUsageSeconds(239)
        assertEquals(listOf(5, 1), warnings)

        // 剩余 59s -> 不重复触发
        engine.addUsageSeconds(1)
        assertEquals(listOf(5, 1), warnings)

        // 加时 10 分钟 -> 剩余 659s (>300s)，回落时可重新触发 5 分钟和 1 分钟
        engine.addBonusMinutes(10)
        assertEquals(listOf(5, 1), warnings)

        engine.addUsageSeconds(360) // 剩余 299s -> 重新触发 5 分钟
        assertEquals(listOf(5, 1, 5), warnings)

        engine.addUsageSeconds(240) // 剩余 59s -> 重新触发 1 分钟
        assertEquals(listOf(5, 1, 5, 1), warnings)
    }

    @Test
    fun dayRolloverArchivesHistoryResetsCountersKeepsManualLockAndCapsAt90Days() {
        val clock = FakeClock("2026-12-07") // Monday (index 0)
        val engine = LockEngine(
            initialRules = Rules(
                enabled = true,
                dailyLimitMinutes = listOf(60, 90, 60, 60, 60, 120, null),
            ),
            clock = clock,
        )
        engine.addUsageSeconds(1800)
        engine.addBonusMinutes(10)
        engine.setManualLock(true)

        // 跨天到周二 2026-12-08
        clock.date = "2026-12-08"
        val (state, reason) = engine.evaluateAndNotify()
        assertEquals(LockState.LOCKED, state)
        assertEquals(LockReason.MANUAL, reason) // 保留 manualLocked
        assertEquals(0, engine.usedSeconds)
        assertEquals(0, engine.bonusSeconds)
        assertEquals("2026-12-08", engine.currentDate)

        val history = engine.getHistory(30)
        assertEquals(1, history.size)
        assertEquals(
            HistoryEntry(
                date = "2026-12-07",
                usedSeconds = 1800,
                limitMinutes = 60,
                bonusSeconds = 600,
            ),
            history[0],
        )

        // 模拟连续 95 天跨天，验证历史最多保留 90 条且按日期倒序
        engine.setManualLock(false)
        for (i in 1..95) {
            val year = 2027
            val month = (i - 1) / 28 + 1
            val day = (i - 1) % 28 + 1
            clock.date = SystemEngineClock.formatDate(year, month, day)
            engine.addUsageSeconds(i * 10)
        }
        val allHistory = engine.getHistory(90)
        assertEquals(90, allHistory.size)
        for (idx in 0 until allHistory.size - 1) {
            assertTrue(allHistory[idx].date > allHistory[idx + 1].date)
        }
    }

    @Test
    fun stateListenerNotifiedOnlyOnActualStateChanges() {
        val clock = FakeClock("2026-12-07")
        val engine = LockEngine(
            initialRules = Rules(enabled = true, dailyLimitMinutes = List(7) { 10 }),
            clock = clock,
        )
        val events = mutableListOf<Pair<LockState, LockReason?>>()
        engine.addListener { s, r -> events.add(s to r) }

        engine.addUsageSeconds(60) // still UNLOCKED
        assertTrue(events.isEmpty())

        engine.addUsageSeconds(240) // -> WARNING
        engine.addUsageSeconds(10) // still WARNING
        engine.addUsageSeconds(290) // -> LOCKED(QUOTA)
        engine.addBonusMinutes(10) // -> UNLOCKED

        assertEquals(
            listOf(
                LockState.WARNING to null,
                LockState.LOCKED to LockReason.QUOTA,
                LockState.UNLOCKED to null,
            ),
            events,
        )
    }

    @Test
    fun threadSafetyUnderConcurrentAccess() {
        val clock = FakeClock("2026-12-07")
        val engine = LockEngine(
            initialRules = Rules(enabled = true, dailyLimitMinutes = List(7) { 1440 }),
            clock = clock,
        )
        val threads = 4
        val iterations = 500
        val executor = Executors.newFixedThreadPool(threads)
        val latch = CountDownLatch(threads)
        repeat(threads) {
            executor.submit {
                try {
                    repeat(iterations) {
                        engine.addUsageSeconds(1)
                        engine.buildStatus("TV", ProtectionStatus())
                    }
                } finally {
                    latch.countDown()
                }
            }
        }
        latch.await()
        executor.shutdown()
        assertEquals(threads * iterations, engine.usedSeconds)
        assertFalse(engine.manualLocked)
    }
}
