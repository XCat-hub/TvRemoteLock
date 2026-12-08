package com.tvremotelock.tv.lan

import com.tvremotelock.tv.command.CommandHandler
import com.tvremotelock.tv.command.CommandRequest
import fi.iki.elonen.NanoHTTPD

/**
 * 局域网接口服务（NanoHTTPD）：默认端口 8765，占用时依次尝试后 10 个端口；
 * 只提供 /api/tv/* 接口，令牌校验在这一层完成后交给 CommandHandler。
 * 见 docs/implementation.md 5.6。
 */
class LanServer(
    port: Int = DEFAULT_PORT,
    private val commandHandler: CommandHandler,
) : NanoHTTPD(port) {
    override fun serve(session: IHTTPSession): Response {
        val uri = session.uri ?: "/"
        if (!uri.startsWith(API_PREFIX)) {
            return newFixedLengthResponse(
                Response.Status.NOT_FOUND,
                MIME_JSON,
                """{"error":"not_found","message":"Not found"}""",
            )
        }
        val path = uri.removePrefix(API_PREFIX).ifEmpty { "/" }
        // TODO(阶段 1): 校验局域网令牌（/info 与 /auth/login 除外），解析请求体
        val result = commandHandler.handle(
            CommandRequest(
                method = session.method.name,
                path = path,
                fromRelay = false,
            ),
        )
        val status = Response.Status.lookup(result.status) ?: Response.Status.INTERNAL_ERROR
        return newFixedLengthResponse(status, MIME_JSON, result.bodyJson)
    }

    companion object {
        const val DEFAULT_PORT = 8765
        const val PORT_RETRY_COUNT = 10
        const val API_PREFIX = "/api/tv"
        private const val MIME_JSON = "application/json; charset=utf-8"
    }
}
