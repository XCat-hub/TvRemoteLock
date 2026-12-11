package com.tvremotelock.tv.ui

import android.app.Activity
import android.app.AlertDialog
import android.graphics.Typeface
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.InputType
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import com.tvremotelock.tv.App
import com.tvremotelock.tv.R
import com.tvremotelock.tv.accessibility.LockAccessibilityService
import com.tvremotelock.tv.command.PinVerifyResult
import com.tvremotelock.tv.core.CoreService
import com.tvremotelock.tv.relay.RelayClient
import java.util.Locale

/**
 * 管理界面（进入前需通过 PIN 验证）：
 * 修改 PIN、修改设备名、外网控制开关、申请并显示 6 位绑定码（带倒计时）、
 * 已绑定账号掩码及本地重置/重连、服务端地址设置、一键跳转无障碍设置与 ADB 自恢复命令。
 * 见 docs/implementation.md 5.9。
 */
class ManageActivity : Activity() {
    private lateinit var app: App
    private val handler = Handler(Looper.getMainLooper())

    private lateinit var deviceNameValueView: TextView
    private lateinit var relayStateValueView: TextView
    private lateinit var relayToggleBtn: Button
    private lateinit var bindingCard: LinearLayout
    private lateinit var bindingStatusView: TextView
    private lateinit var bindCodeDisplayView: TextView
    private lateinit var bindCodeCountdownView: TextView
    private lateinit var getBindCodeBtn: Button
    private lateinit var reconnectRelayBtn: Button
    private lateinit var clearLocalBindBtn: Button
    private lateinit var serverUrlValueView: TextView
    private lateinit var protectionValueView: TextView

    private var activeBindCode: RelayClient.BindCodeInfo? = null
    private var waitingForBindCode: Boolean = false

    private val relayListener = object : RelayClient.Listener {
        override fun onConnectionStateChanged(
            state: RelayClient.ConnectionState,
            errorReason: String?,
        ) {
            handler.post { refreshUi() }
        }

        override fun onBindCodeReceived(bindCode: RelayClient.BindCodeInfo) {
            handler.post {
                waitingForBindCode = false
                activeBindCode = bindCode
                refreshUi()
            }
        }

        override fun onBindingChanged(bound: Boolean, accountMask: String?) {
            handler.post {
                if (bound) {
                    activeBindCode = null
                    waitingForBindCode = false
                }
                refreshUi()
            }
        }
    }

    private val tickerRunnable = object : Runnable {
        override fun run() {
            refreshUi()
            handler.postDelayed(this, 1_000L)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        app = application as App
        activeBindCode = app.relayClient.lastBindCode

        buildUi()
        refreshUi()
    }

    override fun onResume() {
        super.onResume()
        app.relayClient.addListener(relayListener)
        refreshUi()
        handler.removeCallbacks(tickerRunnable)
        handler.postDelayed(tickerRunnable, 1_000L)
    }

    override fun onPause() {
        handler.removeCallbacks(tickerRunnable)
        app.relayClient.removeListener(relayListener)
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
                TvUiHelper.dp(context, 28),
                TvUiHelper.dp(context, 48),
                TvUiHelper.dp(context, 36),
            )
        }

