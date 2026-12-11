package com.tvremotelock.tv.accessibility

import android.content.Context
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.util.Log
import android.util.TypedValue
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.WindowManager
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import com.tvremotelock.tv.R
import com.tvremotelock.tv.command.AuthService
import com.tvremotelock.tv.engine.LockReason
import com.tvremotelock.tv.ui.PinPadView
import com.tvremotelock.tv.ui.TvUiHelper

/**
 * 锁屏遮罩（TYPE_ACCESSIBILITY_OVERLAY）：全屏不透明可获焦，
 * 显示锁定原因、今日已用时长、“家长解锁”按钮；验证 PIN 后可选 +5/+10/+15/+30 分钟，
 * 手动锁定时另有“解除锁定”。
 * 见 docs/implementation.md 5.4。
 */
class LockOverlay(
    private val context: Context,
    private val authService: AuthService,
    private val onBonusSelected: (minutes: Int) -> Unit,
    private val onManualUnlockSelected: () -> Unit,
) {
    private enum class Mode {
        LOCKED,
        PIN_ENTRY,
        UNLOCK_OPTIONS,
    }

    private val windowManager = context.getSystemService(Context.WINDOW_SERVICE) as WindowManager

    private var rootView: FrameLayout? = null
    private var reasonTextView: TextView? = null
    private var usedTextView: TextView? = null
    private var mode: Mode = Mode.LOCKED
    private var currentReason: LockReason = LockReason.QUOTA
    private var currentUsedSeconds: Int = 0

    fun isShowing(): Boolean = rootView != null

    fun show(reason: LockReason, usedSeconds: Int) {
        currentReason = reason
        currentUsedSeconds = usedSeconds

        if (rootView != null) {
            updateLockedLabels()
            return
        }

        mode = Mode.LOCKED
        val root = object : FrameLayout(context) {
            override fun dispatchKeyEvent(event: KeyEvent): Boolean {
                if (event.action == KeyEvent.ACTION_DOWN && event.keyCode == KeyEvent.KEYCODE_BACK) {
                    if (mode != Mode.LOCKED) {
                        mode = Mode.LOCKED
                        renderCurrentMode()
                        return true
                    }
                    // 锁定首页拦截返回键，防止退出遮罩
                    return true
                }
                return super.dispatchKeyEvent(event)
            }
        }.apply {
            setBackgroundColor(context.getColor(R.color.tv_bg))
            isFocusable = true
            isFocusableInTouchMode = true
        }

        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
            WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON,
            PixelFormat.OPAQUE,
        ).apply {
            gravity = Gravity.CENTER
        }

        rootView = root
        renderCurrentMode()

        try {
            windowManager.addView(root, params)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to add lock overlay window", e)
            rootView = null
        }
    }

    fun updateInfo(reason: LockReason, usedSeconds: Int) {
        currentReason = reason
        currentUsedSeconds = usedSeconds
        updateLockedLabels()
    }

    fun hide() {
        val view = rootView ?: return
        rootView = null
        reasonTextView = null
        usedTextView = null
        mode = Mode.LOCKED
        try {
            windowManager.removeView(view)
        } catch (e: Exception) {
            Log.w(TAG, "Failed to remove lock overlay window", e)
        }
    }

    private fun updateLockedLabels() {
        reasonTextView?.text = reasonLabel(currentReason)
        usedTextView?.text = context.getString(
            R.string.lock_used_today,
            TvUiHelper.formatSeconds(context, currentUsedSeconds),
        )
    }

    private fun reasonLabel(reason: LockReason): String = when (reason) {
        LockReason.MANUAL -> context.getString(R.string.lock_reason_manual)
        LockReason.QUOTA -> context.getString(R.string.lock_reason_quota)
    }

    private fun renderCurrentMode() {
        val root = rootView ?: return
        root.removeAllViews()
        reasonTextView = null
        usedTextView = null

        val content: View = when (mode) {
            Mode.LOCKED -> buildLockedView()
            Mode.PIN_ENTRY -> buildPinEntryView()
            Mode.UNLOCK_OPTIONS -> buildUnlockOptionsView()
        }

        val lp = FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.WRAP_CONTENT,
            FrameLayout.LayoutParams.WRAP_CONTENT,
            Gravity.CENTER,
        )
        root.addView(content, lp)
    }

    private fun buildLockedView(): View {
        val container = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            val pad = TvUiHelper.dp(context, 40)
            setPadding(pad, pad, pad, pad)
        }

        val appTitle = TvUiHelper.createLabel(
            context,
            context.getString(R.string.app_name),
            sp = 18f,
            colorRes = R.color.tv_accent_focused,
            bold = true,
        )
        container.addView(appTitle)

        val reasonTv = TextView(context).apply {
            text = reasonLabel(currentReason)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 36f)
            setTextColor(context.getColor(R.color.tv_text_primary))
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            setPadding(0, TvUiHelper.dp(context, 16), 0, TvUiHelper.dp(context, 12))
        }
        reasonTextView = reasonTv
        container.addView(reasonTv)

        val usedTv = TvUiHelper.createLabel(
            context,
            context.getString(
                R.string.lock_used_today,
                TvUiHelper.formatSeconds(context, currentUsedSeconds),
            ),
            sp = 20f,
            colorRes = R.color.tv_text_secondary,
        ).apply {
            gravity = Gravity.CENTER
            setPadding(0, 0, 0, TvUiHelper.dp(context, 36))
        }
        usedTextView = usedTv
        container.addView(usedTv)

        val unlockBtn = TvUiHelper.createButton(
            context,
            context.getString(R.string.lock_btn_parent_unlock),
            primary = true,
        ) {
            mode = Mode.PIN_ENTRY
            renderCurrentMode()
        }
        container.addView(
            unlockBtn,
            LinearLayout.LayoutParams(TvUiHelper.dp(context, 260), LinearLayout.LayoutParams.WRAP_CONTENT),
        )
        unlockBtn.post { unlockBtn.requestFocus() }
        return container
    }

    private fun buildPinEntryView(): View {
        val pinPad = PinPadView(
            context = context,
            title = context.getString(R.string.pin_enter_title),
            subtitle = context.getString(R.string.pin_enter_subtitle),
            authService = authService,
            showCancel = true,
            onVerifiedOrSubmitted = {
                mode = Mode.UNLOCK_OPTIONS
                renderCurrentMode()
            },
            onCancel = {
                mode = Mode.LOCKED
                renderCurrentMode()
            },
        )
        pinPad.post { pinPad.focusDefault() }
        return pinPad
    }

    private fun buildUnlockOptionsView(): View {
        val card = TvUiHelper.createCard(context).apply {
            gravity = Gravity.CENTER_HORIZONTAL
            val pad = TvUiHelper.dp(context, 32)
            setPadding(pad, pad, pad, pad)
        }

        card.addView(
            TvUiHelper.createLabel(
                context,
                context.getString(R.string.lock_choose_action_title),
                sp = 26f,
                colorRes = R.color.tv_text_primary,
                bold = true,
            ).apply { gravity = Gravity.CENTER },
        )

        card.addView(
            TvUiHelper.createLabel(
                context,
                context.getString(R.string.lock_choose_action_subtitle),
                sp = 16f,
                colorRes = R.color.tv_text_secondary,
            ).apply {
                gravity = Gravity.CENTER
                setPadding(0, TvUiHelper.dp(context, 8), 0, TvUiHelper.dp(context, 24))
            },
        )

        val bonusRow = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
        }
        val margin = TvUiHelper.dp(context, 8)
        var firstButton: Button? = null

        for (minutes in listOf(5, 10, 15, 30)) {
            val btn = TvUiHelper.createButton(
                context,
                context.getString(R.string.lock_bonus_minutes, minutes),
                primary = true,
            ) {
                onBonusSelected(minutes)
            }
            if (firstButton == null) firstButton = btn
            bonusRow.addView(
                btn,
                LinearLayout.LayoutParams(TvUiHelper.dp(context, 130), LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                    setMargins(margin, 0, margin, 0)
                },
            )
        }
        card.addView(bonusRow)

        val bottomRow = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            setPadding(0, TvUiHelper.dp(context, 20), 0, 0)
        }

        if (currentReason == LockReason.MANUAL) {
            val manualUnlockBtn = TvUiHelper.createButton(
                context,
                context.getString(R.string.lock_btn_unlock_manual),
                primary = true,
            ) {
                onManualUnlockSelected()
            }
            bottomRow.addView(
                manualUnlockBtn,
                LinearLayout.LayoutParams(TvUiHelper.dp(context, 200), LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                    setMargins(margin, 0, margin, 0)
                },
            )
        }

        val cancelBtn = TvUiHelper.createButton(
            context,
            context.getString(R.string.btn_cancel),
            primary = false,
        ) {
            mode = Mode.LOCKED
            renderCurrentMode()
        }
        bottomRow.addView(
            cancelBtn,
            LinearLayout.LayoutParams(TvUiHelper.dp(context, 160), LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                setMargins(margin, 0, margin, 0)
            },
        )
        card.addView(bottomRow)

        firstButton?.post { firstButton.requestFocus() }
        return card
    }

    companion object {
        private const val TAG = "LockOverlay"
    }
}
