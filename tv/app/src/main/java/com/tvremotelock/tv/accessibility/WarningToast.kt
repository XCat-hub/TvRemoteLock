package com.tvremotelock.tv.accessibility

import android.content.Context
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.TextView
import com.tvremotelock.tv.R
import com.tvremotelock.tv.ui.TvUiHelper

/**
 * 到时提醒：屏幕右上角不可获焦的小窗，剩 5 分钟和 1 分钟时各显示 10 秒后自动消失。
 * 见 docs/implementation.md 5.4。
 */
class WarningToast(private val context: Context) {
    private val windowManager = context.getSystemService(Context.WINDOW_SERVICE) as WindowManager
    private val mainHandler = Handler(Looper.getMainLooper())
    private var toastView: View? = null
    private var messageView: TextView? = null

    private val autoHideRunnable = Runnable { hide() }

    fun show(minutesLeft: Int) {
        mainHandler.post {
            mainHandler.removeCallbacks(autoHideRunnable)
            val text = if (minutesLeft <= 1) {
                context.getString(R.string.warning_minutes_left_one)
            } else {
                context.getString(R.string.warning_minutes_left_plural, minutesLeft)
            }

            if (toastView == null) {
                val container = LinearLayout(context).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER_VERTICAL
                    val bg = GradientDrawable().apply {
                        setColor(0xEE1E293B.toInt())
                        setStroke(TvUiHelper.dp(context, 2), context.getColor(R.color.tv_warning))
                        cornerRadius = TvUiHelper.dp(context, 14).toFloat()
                    }
                    background = bg
                    val ph = TvUiHelper.dp(context, 22)
                    val pv = TvUiHelper.dp(context, 14)
                    setPadding(ph, pv, ph, pv)
                }

                val tv = TextView(context).apply {
                    this.text = text
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, 18f)
                    setTextColor(context.getColor(R.color.tv_warning))
                    typeface = Typeface.DEFAULT_BOLD
                }
                container.addView(tv)

                val params = WindowManager.LayoutParams(
                    WindowManager.LayoutParams.WRAP_CONTENT,
                    WindowManager.LayoutParams.WRAP_CONTENT,
                    WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
                    WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                        WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                        WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE,
                    PixelFormat.TRANSLUCENT,
                ).apply {
                    gravity = Gravity.TOP or Gravity.END
                    x = TvUiHelper.dp(context, 48)
                    y = TvUiHelper.dp(context, 36)
                }

                try {
                    windowManager.addView(container, params)
                    toastView = container
                    messageView = tv
                } catch (e: Exception) {
                    Log.w(TAG, "Failed to show warning toast", e)
                }
            } else {
                messageView?.text = text
            }

            mainHandler.postDelayed(autoHideRunnable, DISPLAY_DURATION_MS)
        }
    }

    fun hide() {
        mainHandler.post {
            mainHandler.removeCallbacks(autoHideRunnable)
            val view = toastView ?: return@post
            toastView = null
            messageView = null
            try {
                windowManager.removeView(view)
            } catch (e: Exception) {
                Log.w(TAG, "Failed to remove warning toast", e)
            }
        }
    }

    companion object {
        private const val TAG = "WarningToast"
        private const val DISPLAY_DURATION_MS = 10_000L
    }
}
