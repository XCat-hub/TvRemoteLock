package com.tvremotelock.tv.ui

import android.app.Activity
import android.os.Bundle
import android.view.Gravity
import android.widget.TextView
import com.tvremotelock.tv.R

/**
 * 首次设置向导：1) 设置 PIN；2) 说明无障碍用途并引导开启与自检；3) 显示手机客户端下载网址。
 * 见 docs/implementation.md 5.9。
 */
class SetupActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // TODO(阶段 1): 实现三步向导
        val label = TextView(this).apply {
            text = getString(R.string.setup_title)
            textSize = 24f
            gravity = Gravity.CENTER
        }
        setContentView(label)
    }
}
