package com.tvremotelock.tv.ui

import android.app.Activity
import android.content.Intent
import android.graphics.Typeface
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import com.tvremotelock.tv.App
import com.tvremotelock.tv.R
import com.tvremotelock.tv.accessibility.LockAccessibilityService
import com.tvremotelock.tv.core.CoreService
import com.tvremotelock.tv.engine.LockReason
import com.tvremotelock.tv.engine.LockState
import com.tvremotelock.tv.lan.MdnsAdvertiser
import com.tvremotelock.tv.relay.RelayClient

/**
 * 首页：显示设备名、今日已用与剩余、当前锁定状态、防护状态（无障碍 / 自恢复）、
 * 局域网 IP:端口、外网连接状态，以及需 PIN 验证进入的“管理”入口。
 * 若未完成首次设置向导自动跳转到 SetupActivity。见 docs/implementation.md 5.9。
 */
class HomeActivity : Activity() {
    private lateinit var app: App
    private val handler = Handler(Looper.getMainLooper())

    private lateinit var deviceNameView: TextView
    private lateinit var dateView: TextView
    private lateinit var lockStateBadge: TextView
    private lateinit var usedValueView: TextView
    private lateinit var remainingValueView: TextView
    private lateinit var limitMetaView: TextView
    private lateinit var accessibilityValueView: TextView
    private lateinit var selfHealValueView: TextView
    private lateinit var lanValueView: TextView
    private lateinit var relayValueView: TextView
    private lateinit var enableProtectionBtn: Button
    private lateinit var manageBtn: Button

