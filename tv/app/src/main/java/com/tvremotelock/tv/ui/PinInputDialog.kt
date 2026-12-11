package com.tvremotelock.tv.ui

import android.app.Dialog
import android.content.Context
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.ColorDrawable
import android.os.Handler
import android.os.Looper
import android.util.TypedValue
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.Window
import android.widget.Button
import android.widget.GridLayout
import android.widget.LinearLayout
import android.widget.TextView
import com.tvremotelock.tv.R
import com.tvremotelock.tv.command.AuthService
import com.tvremotelock.tv.command.PinCrypto
import com.tvremotelock.tv.command.PinVerifyResult

/**
 * 遥控器数字键 / 方向键可操作的 4~6 位 PIN 输入弹窗（首页进入管理、修改 PIN、向导等共用）。
 * 同时提供嵌入式 PinPadView 供 LockOverlay 和 SetupActivity 直接复用。
 * 见 docs/implementation.md 5.4、5.9。
 */
class PinPadView(
    context: Context,
    title: String,
    subtitle: String? = null,
    private val authService: AuthService? = null,
    showCancel: Boolean = true,
    private val onVerifiedOrSubmitted: (pin: String) -> Unit,
    private val onCancel: (() -> Unit)? = null,
) : LinearLayout(context) {

    private val entered = StringBuilder()
    private val handler = Handler(Looper.getMainLooper())
    private val titleView: TextView
    private val subtitleView: TextView
    private val dotsView: TextView
    private val errorView: TextView
    private val confirmButton: Button
    private var firstDigitButton: Button? = null

    private val lockoutTicker = object : Runnable {
        override fun run() {
            val remaining = authService?.getLockoutRemainingSeconds() ?: 0
            if (remaining > 0) {
                errorView.text = context.getString(R.string.pin_error_locked, remaining)
                errorView.visibility = View.VISIBLE
                handler.postDelayed(this, 1000L)
            } else {
                if (errorView.visibility == View.VISIBLE && entered.isEmpty()) {
                    errorView.text = ""
                    errorView.visibility = View.INVISIBLE
                }
            }
        }
    }

    init {
        orientation = VERTICAL
        gravity = Gravity.CENTER_HORIZONTAL
        setBackgroundResource(R.drawable.tv_card_bg)
        val pad = TvUiHelper.dp(context, 24)
        setPadding(pad, pad, pad, pad)

        titleView = TvUiHelper.createLabel(
            context,
            title,
            sp = 22f,
            colorRes = R.color.tv_text_primary,
            bold = true,
        ).apply {
            gravity = Gravity.CENTER
        }
        addView(titleView)

        subtitleView = TvUiHelper.createLabel(
            context,
            subtitle ?: context.getString(R.string.pin_enter_subtitle),
            sp = 14f,
            colorRes = R.color.tv_text_secondary,
        ).apply {
            gravity = Gravity.CENTER
            setPadding(0, TvUiHelper.dp(context, 6), 0, TvUiHelper.dp(context, 14))
        }
        addView(subtitleView)

        dotsView = TextView(context).apply {
            text = "— — — —"
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 28f)
            setTextColor(context.getColor(R.color.tv_text_primary))
            typeface = Typeface.MONOSPACE
            gravity = Gravity.CENTER
            setBackgroundResource(R.drawable.tv_card_bg)
            val pv = TvUiHelper.dp(context, 10)
            setPadding(TvUiHelper.dp(context, 20), pv, TvUiHelper.dp(context, 20), pv)
        }
        addView(
            dotsView,
            LayoutParams(TvUiHelper.dp(context, 260), LayoutParams.WRAP_CONTENT),
        )

        errorView = TvUiHelper.createLabel(
            context,
            "",
            sp = 14f,
            colorRes = R.color.tv_danger,
            bold = true,
        ).apply {
            gravity = Gravity.CENTER
            visibility = View.INVISIBLE
            setPadding(0, TvUiHelper.dp(context, 8), 0, TvUiHelper.dp(context, 10))
        }
        addView(errorView)

        val grid = GridLayout(context).apply {
            columnCount = 3
            rowCount = 4
        }
        val keySizeW = TvUiHelper.dp(context, 88)
        val keySizeH = TvUiHelper.dp(context, 52)
        val margin = TvUiHelper.dp(context, 5)

        val keys = listOf(
            "1", "2", "3",
            "4", "5", "6",
            "7", "8", "9",
            context.getString(R.string.btn_clear), "0", context.getString(R.string.btn_backspace),
        )
        for ((idx, label) in keys.withIndex()) {
            val btn = Button(context).apply {
                text = label
                isAllCaps = false
                setTextSize(TypedValue.COMPLEX_UNIT_SP, if (label.length == 1) 20f else 14f)
                setTextColor(context.getColor(R.color.tv_text_primary))
                typeface = Typeface.DEFAULT_BOLD
                setBackgroundResource(R.drawable.tv_button_bg)
                isFocusable = true
                isFocusableInTouchMode = true
                setOnClickListener {
                    when (idx) {
                        9 -> clearDigits()
                        11 -> deleteLastDigit()
                        else -> appendDigit(label)
                    }
                }
            }
            if (idx == 0) {
                firstDigitButton = btn
            }
            val lp = GridLayout.LayoutParams().apply {
                width = keySizeW
                height = keySizeH
                setMargins(margin, margin, margin, margin)
            }
            grid.addView(btn, lp)
        }
        addView(grid)

        val actionsRow = LinearLayout(context).apply {
            orientation = HORIZONTAL
            gravity = Gravity.CENTER
            setPadding(0, TvUiHelper.dp(context, 14), 0, 0)
        }
        confirmButton = TvUiHelper.createButton(
            context,
            context.getString(R.string.btn_confirm),
            primary = true,
        ) {
            submit()
        }
        actionsRow.addView(
            confirmButton,
            LayoutParams(TvUiHelper.dp(context, 130), LayoutParams.WRAP_CONTENT).apply {
                setMargins(margin, 0, margin, 0)
            },
        )
        if (showCancel && onCancel != null) {
            val cancelBtn = TvUiHelper.createButton(
                context,
                context.getString(R.string.btn_cancel),
                primary = false,
            ) {
                onCancel.invoke()
            }
            actionsRow.addView(
                cancelBtn,
                LayoutParams(TvUiHelper.dp(context, 130), LayoutParams.WRAP_CONTENT).apply {
                    setMargins(margin, 0, margin, 0)
                },
            )
        }
        addView(actionsRow)

        refreshLockoutState()
    }

    fun setTitleAndSubtitle(title: String, subtitle: String? = null) {
        titleView.text = title
        if (subtitle != null) {
            subtitleView.text = subtitle
        }
    }

    fun showError(message: String) {
        errorView.text = message
        errorView.visibility = View.VISIBLE
    }

    fun clearDigits() {
        entered.setLength(0)
        updateDots()
    }

    fun focusDefault() {
        firstDigitButton?.requestFocus()
    }

    fun handleHardwareKey(keyCode: Int, event: KeyEvent): Boolean {
        if (event.action != KeyEvent.ACTION_DOWN) return false
        return when (keyCode) {
            in KeyEvent.KEYCODE_0..KeyEvent.KEYCODE_9 -> {
                appendDigit(('0' + (keyCode - KeyEvent.KEYCODE_0)).toString())
                true
            }
            in KeyEvent.KEYCODE_NUMPAD_0..KeyEvent.KEYCODE_NUMPAD_9 -> {
                appendDigit(('0' + (keyCode - KeyEvent.KEYCODE_NUMPAD_0)).toString())
                true
            }
            KeyEvent.KEYCODE_DEL -> {
                deleteLastDigit()
                true
            }
            else -> false
        }
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (handleHardwareKey(event.keyCode, event)) return true
        return super.dispatchKeyEvent(event)
    }

    override fun onDetachedFromWindow() {
        handler.removeCallbacks(lockoutTicker)
        super.onDetachedFromWindow()
    }

    private fun appendDigit(digit: String) {
        if (entered.length >= MAX_PIN_LENGTH) return
        entered.append(digit)
        updateDots()
        if ((authService?.getLockoutRemainingSeconds() ?: 0) <= 0) {
            errorView.visibility = View.INVISIBLE
        }
    }

    private fun deleteLastDigit() {
        if (entered.isEmpty()) return
        entered.deleteCharAt(entered.length - 1)
        updateDots()
    }

    private fun updateDots() {
        if (entered.isEmpty()) {
            dotsView.text = "— — — —"
        } else {
            dotsView.text = List(entered.length) { "●" }.joinToString(" ")
        }
    }

    private fun submit() {
        val pin = entered.toString()
        if (!PinCrypto.isValidPinFormat(pin)) {
            showError(context.getString(R.string.pin_error_length))
            return
        }

        val auth = authService
        if (auth == null) {
            onVerifiedOrSubmitted(pin)
            return
        }

        when (val result = auth.verifyPin(pin)) {
            is PinVerifyResult.Success -> {
                handler.removeCallbacks(lockoutTicker)
                onVerifiedOrSubmitted(pin)
            }
            is PinVerifyResult.InvalidPin -> {
                clearDigits()
                showError(context.getString(R.string.pin_error_wrong, result.remainingAttempts))
            }
            is PinVerifyResult.LockedOut -> {
                clearDigits()
                showError(context.getString(R.string.pin_error_locked, result.retryAfterSeconds))
                refreshLockoutState()
            }
            is PinVerifyResult.NotConfigured -> {
                clearDigits()
                showError(context.getString(R.string.pin_error_wrong, 0))
            }
        }
    }

    private fun refreshLockoutState() {
        handler.removeCallbacks(lockoutTicker)
        val remaining = authService?.getLockoutRemainingSeconds() ?: 0
        if (remaining > 0) {
            errorView.text = context.getString(R.string.pin_error_locked, remaining)
            errorView.visibility = View.VISIBLE
            handler.postDelayed(lockoutTicker, 1000L)
        }
    }

    companion object {
        private const val MAX_PIN_LENGTH = 6
    }
}

