package com.tvremotelock.tv.core

import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.IBinder

/**
 * 核心前台服务：负责进程保活，持有计时器、局域网接口服务、中继客户端的生命周期。
 * 开机、无障碍服务连接、打开应用时启动。见 docs/implementation.md 5.5。
 */
class CoreService : Service() {
    override fun onCreate() {
        super.onCreate()
        // TODO(阶段 1): 启动前台通知、UsageTimer、LanServer、MdnsAdvertiser
        // TODO(阶段 2): 若外网控制已开启，启动 RelayClient
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        return START_STICKY
    }

    override fun onDestroy() {
        // TODO(阶段 1): 停止计时器、局域网接口服务、mDNS、中继客户端
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    companion object {
        fun start(context: Context) {
            val intent = Intent(context, CoreService::class.java)
            // TODO(阶段 1): Android 8+ 使用 startForegroundService
            context.startService(intent)
        }
    }
}
