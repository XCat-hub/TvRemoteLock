package com.tvremotelock.tv.ui

import android.content.Context
import android.content.Intent
import android.graphics.Typeface
import android.provider.Settings
import android.util.TypedValue
import android.view.Gravity
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import com.tvremotelock.tv.R
import com.tvremotelock.tv.accessibility.LockAccessibilityService

object TvUiHelper {
    fun dp(context: Context, dp: Int): Int =
        TypedValue.applyDimension(
            TypedValue.COMPLEX_UNIT_DIP,
            dp.toFloat(),
            context.resources.displayMetrics,
        ).toInt()

    fun formatSeconds(context: Context, totalSeconds: Int): String {
        val safe = totalSeconds.coerceAtLeast(0)
        val hours = safe / 3600
        val minutes = (safe % 3600) / 60
        val seconds = safe % 60
        return when {
            hours > 0 -> context.getString(R.string.duration_hm, hours, minutes)
            minutes > 0 && seconds > 0 && safe < 600 -> context.getString(R.string.duration_ms, minutes, seconds)
            minutes > 0 -> context.getString(R.string.duration_m, minutes)
            else -> context.getString(R.string.duration_s, seconds)
        }
    }

    fun formatMinutes(context: Context, totalMinutes: Int): String {
        val safe = totalMinutes.coerceAtLeast(0)
        val hours = safe / 60
        val minutes = safe % 60
        return when {
            hours > 0 -> context.getString(R.string.duration_hm, hours, minutes)
            else -> context.getString(R.string.duration_m, minutes)
        }
    }

    fun adbGrantSelfHealCommand(context: Context): String =
        "adb shell pm grant ${context.packageName} android.permission.WRITE_SECURE_SETTINGS"

    fun adbEnableAccessibilityCommand(context: Context): String =
        "adb shell settings put secure enabled_accessibility_services ${context.packageName}/${LockAccessibilityService::class.java.name}\n" +
            "adb shell settings put secure accessibility_enabled 1"

    fun adbAllCommands(context: Context): String =
        "${adbGrantSelfHealCommand(context)}\n\n${adbEnableAccessibilityCommand(context)}"

    fun openAccessibilitySettings(context: Context) {
        val intents = listOf(
            Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS),
            Intent(Settings.ACTION_SETTINGS),
        )
        for (intent in intents) {
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            try {
                context.startActivity(intent)
                return
            } catch (_: Exception) {
                // try next
            }
        }
        Toast.makeText(context, R.string.manage_settings_unavailable, Toast.LENGTH_LONG).show()
    }

    fun createButton(
        context: Context,
        text: String,
        primary: Boolean = false,
        onClick: () -> Unit,
    ): Button = Button(context).apply {
        this.text = text
        isAllCaps = false
        setTextSize(TypedValue.COMPLEX_UNIT_SP, 17f)
        setTextColor(context.getColor(R.color.tv_text_primary))
        typeface = Typeface.DEFAULT_BOLD
        setBackgroundResource(if (primary) R.drawable.tv_button_primary_bg else R.drawable.tv_button_bg)
        val ph = dp(context, 22)
        val pv = dp(context, 12)
        setPadding(ph, pv, ph, pv)
        minHeight = dp(context, 48)
        isFocusable = true
        isFocusableInTouchMode = true
        setOnClickListener { onClick() }
    }

    fun createCard(context: Context, focusable: Boolean = false): LinearLayout =
        LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundResource(if (focusable) R.drawable.tv_card_focusable_bg else R.drawable.tv_card_bg)
            val pad = dp(context, 20)
            setPadding(pad, pad, pad, pad)
            isFocusable = focusable
            isFocusableInTouchMode = focusable
        }

    fun createLabel(
        context: Context,
        text: String,
        sp: Float = 15f,
        colorRes: Int = R.color.tv_text_secondary,
        bold: Boolean = false,
    ): TextView = TextView(context).apply {
        this.text = text
        setTextSize(TypedValue.COMPLEX_UNIT_SP, sp)
        setTextColor(context.getColor(colorRes))
        if (bold) typeface = Typeface.DEFAULT_BOLD
    }

    fun createBadge(
        context: Context,
        text: String,
        bgColorRes: Int,
    ): TextView = TextView(context).apply {
        this.text = text
        setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
        setTextColor(context.getColor(R.color.tv_text_primary))
        typeface = Typeface.DEFAULT_BOLD
        gravity = Gravity.CENTER
        val ph = dp(context, 14)
        val pv = dp(context, 6)
        setPadding(ph, pv, ph, pv)
        setBackgroundColor(context.getColor(bgColorRes))
    }
}