class PinInputDialog(
    private val context: Context,
) {
    /**
     * 验证现有 PIN（与局域网接口共用防暴力锁定计数）。
     */
    fun showVerify(
        authService: AuthService,
        title: String = context.getString(R.string.pin_enter_title),
        subtitle: String = context.getString(R.string.pin_enter_subtitle),
        onSuccess: (pin: String) -> Unit,
    ) {
        showInternal(
            title = title,
            subtitle = subtitle,
            authService = authService,
            onSubmit = onSuccess,
        )
    }

    /**
     * 采集 4~6 位 PIN（用于修改新 PIN / 确认 PIN）。
     */
    fun show(
        title: String = context.getString(R.string.pin_enter_title),
        subtitle: String = context.getString(R.string.pin_enter_subtitle),
        onSubmit: (pin: String) -> Unit,
    ) {
        showInternal(
            title = title,
            subtitle = subtitle,
            authService = null,
            onSubmit = onSubmit,
        )
    }

    private fun showInternal(
        title: String,
        subtitle: String,
        authService: AuthService?,
        onSubmit: (pin: String) -> Unit,
    ) {
        val dialog = Dialog(context)
        dialog.requestWindowFeature(Window.FEATURE_NO_TITLE)
        dialog.window?.setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))

        val padView = PinPadView(
            context = context,
            title = title,
            subtitle = subtitle,
            authService = authService,
            showCancel = true,
            onVerifiedOrSubmitted = { pin ->
                dialog.dismiss()
                onSubmit(pin)
            },
            onCancel = { dialog.dismiss() },
        )

        dialog.setContentView(padView)
        dialog.setOnShowListener { padView.focusDefault() }
        dialog.show()
    }
}
