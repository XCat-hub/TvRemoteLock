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
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import com.tvremotelock.tv.App
import com.tvremotelock.tv.R
import com.tvremotelock.tv.accessibility.LockAccessibilityService
import com.tvremotelock.tv.core.CoreService
import com.tvremotelock.tv.lan.MdnsAdvertiser

/**
 * 首次设置向导：
 * Step 1: 设置 4~6 位 PIN（二次确认）
 * Step 2: 说明无障碍用途（声明不读取屏幕内容、不上传输入）并引导开启 + ADB 命令 + 实时自检
 * Step 3: 显示手机客户端下载网址和当前局域网地址提示
 * 见 docs/implementation.md 5.4、5.9。
 */
class SetupActivity : Activity() {
    private lateinit var app: App
    private lateinit var stepContainer: FrameLayout
    private lateinit var stepIndicatorView: TextView
    private val handler = Handler(Looper.getMainLooper())

    private var currentStep: Int = 1
    private var firstPinDraft: String? = null

    private var accStatusView: TextView? = null
    private var selfHealStatusView: TextView? = null
    private var notEnabledNoteView: TextView? = null
    private var lanAddressView: TextView? = null

    private val refreshRunnable = object : Runnable {
        override fun run() {
            refreshLiveStatus()
            handler.postDelayed(this, 2_000L)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        app = application as App
        CoreService.start(this)

        // 若已经设置过 PIN 但未完成向导，直接从 Step 2 开始
        if (app.authStore.hasPin()) {
            currentStep = 2
        }

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(getColor(R.color.tv_bg))
            setPadding(
                TvUiHelper.dp(context, 48),
                TvUiHelper.dp(context, 32),
                TvUiHelper.dp(context, 48),
                TvUiHelper.dp(context, 32),
            )
        }

        val headerRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, 0, 0, TvUiHelper.dp(context, 16))
        }
        val titleView = TvUiHelper.createLabel(
            this,
            getString(R.string.setup_title),
            sp = 26f,
            colorRes = R.color.tv_text_primary,
            bold = true,
        )
        headerRow.addView(
            titleView,
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f),
        )
        stepIndicatorView = TvUiHelper.createLabel(
            this,
            "",
            sp = 16f,
            colorRes = R.color.tv_accent_focused,
            bold = true,
        )
        headerRow.addView(stepIndicatorView)
        root.addView(headerRow)

        stepContainer = FrameLayout(this)
        val scroll = ScrollView(this).apply {
            isFillViewport = true
            addView(stepContainer)
        }
        root.addView(
            scroll,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                0,
                1f,
            ),
        )

        setContentView(root)
        renderStep()
    }

    override fun onResume() {
        super.onResume()
        refreshLiveStatus()
        handler.removeCallbacks(refreshRunnable)
        handler.postDelayed(refreshRunnable, 2_000L)
    }

    override fun onPause() {
        handler.removeCallbacks(refreshRunnable)
        super.onPause()
    }

    private fun renderStep() {
        stepContainer.removeAllViews()
        accStatusView = null
        selfHealStatusView = null
        notEnabledNoteView = null
        lanAddressView = null

        stepIndicatorView.text = getString(R.string.setup_step_indicator, currentStep)

        val view = when (currentStep) {
            1 -> buildStep1Pin()
            2 -> buildStep2Accessibility()
            else -> buildStep3Mobile()
        }
        stepContainer.addView(view)
        refreshLiveStatus()
    }

    private fun buildStep1Pin(): View {
        val wrapper = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
        }

        val isConfirm = firstPinDraft != null
        val subtitle = if (isConfirm) {
            getString(R.string.setup_step1_confirm_desc)
        } else {
            getString(R.string.setup_step1_desc)
        }

        val pinPad = PinPadView(
            context = this,
            title = if (isConfirm) getString(R.string.pin_confirm_title) else getString(R.string.setup_step1_title),
            subtitle = subtitle,
            authService = null,
            showCancel = isConfirm,
            onVerifiedOrSubmitted = { pin ->
                if (firstPinDraft == null) {
                    firstPinDraft = pin
                    renderStep()
                } else if (firstPinDraft == pin) {
                    app.authStore.setInitialPin(pin)
                    firstPinDraft = null
                    currentStep = 2
                    renderStep()
                } else {
                    firstPinDraft = null
                    renderStep()
                    // 重新渲染后在新的 PinPadView 上显示不匹配错误
                    val currentPad = (stepContainer.getChildAt(0) as? LinearLayout)?.getChildAt(0) as? PinPadView
                    currentPad?.showError(getString(R.string.pin_error_mismatch))
                }
            },
            onCancel = if (isConfirm) {
                {
                    firstPinDraft = null
                    renderStep()
                }
            } else {
                null
            },
        )
        wrapper.addView(pinPad)
        pinPad.post { pinPad.focusDefault() }
        return wrapper
    }

    private fun buildStep2Accessibility(): View {
        val container = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
        }

        val card = TvUiHelper.createCard(this)
        card.addView(
            TvUiHelper.createLabel(
                this,
                getString(R.string.setup_step2_title),
                sp = 22f,
                colorRes = R.color.tv_text_primary,
                bold = true,
            ),
        )
        card.addView(
            TvUiHelper.createLabel(
                this,
                getString(R.string.setup_step2_disclosure),
                sp = 16f,
                colorRes = R.color.tv_text_primary,
            ).apply {
                setPadding(0, TvUiHelper.dp(context, 10), 0, TvUiHelper.dp(context, 16))
            },
        )

        val statusBox = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(getColor(R.color.tv_bg))
            val p = TvUiHelper.dp(context, 14)
            setPadding(p, p, p, p)
        }
        accStatusView = TvUiHelper.createLabel(this, "", sp = 16f, bold = true)
        selfHealStatusView = TvUiHelper.createLabel(this, "", sp = 15f).apply {
            setPadding(0, TvUiHelper.dp(context, 6), 0, 0)
        }
        statusBox.addView(accStatusView)
        statusBox.addView(selfHealStatusView)
        card.addView(statusBox)

        card.addView(
            TvUiHelper.createLabel(
                this,
                getString(R.string.setup_step2_adb_hint),
                sp = 14f,
                colorRes = R.color.tv_text_secondary,
            ).apply {
                setPadding(0, TvUiHelper.dp(context, 14), 0, TvUiHelper.dp(context, 6))
            },
        )

        val adbBox = TextView(this).apply {
            text = TvUiHelper.adbAllCommands(context)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            setTextColor(getColor(R.color.tv_text_primary))
            typeface = Typeface.MONOSPACE
            setBackgroundColor(getColor(R.color.tv_bg))
            val p = TvUiHelper.dp(context, 12)
            setPadding(p, p, p, p)
        }
        card.addView(adbBox)

        notEnabledNoteView = TvUiHelper.createLabel(
            this,
            getString(R.string.setup_step2_not_enabled_note),
            sp = 14f,
            colorRes = R.color.tv_warning,
        ).apply {
            setPadding(0, TvUiHelper.dp(context, 10), 0, 0)
        }
        card.addView(notEnabledNoteView)

        container.addView(card)

        val buttonsRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.END
            setPadding(0, TvUiHelper.dp(context, 18), 0, 0)
        }
        val margin = TvUiHelper.dp(this, 8)

        val openSettingsBtn = TvUiHelper.createButton(
            this,
            getString(R.string.setup_step2_open_settings),
            primary = true,
        ) {
            TvUiHelper.openAccessibilitySettings(this)
        }
        buttonsRow.addView(
            openSettingsBtn,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT,
            ).apply { setMargins(margin, 0, margin, 0) },
        )

        val nextBtn = TvUiHelper.createButton(
            this,
            getString(R.string.btn_next),
            primary = false,
        ) {
            currentStep = 3
            renderStep()
        }
        buttonsRow.addView(
            nextBtn,
            LinearLayout.LayoutParams(TvUiHelper.dp(this, 160), LinearLayout.LayoutParams.WRAP_CONTENT)
                .apply { setMargins(margin, 0, 0, 0) },
        )

        container.addView(buttonsRow)
        openSettingsBtn.post { openSettingsBtn.requestFocus() }
        return container
    }

    private fun buildStep3Mobile(): View {
        val container = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
        }

        val card = TvUiHelper.createCard(this)
        card.addView(
            TvUiHelper.createLabel(
                this,
                getString(R.string.setup_step3_title),
                sp = 22f,
                colorRes = R.color.tv_text_primary,
                bold = true,
            ),
        )
        card.addView(
            TvUiHelper.createLabel(
                this,
                getString(R.string.setup_step3_desc),
                sp = 16f,
                colorRes = R.color.tv_text_secondary,
            ).apply {
                setPadding(0, TvUiHelper.dp(context, 10), 0, TvUiHelper.dp(context, 20))
            },
        )

        card.addView(
            TvUiHelper.createLabel(
                this,
                getString(R.string.setup_step3_download_label),
                sp = 14f,
                colorRes = R.color.tv_text_secondary,
            ),
        )
        card.addView(
            TextView(this).apply {
                text = app.deviceRelayStore.serverUrl
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 20f)
                setTextColor(getColor(R.color.tv_accent_focused))
                typeface = Typeface.MONOSPACE
                setPadding(0, TvUiHelper.dp(context, 4), 0, TvUiHelper.dp(context, 18))
            },
        )

        card.addView(
            TvUiHelper.createLabel(
                this,
                getString(R.string.setup_step3_lan_label),
                sp = 14f,
                colorRes = R.color.tv_text_secondary,
            ),
        )
        lanAddressView = TextView(this).apply {
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 20f)
            setTextColor(getColor(R.color.tv_text_primary))
            typeface = Typeface.MONOSPACE
            setPadding(0, TvUiHelper.dp(context, 4), 0, 0)
        }
        card.addView(lanAddressView)

        container.addView(card)

        val buttonsRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.END
            setPadding(0, TvUiHelper.dp(context, 22), 0, 0)
        }
        val margin = TvUiHelper.dp(this, 8)

        val backBtn = TvUiHelper.createButton(this, getString(R.string.btn_back), primary = false) {
            currentStep = 2
            renderStep()
        }
        buttonsRow.addView(
            backBtn,
            LinearLayout.LayoutParams(TvUiHelper.dp(this, 140), LinearLayout.LayoutParams.WRAP_CONTENT)
                .apply { setMargins(0, 0, margin, 0) },
        )

        val finishBtn = TvUiHelper.createButton(
            this,
            getString(R.string.setup_btn_finish),
            primary = true,
        ) {
            app.deviceRelayStore.setupCompleted = true
            CoreService.start(this)
            startActivity(Intent(this, HomeActivity::class.java))
            finish()
        }
        buttonsRow.addView(
            finishBtn,
            LinearLayout.LayoutParams(TvUiHelper.dp(this, 200), LinearLayout.LayoutParams.WRAP_CONTENT),
        )

        container.addView(buttonsRow)
        finishBtn.post { finishBtn.requestFocus() }
        return container
    }

    private fun refreshLiveStatus() {
        val accRunning = LockAccessibilityService.isRunning
        val selfHeal = CoreService.isSelfHealGranted(this)

        accStatusView?.let { tv ->
            val stateText = if (accRunning) {
                getString(R.string.home_accessibility_active)
            } else {
                getString(R.string.home_accessibility_inactive)
            }
            tv.text = getString(R.string.setup_status_accessibility, stateText)
            tv.setTextColor(getColor(if (accRunning) R.color.tv_success else R.color.tv_danger))
        }

        selfHealStatusView?.let { tv ->
            val stateText = if (selfHeal) {
                getString(R.string.home_self_heal_granted)
            } else {
                getString(R.string.home_self_heal_not_granted)
            }
            tv.text = getString(R.string.setup_status_self_heal, stateText)
            tv.setTextColor(getColor(if (selfHeal) R.color.tv_success else R.color.tv_text_secondary))
        }

        notEnabledNoteView?.visibility = if (accRunning) View.GONE else View.VISIBLE

        lanAddressView?.let { tv ->
            val ip = MdnsAdvertiser.getLocalIpv4Address()
            val port = app.lanPort
            tv.text = when {
                ip == null -> getString(R.string.home_lan_no_network)
                port <= 0 -> getString(R.string.home_lan_starting)
                else -> "$ip:$port"
            }
        }
    }
}
