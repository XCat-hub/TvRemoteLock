package com.tvremotelock.tv.relay

import com.tvremotelock.tv.command.CommandHandler

/**
 * 中继客户端（OkHttp WebSocket）：仅在管理界面开启“外网控制”后启动；
 * 维护长连接、心跳与退避重连，将 request 帧交给 CommandHandler 并回发 response。
 * 见 docs/implementation.md 4.7、5.7。
 */
class RelayClient(
    @Suppress("unused") private val commandHandler: CommandHandler,
) {
    fun start(@Suppress("unused") serverUrl: String) {
        // TODO(阶段 2): 建立 /ws/device 长连接、发送 hello、30s ping、1s..60s 退避重连
    }

    fun stop() {
        // TODO(阶段 2): 关闭长连接与重连调度
    }

    fun requestBindCode() {
        // TODO(阶段 2): 发送 get_bind_code 帧
    }
}