        // Header
        val header = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, 0, 0, TvUiHelper.dp(context, 18))
        }
        header.addView(
            TvUiHelper.createLabel(
                this,
                getString(R.string.manage_title),
                sp = 28f,
                colorRes = R.color.tv_text_primary,
                bold = true,
            ),
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f),
        )
        val backBtn = TvUiHelper.createButton(this, getString(R.string.btn_back)) { finish() }
        header.addView(backBtn)
        root.addView(header)

        // 1. Change PIN
        val changePinRow = createActionRow(
            title = getString(R.string.manage_change_pin),
            subtitle = getString(R.string.manage_change_pin_desc),
            buttonText = getString(R.string.manage_change_pin),
        ) {
            startChangePinFlow()
        }
        root.addView(changePinRow, rowLayoutParams())

        // 2. Device Name
        val namePair = createValueActionRow(
            title = getString(R.string.manage_device_name),
            buttonText = getString(R.string.btn_save).let { getString(R.string.manage_device_name) },
        ) {
            showEditTextDialog(
                title = getString(R.string.manage_device_name),
                hint = getString(R.string.manage_device_name_hint),
                initialValue = app.deviceRelayStore.deviceName,
            ) { newName ->
                app.deviceRelayStore.deviceName = newName
                refreshUi()
            }
        }
        deviceNameValueView = namePair.second
        root.addView(namePair.first, rowLayoutParams())

        // 3. Remote Control (Relay) Toggle
        val relayCard = TvUiHelper.createCard(this)
        val relayTopRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        val relayTextCol = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        relayTextCol.addView(
            TvUiHelper.createLabel(
                this,
                getString(R.string.manage_relay_toggle),
                sp = 18f,
                colorRes = R.color.tv_text_primary,
                bold = true,
            ),
        )
        relayTextCol.addView(
            TvUiHelper.createLabel(
                this,
                getString(R.string.manage_relay_toggle_desc),
                sp = 14f,
                colorRes = R.color.tv_text_secondary,
            ),
        )
        relayStateValueView = TvUiHelper.createLabel(
            this,
            "",
            sp = 15f,
            colorRes = R.color.tv_accent_focused,
            bold = true,
        ).apply { setPadding(0, TvUiHelper.dp(context, 6), 0, 0) }
        relayTextCol.addView(relayStateValueView)

        relayTopRow.addView(
            relayTextCol,
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f),
        )
        relayToggleBtn = TvUiHelper.createButton(this, "", primary = true) {
            val nextEnabled = !app.deviceRelayStore.relayEnabled
            app.deviceRelayStore.relayEnabled = nextEnabled
            if (!nextEnabled) {
                activeBindCode = null
                waitingForBindCode = false
            }
            refreshUi()
        }
        relayTopRow.addView(relayToggleBtn)
        relayCard.addView(relayTopRow)
        root.addView(relayCard, rowLayoutParams())

        // 4. Binding & Bind Code section (visible when relay enabled)
        bindingCard = TvUiHelper.createCard(this)
        bindingCard.addView(
            TvUiHelper.createLabel(
                this,
                getString(R.string.manage_binding_title),
                sp = 18f,
                colorRes = R.color.tv_text_primary,
                bold = true,
            ),
        )
        bindingStatusView = TvUiHelper.createLabel(
            this,
            "",
            sp = 16f,
            colorRes = R.color.tv_text_secondary,
        ).apply { setPadding(0, TvUiHelper.dp(context, 6), 0, TvUiHelper.dp(context, 8)) }
        bindingCard.addView(bindingStatusView)

        bindCodeDisplayView = TextView(this).apply {
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 36f)
            setTextColor(getColor(R.color.tv_accent_focused))
            typeface = Typeface.MONOSPACE
            gravity = Gravity.CENTER
            visibility = View.GONE
            setPadding(0, TvUiHelper.dp(context, 8), 0, TvUiHelper.dp(context, 4))
        }
        bindingCard.addView(bindCodeDisplayView)

        bindCodeCountdownView = TvUiHelper.createLabel(
            this,
            "",
            sp = 14f,
            colorRes = R.color.tv_text_secondary,
        ).apply {
            gravity = Gravity.CENTER
            visibility = View.GONE
            setPadding(0, 0, 0, TvUiHelper.dp(context, 12))
        }
        bindingCard.addView(bindCodeCountdownView)

        val bindActions = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setPadding(0, TvUiHelper.dp(context, 8), 0, 0)
        }
        val gap = TvUiHelper.dp(this, 10)

        getBindCodeBtn = TvUiHelper.createButton(
            this,
            getString(R.string.manage_btn_get_bind_code),
            primary = true,
        ) {
            waitingForBindCode = true
            activeBindCode = null
            app.relayClient.requestBindCode()
            refreshUi()
        }
        bindActions.addView(
            getBindCodeBtn,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT,
            ).apply { marginEnd = gap },
        )

        reconnectRelayBtn = TvUiHelper.createButton(
            this,
            getString(R.string.manage_btn_reconnect_relay),
        ) {
            app.relayClient.reconnectNow()
            refreshUi()
        }
        bindActions.addView(
            reconnectRelayBtn,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT,
            ).apply { marginEnd = gap },
        )

        clearLocalBindBtn = TvUiHelper.createButton(
            this,
            getString(R.string.manage_btn_clear_local_bind),
        ) {
            app.deviceRelayStore.updateBindingState(false, null)
            activeBindCode = null
            app.relayClient.reconnectNow()
            refreshUi()
        }
        bindActions.addView(clearLocalBindBtn)
        bindingCard.addView(bindActions)

        bindingCard.addView(
            TvUiHelper.createLabel(
                this,
                getString(R.string.manage_unbind_hint),
                sp = 13f,
                colorRes = R.color.tv_text_secondary,
            ).apply { setPadding(0, TvUiHelper.dp(context, 10), 0, 0) },
        )
        root.addView(bindingCard, rowLayoutParams())

        // 5. Server URL
        val serverPair = createValueActionRow(
            title = getString(R.string.manage_server_url),
            buttonText = getString(R.string.manage_server_url),
        ) {
            showEditTextDialog(
                title = getString(R.string.manage_server_url),
                hint = getString(R.string.manage_server_url_hint),
                initialValue = app.deviceRelayStore.serverUrl,
            ) { newUrl ->
                val trimmed = newUrl.trim()
                if (!trimmed.startsWith("https://", ignoreCase = true) &&
                    !trimmed.startsWith("http://", ignoreCase = true)
                ) {
                    Toast.makeText(this, R.string.manage_server_url_invalid, Toast.LENGTH_LONG).show()
                } else {
                    app.deviceRelayStore.serverUrl = trimmed
                    activeBindCode = null
                    refreshUi()
                }
            }
        }
        serverUrlValueView = serverPair.second
        root.addView(serverPair.first, rowLayoutParams())

        // 6. Accessibility & ADB Self-Heal
        val protectionCard = TvUiHelper.createCard(this)
        val protHeader = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        val protCol = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        protCol.addView(
            TvUiHelper.createLabel(
                this,
                getString(R.string.manage_protection_title),
                sp = 18f,
                colorRes = R.color.tv_text_primary,
                bold = true,
            ),
        )
        protectionValueView = TvUiHelper.createLabel(
            this,
            "",
            sp = 15f,
            colorRes = R.color.tv_text_secondary,
        ).apply { setPadding(0, TvUiHelper.dp(context, 4), 0, 0) }
        protCol.addView(protectionValueView)

        protHeader.addView(
            protCol,
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f),
        )
        val openAccBtn = TvUiHelper.createButton(
            this,
            getString(R.string.manage_btn_accessibility),
        ) {
            TvUiHelper.openAccessibilitySettings(this)
        }
        protHeader.addView(openAccBtn)
        protectionCard.addView(protHeader)

        protectionCard.addView(
            TvUiHelper.createLabel(
                this,
                getString(R.string.manage_adb_label),
                sp = 13f,
                colorRes = R.color.tv_text_secondary,
            ).apply { setPadding(0, TvUiHelper.dp(context, 12), 0, TvUiHelper.dp(context, 4)) },
        )
        protectionCard.addView(
            TextView(this).apply {
                text = TvUiHelper.adbGrantSelfHealCommand(context)
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
                setTextColor(getColor(R.color.tv_text_primary))
                typeface = Typeface.MONOSPACE
                setBackgroundColor(getColor(R.color.tv_bg))
                val p = TvUiHelper.dp(context, 10)
                setPadding(p, p, p, p)
            },
        )
        root.addView(protectionCard, rowLayoutParams())

        scroll.addView(root)
        setContentView(scroll)
        backBtn.post { backBtn.requestFocus() }
    }

    private fun rowLayoutParams(): LinearLayout.LayoutParams =
        LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT,
        ).apply {
            bottomMargin = TvUiHelper.dp(this@ManageActivity, 14)
        }

    private fun createActionRow(
        title: String,
        subtitle: String,
        buttonText: String,
        onClick: () -> Unit,
    ): LinearLayout {
        val card = TvUiHelper.createCard(this)
        val row = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        val textCol = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        textCol.addView(
            TvUiHelper.createLabel(this, title, sp = 18f, colorRes = R.color.tv_text_primary, bold = true),
        )
        textCol.addView(
            TvUiHelper.createLabel(this, subtitle, sp = 14f, colorRes = R.color.tv_text_secondary),
        )
        row.addView(textCol, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        row.addView(TvUiHelper.createButton(this, buttonText, onClick = onClick))
        card.addView(row)
        return card
    }

    private fun createValueActionRow(
        title: String,
        buttonText: String,
        onClick: () -> Unit,
    ): Pair<LinearLayout, TextView> {
        val card = TvUiHelper.createCard(this)
        val row = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        val textCol = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        textCol.addView(
            TvUiHelper.createLabel(this, title, sp = 18f, colorRes = R.color.tv_text_primary, bold = true),
        )
        val valueTv = TvUiHelper.createLabel(
            this,
            "",
            sp = 15f,
            colorRes = R.color.tv_accent_focused,
        ).apply { setPadding(0, TvUiHelper.dp(context, 4), 0, 0) }
        textCol.addView(valueTv)
        row.addView(textCol, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        row.addView(TvUiHelper.createButton(this, buttonText, onClick = onClick))
        card.addView(row)
        return card to valueTv
    }

    private fun startChangePinFlow() {
        val dialog = PinInputDialog(this)
        dialog.showVerify(
            authService = app.authStore,
            title = getString(R.string.pin_old_title),
        ) { oldPin ->
            dialog.show(title = getString(R.string.pin_new_title)) { newPin ->
                dialog.show(title = getString(R.string.pin_confirm_title)) { confirmPin ->
                    if (newPin != confirmPin) {
                        Toast.makeText(this, R.string.pin_error_mismatch, Toast.LENGTH_LONG).show()
                        return@show
                    }
                    when (val result = app.authStore.changePin(oldPin, newPin)) {
                        is PinVerifyResult.Success -> {
                            Toast.makeText(this, R.string.pin_changed_toast, Toast.LENGTH_LONG).show()
                        }
                        is PinVerifyResult.LockedOut -> {
                            Toast.makeText(
                                this,
                                getString(R.string.pin_error_locked, result.retryAfterSeconds),
                                Toast.LENGTH_LONG,
                            ).show()
                        }
                        else -> {
                            Toast.makeText(
                                this,
                                getString(R.string.pin_error_wrong, 0),
                                Toast.LENGTH_LONG,
                            ).show()
                        }
                    }
                }
            }
        }
    }

    private fun showEditTextDialog(
        title: String,
        hint: String,
        initialValue: String,
        onSave: (String) -> Unit,
    ) {
        val input = EditText(this).apply {
            setText(initialValue)
            this.hint = hint
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI
            setSingleLine(true)
            setSelection(text.length)
        }
        val container = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            val pad = TvUiHelper.dp(context, 20)
            setPadding(pad, pad, pad, pad)
            addView(input)
        }
        AlertDialog.Builder(this)
            .setTitle(title)
            .setView(container)
            .setPositiveButton(R.string.btn_save) { _, _ ->
                onSave(input.text.toString())
            }
            .setNegativeButton(R.string.btn_cancel, null)
            .show()
    }

    private fun refreshUi() {
        deviceNameValueView.text = app.deviceRelayStore.deviceName
        serverUrlValueView.text = app.deviceRelayStore.serverUrl

        val relayEnabled = app.deviceRelayStore.relayEnabled
        relayToggleBtn.text = getString(if (relayEnabled) R.string.state_on else R.string.state_off)
        relayStateValueView.text = when {
            !relayEnabled -> getString(R.string.home_relay_disabled)
            app.relayClient.connectionState == RelayClient.ConnectionState.CONNECTED ->
                if (app.deviceRelayStore.isBound && !app.deviceRelayStore.accountMask.isNullOrBlank()) {
                    getString(R.string.home_relay_connected_bound, app.deviceRelayStore.accountMask)
                } else {
                    getString(R.string.home_relay_connected_unbound)
                }
            app.relayClient.connectionState == RelayClient.ConnectionState.CONNECTING ->
                getString(R.string.home_relay_connecting)
            app.relayClient.connectionState == RelayClient.ConnectionState.AUTH_ERROR ->
                getString(R.string.home_relay_auth_error, app.relayClient.lastErrorReason ?: "error")
            else -> getString(R.string.home_relay_disconnected)
        }

        bindingCard.visibility = if (relayEnabled) View.VISIBLE else View.GONE
        if (relayEnabled) {
            val isBound = app.deviceRelayStore.isBound
            val mask = app.deviceRelayStore.accountMask
            if (isBound && !mask.isNullOrBlank()) {
                bindingStatusView.text = getString(R.string.manage_binding_bound, mask)
                bindingStatusView.setTextColor(getColor(R.color.tv_success))
                getBindCodeBtn.visibility = View.GONE
                clearLocalBindBtn.visibility = View.VISIBLE
                bindCodeDisplayView.visibility = View.GONE
                bindCodeCountdownView.visibility = View.GONE
            } else {
                bindingStatusView.text = getString(R.string.manage_binding_unbound)
                bindingStatusView.setTextColor(getColor(R.color.tv_text_secondary))
                getBindCodeBtn.visibility = View.VISIBLE
                clearLocalBindBtn.visibility = View.GONE

                val codeInfo = activeBindCode
                if (waitingForBindCode) {
                    bindCodeDisplayView.visibility = View.GONE
                    bindCodeCountdownView.visibility = View.VISIBLE
                    bindCodeCountdownView.text = getString(R.string.manage_bind_code_waiting)
                } else if (codeInfo != null) {
                    val remainingSec = ((codeInfo.expiresAtMs - System.currentTimeMillis()) / 1000L).toInt()
                    if (remainingSec > 0) {
                        bindCodeDisplayView.visibility = View.VISIBLE
                        bindCodeDisplayView.text = codeInfo.code.toCharArray().joinToString(" ")
                        bindCodeCountdownView.visibility = View.VISIBLE
                        val mm = remainingSec / 60
                        val ss = remainingSec % 60
                        bindCodeCountdownView.text = getString(
                            R.string.manage_bind_code_expires,
                            String.format(Locale.US, "%02d:%02d", mm, ss),
                        )
                    } else {
                        bindCodeDisplayView.visibility = View.GONE
                        bindCodeCountdownView.visibility = View.VISIBLE
                        bindCodeCountdownView.text = getString(R.string.manage_bind_code_expired)
                    }
                } else {
                    bindCodeDisplayView.visibility = View.GONE
                    bindCodeCountdownView.visibility = View.GONE
                }
            }
        }

        val accText = if (LockAccessibilityService.isRunning) {
            getString(R.string.home_accessibility_active)
        } else {
            getString(R.string.home_accessibility_inactive)
        }
        val selfHealText = if (CoreService.isSelfHealGranted(this)) {
            getString(R.string.home_self_heal_granted)
        } else {
            getString(R.string.home_self_heal_not_granted)
        }
        protectionValueView.text = getString(R.string.manage_protection_summary, accText, selfHealText)
    }
}
