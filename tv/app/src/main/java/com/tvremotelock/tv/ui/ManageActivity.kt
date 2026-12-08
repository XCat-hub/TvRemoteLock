package com.tvremotelock.tv.ui

import android.app.Activity
import android.os.Bundle
import android.view.Gravity
import android.widget.TextView
import com.tvremotelock.tv.R

/**
 * 管理界面（进入前需输入 PIN）：修改 PIN、设备名、外网控制开关、绑定码、解绑、服务端地址。
 * 见 docs/implementation.md 5.9。
 */
class ManageActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // TODO(阶段 1/2): 实现遥控器可操作的管理项
        val label = TextView(this).apply {
            text = getString(R.string.manage_title)
            textSize = 24f
            gravity = Gravity.CENTER
        }
        setContentView(label)
    }
}