    private val refreshRunnable = object : Runnable {
        override fun run() {
            refreshUi()
            handler.postDelayed(this, 1_000L)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        app = application as App
        CoreService.start(this)

        if (!app.deviceRelayStore.setupCompleted || !app.authStore.hasPin()) {
            startActivity(Intent(this, SetupActivity::class.java))
            finish()
            return
        }

        buildUi()
        refreshUi()
    }

    override fun onResume() {
        super.onResume()
        if (!app.deviceRelayStore.setupCompleted || !app.authStore.hasPin()) {
            startActivity(Intent(this, SetupActivity::class.java))
            finish()
            return
        }
        refreshUi()
        handler.removeCallbacks(refreshRunnable)
        handler.postDelayed(refreshRunnable, 1_000L)
    }

    override fun onPause() {
        handler.removeCallbacks(refreshRunnable)
        super.onPause()
    }

    private fun buildUi() {
        val scroll = ScrollView(this).apply {
            setBackgroundColor(getColor(R.color.tv_bg))
            isFillViewport = true
        }

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(
                TvUiHelper.dp(context, 48),
                TvUiHelper.dp(context, 32),
                TvUiHelper.dp(context, 48),
                TvUiHelper.dp(context, 32),
            )
        }

        // Top header
        val header = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, 0, 0, TvUiHelper.dp(context, 20))
        }
        val titleCol = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        titleCol.addView(
            TvUiHelper.createLabel(
                this,
                getString(R.string.app_name),
                sp = 15f,
                colorRes = R.color.tv_accent_focused,
                bold = true,
            ),
        )
        deviceNameView = TvUiHelper.createLabel(
            this,
            "",
            sp = 28f,
            colorRes = R.color.tv_text_primary,
            bold = true,
        )
        titleCol.addView(deviceNameView)
        dateView = TvUiHelper.createLabel(this, "", sp = 14f, colorRes = R.color.tv_text_secondary)
        titleCol.addView(dateView)

        header.addView(
            titleCol,
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f),
        )
        lockStateBadge = TvUiHelper.createBadge(this, "", R.color.tv_success)
        header.addView(lockStateBadge)
        root.addView(header)

        // Two-column main content
        val columns = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
        }

        // Left: Usage & Quota card
        val usageCard = TvUiHelper.createCard(this)
        val metricsRow = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }

        val usedCol = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        usedCol.addView(
            TvUiHelper.createLabel(this, getString(R.string.home_today_used), sp = 15f),
        )
        usedValueView = TextView(this).apply {
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 32f)
            setTextColor(getColor(R.color.tv_text_primary))
            typeface = Typeface.DEFAULT_BOLD
            setPadding(0, TvUiHelper.dp(context, 6), 0, 0)
        }
        usedCol.addView(usedValueView)
        metricsRow.addView(
            usedCol,
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f),
        )

        val remCol = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        remCol.addView(
            TvUiHelper.createLabel(this, getString(R.string.home_today_remaining), sp = 15f),
        )
        remainingValueView = TextView(this).apply {
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 32f)
            setTextColor(getColor(R.color.tv_accent_focused))
            typeface = Typeface.DEFAULT_BOLD
            setPadding(0, TvUiHelper.dp(context, 6), 0, 0)
        }
        remCol.addView(remainingValueView)
        metricsRow.addView(
            remCol,
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f),
        )
        usageCard.addView(metricsRow)

        limitMetaView = TvUiHelper.createLabel(
            this,
            "",
            sp = 15f,
            colorRes = R.color.tv_text_secondary,
        ).apply {
            setPadding(0, TvUiHelper.dp(context, 18), 0, 0)
        }
        usageCard.addView(limitMetaView)

        columns.addView(
            usageCard,
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.MATCH_PARENT, 1f).apply {
                marginEnd = TvUiHelper.dp(this@HomeActivity, 16)
            },
        )

        // Right: Protection & Network card
        val infoCard = TvUiHelper.createCard(this)
        infoCard.addView(
            TvUiHelper.createLabel(
                this,
                getString(R.string.home_section_protection),
                sp = 18f,
                colorRes = R.color.tv_text_primary,
                bold = true,
            ).apply { setPadding(0, 0, 0, TvUiHelper.dp(context, 12)) },
        )

        accessibilityValueView = addInfoRow(infoCard, getString(R.string.home_accessibility_label))
        selfHealValueView = addInfoRow(infoCard, getString(R.string.home_self_heal_label))
        lanValueView = addInfoRow(infoCard, getString(R.string.home_lan_label), mono = true)
        relayValueView = addInfoRow(infoCard, getString(R.string.home_relay_label))

        columns.addView(
            infoCard,
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.MATCH_PARENT, 1f),
        )

        root.addView(
            columns,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT,
            ),
        )

        // Bottom actions
        val actionsRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.END
            setPadding(0, TvUiHelper.dp(context, 24), 0, 0)
        }

        enableProtectionBtn = TvUiHelper.createButton(
            this,
            getString(R.string.home_btn_enable_protection),
            primary = false,
        ) {
            TvUiHelper.openAccessibilitySettings(this)
        }
        actionsRow.addView(
            enableProtectionBtn,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT,
            ).apply {
                marginEnd = TvUiHelper.dp(this@HomeActivity, 12)
            },
        )

        manageBtn = TvUiHelper.createButton(
            this,
            getString(R.string.home_btn_manage),
            primary = true,
        ) {
            PinInputDialog(this).showVerify(
                authService = app.authStore,
                onSuccess = {
                    startActivity(Intent(this, ManageActivity::class.java))
                },
            )
        }
        actionsRow.addView(manageBtn)
        root.addView(actionsRow)

        scroll.addView(root)
        setContentView(scroll)
        manageBtn.post { manageBtn.requestFocus() }
    }

    private fun addInfoRow(parent: LinearLayout, label: String, mono: Boolean = false): TextView {
        val row = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(0, TvUiHelper.dp(context, 6), 0, TvUiHelper.dp(context, 6))
        }
        row.addView(TvUiHelper.createLabel(this, label, sp = 13f, colorRes = R.color.tv_text_secondary))
        val valueTv = TvUiHelper.createLabel(
            this,
            "",
            sp = 16f,
            colorRes = R.color.tv_text_primary,
            bold = true,
        ).apply {
            if (mono) typeface = Typeface.MONOSPACE
        }
        row.addView(valueTv)
        parent.addView(row)
        return valueTv
    }

    private fun refreshUi() {
        if (!::deviceNameView.isInitialized) return
        val status = app.lockEngine.buildStatus(
            deviceName = app.deviceRelayStore.deviceName,
            protection = app.deviceInfoProvider.protectionStatus(),
        )

        deviceNameView.text = status.deviceName
        dateView.text = status.date

        when {
            !status.enabled -> {
                lockStateBadge.text = getString(R.string.status_paused)
                lockStateBadge.setBackgroundColor(getColor(R.color.tv_border))
            }
            status.state == LockState.LOCKED && status.lockReason == LockReason.MANUAL -> {
                lockStateBadge.text = getString(R.string.status_locked_manual)
                lockStateBadge.setBackgroundColor(getColor(R.color.tv_danger))
            }
            status.state == LockState.LOCKED -> {
                lockStateBadge.text = getString(R.string.status_locked_quota)
                lockStateBadge.setBackgroundColor(getColor(R.color.tv_danger))
            }
            status.state == LockState.WARNING -> {
                lockStateBadge.text = getString(R.string.status_warning)
                lockStateBadge.setBackgroundColor(getColor(R.color.tv_warning))
            }
            else -> {
                lockStateBadge.text = getString(R.string.status_unlocked)
                lockStateBadge.setBackgroundColor(getColor(R.color.tv_success))
            }
        }

        usedValueView.text = TvUiHelper.formatSeconds(this, status.usedSeconds)
        remainingValueView.text = if (status.remainingSeconds == null) {
            getString(R.string.unlimited)
        } else {
            TvUiHelper.formatSeconds(this, status.remainingSeconds)
        }

        val limitStr = if (status.limitMinutes == null) {
            getString(R.string.unlimited)
        } else {
            TvUiHelper.formatMinutes(this, status.limitMinutes)
        }
        val metaParts = mutableListOf(getString(R.string.home_daily_limit, limitStr))
        if (status.bonusSeconds > 0) {
            metaParts.add(
                getString(
                    R.string.home_bonus_today,
                    TvUiHelper.formatSeconds(this, status.bonusSeconds),
                ),
            )
        }
        limitMetaView.text = metaParts.joinToString("  ·  ")

        val accRunning = LockAccessibilityService.isRunning
        accessibilityValueView.text = if (accRunning) {
            getString(R.string.home_accessibility_active)
        } else {
            getString(R.string.home_accessibility_inactive)
        }
        accessibilityValueView.setTextColor(
            getColor(if (accRunning) R.color.tv_success else R.color.tv_danger),
        )
        enableProtectionBtn.visibility = if (accRunning) View.GONE else View.VISIBLE

        val selfHeal = status.protection.selfHeal
        selfHealValueView.text = if (selfHeal) {
            getString(R.string.home_self_heal_granted)
        } else {
            getString(R.string.home_self_heal_not_granted)
        }
        selfHealValueView.setTextColor(
            getColor(if (selfHeal) R.color.tv_success else R.color.tv_text_secondary),
        )

        val ip = MdnsAdvertiser.getLocalIpv4Address()
        val port = app.lanPort
        lanValueView.text = when {
            ip == null -> getString(R.string.home_lan_no_network)
            port <= 0 -> getString(R.string.home_lan_starting)
            else -> "$ip:$port"
        }

        relayValueView.text = formatRelayStatus()
    }

    private fun formatRelayStatus(): String {
        if (!app.deviceRelayStore.relayEnabled) {
            return getString(R.string.home_relay_disabled)
        }
        return when (app.relayClient.connectionState) {
            RelayClient.ConnectionState.DISABLED -> getString(R.string.home_relay_disabled)
            RelayClient.ConnectionState.CONNECTING -> getString(R.string.home_relay_connecting)
            RelayClient.ConnectionState.CONNECTED -> {
                val mask = app.deviceRelayStore.accountMask
                if (app.deviceRelayStore.isBound && !mask.isNullOrBlank()) {
                    getString(R.string.home_relay_connected_bound, mask)
                } else {
                    getString(R.string.home_relay_connected_unbound)
                }
            }
            RelayClient.ConnectionState.DISCONNECTED -> getString(R.string.home_relay_disconnected)
            RelayClient.ConnectionState.AUTH_ERROR ->
                getString(R.string.home_relay_auth_error, app.relayClient.lastErrorReason ?: "error")
        }
    }
}
