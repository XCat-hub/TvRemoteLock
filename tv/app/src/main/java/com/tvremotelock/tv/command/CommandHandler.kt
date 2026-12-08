package com.tvremotelock.tv.command

import com.tvremotelock.tv.engine.LockEngine

data class CommandRequest(
    val method: String,
    val path: String,
    val query: Map<String, String> = emptyMap(),
    val body: String? = null,
    val fromRelay: Boolean = false,
)

data class CommandResponse(
    val status: Int,
    val bodyJson: String,
)

/**
 * 指令处理层：实现 docs/implementation.md 4.4 的全部接口，输入输出与传输方式无关。
 * 局域网接口服务和中继客户端都把请求交给这里。不依赖 Android。
 */
class CommandHandler(
    @Suppress("unused") private val engine: LockEngine,
) {
    fun handle(request: CommandRequest): CommandResponse {
        val key = "${request.method.uppercase()} ${request.path}"
        return when (key) {
            "GET /info" -> notImplemented(key)
            "POST /auth/login" -> notImplemented(key)
            "POST /auth/pin" -> notImplemented(key)
            "GET /status" -> notImplemented(key)
            "GET /rules" -> notImplemented(key)
            "PUT /rules" -> notImplemented(key)
            "POST /bonus" -> notImplemented(key)
            "POST /lock" -> notImplemented(key)
            "POST /unlock" -> notImplemented(key)
            "GET /history" -> notImplemented(key)
            else -> CommandResponse(404, """{"error":"not_found","message":"Unknown path"}""")
        }
    }

    private fun notImplemented(route: String): CommandResponse =
        CommandResponse(501, """{"error":"not_implemented","message":"TODO: $route"}""")
}
