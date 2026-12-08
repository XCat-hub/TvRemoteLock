package com.tvremotelock.tv.ui

import android.app.Activity
import android.os.Bundle
import android.view.Gravity
import android.widget.TextView
import com.tvremotelock.tv.R

/**
 * 首页：显示今日已用和剩余、防护状态、设备名、局域网地址和端口，以及需 PIN 进入的“管理”入口。
 * 首次启动未设置 PIN 时跳转到 SetupActivity。见 docs/implementation.md 5.9。
 */
class HomeActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // TODO(阶段 1): 检查是否完成首次设置，绘制完整电视端首页并启动 CoreService
        val label = TextView(this).apply {
            text = getString(R.string.home_placeholder)
            textSize = 24f
            gravity = Gravity.CENTER
        }
        setContentView(label)
    }
}
