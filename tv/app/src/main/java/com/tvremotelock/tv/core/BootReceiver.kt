package com.tvremotelock.tv.core

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * 开机接收器：开机后启动核心服务，见 docs/implementation.md 5.1、5.5。
 */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        if (action == Intent.ACTION_BOOT_COMPLETED || action == Intent.ACTION_LOCKED_BOOT_COMPLETED) {
            CoreService.start(context)
        }
    }
}
