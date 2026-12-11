package com.tvremotelock.tv.lan

import com.tvremotelock.tv.command.CommandHandler
import com.tvremotelock.tv.command.CommandRequest
import com.tvremotelock.tv.command.TvJsonCodec
import fi.iki.elonen.NanoHTTPD
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.nio.charset.StandardCharsets

/**
 * 局域网接口服务（NanoHTTPD）：监听 0.0.0.0，默认端口 8765，占用时依次尝试后 10 个端口；
 * 只提供 /api/tv 路径前缀下的接口，令牌校验在这一层完成后交给 CommandHandler。
 * 见 docs/implementation.md 5.6。
 */
class LanServer(
    port: Int = DEFAULT_PORT,
    private val commandHandler: CommandHandler,
    private val tokenValidator: (String) -> Boolean,
    hostname: String = "0.0.0.0",
) : NanoHTTPD(hostname, port) {

    override fun serve(session: IHTTPSession): Response {
        val uri = session.uri ?: "/"
        if (uri != API_PREFIX && !uri.startsWith("$API_PREFIX/")) {
            return jsonResponse(
                404,
                TvJsonCodec.encodeError("not_found", "Not found"),
            )
        }

        val path = uri.removePrefix(API_PREFIX).ifEmpty { "/" }
        val method = session.method.name.uppercase()

        if (!isPublicEndpoint(method, path)) {
            val token = extractBearerToken(session.headers)
            if (token == null || !tokenValidator(token)) {
                return jsonResponse(
                    401,
                    TvJsonCodec.encodeError("unauthorized", "Token is missing or expired"),
                )
            }
        }

        val body = try {
            if (method == "POST" || method == "PUT") {
                readRequestBody(session)
            } else {
                null
            }
        } catch (_: BodyTooLargeException) {
            return jsonResponse(
                400,
                TvJsonCodec.encodeError("invalid_argument", "Request body too large"),
            )
        } catch (_: Exception) {
            return jsonResponse(
                400,
                TvJsonCodec.encodeError("invalid_argument", "Failed to read request body"),
            )
        }

        @Suppress("DEPRECATION")
        val query = session.parms?.toMap() ?: emptyMap()

        val result = commandHandler.handle(
            CommandRequest(
                method = method,
                path = path,
                query = query,
                body = body,
                fromRelay = false,
            ),
        )
        return jsonResponse(result.status, result.bodyJson)
    }

    private fun isPublicEndpoint(method: String, path: String): Boolean =
        (method == "GET" && path == "/info") ||
            (method == "POST" && path == "/auth/login")

    private fun extractBearerToken(headers: Map<String, String>): String? {
        val auth = headers.entries.firstOrNull { it.key.equals("authorization", ignoreCase = true) }?.value
            ?: return null
        val trimmed = auth.trim()
        if (trimmed.length <= 7 || !trimmed.startsWith("Bearer ", ignoreCase = true)) {
            return null
        }
        return trimmed.substring(7).trim().takeIf { it.isNotEmpty() }
    }

    private fun readRequestBody(session: IHTTPSession): String? {
        val contentLengthHeader = session.headers.entries
            .firstOrNull { it.key.equals("content-length", ignoreCase = true) }
            ?.value
            ?.trim()
        val contentLength = contentLengthHeader?.toIntOrNull()

        if (contentLength != null) {
            if (contentLength == 0) return null
            if (contentLength < 0 || contentLength > MAX_BODY_BYTES) {
                throw BodyTooLargeException()
            }
            val input = session.inputStream
            val out = ByteArrayOutputStream(contentLength)
            val buffer = ByteArray(4096)
            var remaining = contentLength
            while (remaining > 0) {
                val read = input.read(buffer, 0, minOf(buffer.size, remaining))
                if (read == -1) break
                out.write(buffer, 0, read)
                remaining -= read
            }
            return out.toString(StandardCharsets.UTF_8.name())
        }

        // 无 Content-Length 时回退到 NanoHTTPD parseBody
        val files = HashMap<String, String>()
        session.parseBody(files)
        val postData = files["postData"]
        if (postData != null) return postData
        val contentPath = files["content"]
        if (contentPath != null) {
            val file = File(contentPath)
            if (file.exists() && file.length() <= MAX_BODY_BYTES) {
                return file.readText(StandardCharsets.UTF_8)
            }
        }
        return null
    }

    private fun jsonResponse(statusCode: Int, bodyJson: String): Response {
        val status: Response.IStatus = Response.Status.lookup(statusCode)
            ?: CustomStatus(statusCode, statusDescription(statusCode))
        return newFixedLengthResponse(status, MIME_JSON, bodyJson)
    }

    private fun statusDescription(code: Int): String = when (code) {
        429 -> "Too Many Requests"
        402 -> "Payment Required"
        503 -> "Service Unavailable"
        504 -> "Gateway Timeout"
        else -> "Status $code"
    }

    private class CustomStatus(
        private val code: Int,
        private val desc: String,
    ) : Response.IStatus {
        override fun getRequestStatus(): Int = code
        override fun getDescription(): String = "$code $desc"
    }

    private class BodyTooLargeException : IOException()

    companion object {
        const val DEFAULT_PORT = 8765
        const val PORT_RETRY_COUNT = 10
        const val API_PREFIX = "/api/tv"
        private const val MIME_JSON = "application/json; charset=utf-8"
        private const val MAX_BODY_BYTES = 64 * 1024

        /**
         * 从默认端口 8765 起依次尝试最多 PORT_RETRY_COUNT 次（8765..8775）。
         */
        @Throws(IOException::class)
        fun startWithFallback(
            commandHandler: CommandHandler,
            tokenValidator: (String) -> Boolean,
            startPort: Int = DEFAULT_PORT,
            hostname: String = "0.0.0.0",
        ): LanServer {
            var lastError: IOException? = null
            for (offset in 0..PORT_RETRY_COUNT) {
                val candidatePort = startPort + offset
                val server = LanServer(
                    port = candidatePort,
                    commandHandler = commandHandler,
                    tokenValidator = tokenValidator,
                    hostname = hostname,
                )
                try {
                    server.start(SOCKET_READ_TIMEOUT, false)
                    return server
                } catch (e: IOException) {
                    lastError = e
                    try {
                        server.stop()
                    } catch (_: Exception) {
                        // ignore
                    }
                }
            }
            throw lastError ?: IOException("Failed to bind LAN server on ports $startPort..${startPort + PORT_RETRY_COUNT}")
        }
    }
}
