package com.tvremotelock.tv.relay

import com.google.gson.JsonParser
import com.tvremotelock.tv.engine.LockState
import com.tvremotelock.tv.engine.ProtectionStatus
import com.tvremotelock.tv.engine.TvStatus
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class RelayProtocolTest {

    private fun relayExamplesDir(): File {
        val candidates = listOf(
            File("../protocol/examples/relay"),
            File("../../protocol/examples/relay"),
            File("protocol/examples/relay"),
        )
        return candidates.firstOrNull { it.isDirectory }
            ?: error("Could not locate protocol/examples/relay from ${File(".").absolutePath}")
    }

    @Test
    fun outboundFramesMatchProtocolExamples() {
        val dir = relayExamplesDir()

        // hello.json
        val helloExpected = JsonParser.parseString(File(dir, "hello.json").readText()).asJsonObject
        val helloActual = JsonParser.parseString(
            RelayProtocol.encodeHello(
                deviceId = "3f2c9a1e-0000-4000-8000-000000000001",
                secret = "<secret>",
                appVersion = "0.1.0",
                protocolVersion = 1,
            ),
        ).asJsonObject
        assertEquals(helloExpected, helloActual)

        // response.json
        val respExpected = JsonParser.parseString(File(dir, "response.json").readText()).asJsonObject
        val respActual = JsonParser.parseString(
            RelayProtocol.encodeResponse(id = "req-1", status = 200, bodyJson = "{}"),
        ).asJsonObject
        assertEquals(respExpected, respActual)

        // status.json
        val statusExpected = JsonParser.parseString(File(dir, "status.json").readText()).asJsonObject
        val statusActual = JsonParser.parseString(
            RelayProtocol.encodeStatus(
                TvStatus(
                    date = "2026-12-08",
                    enabled = true,
                    limitMinutes = 120,
                    usedSeconds = 3600,
                    bonusSeconds = 0,
                    remainingSeconds = 3600,
                    state = LockState.UNLOCKED,
                    lockReason = null,
                    protection = ProtectionStatus(accessibility = true, selfHeal = false),
                    deviceName = "Living Room TV",
                    deviceTimeMs = 1796700000000L,
                ),
            ),
        ).asJsonObject
        assertEquals(statusExpected, statusActual)

        // get-bind-code.json
        val getCodeExpected = JsonParser.parseString(File(dir, "get-bind-code.json").readText()).asJsonObject
        val getCodeActual = JsonParser.parseString(RelayProtocol.encodeGetBindCode()).asJsonObject
        assertEquals(getCodeExpected, getCodeActual)
    }

    @Test
    fun inboundFramesDecodeAllProtocolExamples() {
        val dir = relayExamplesDir()

        // hello-ok.json
        val helloOk = RelayProtocol.decodeInbound(File(dir, "hello-ok.json").readText())
        assertEquals(
            RelayInboundMessage.HelloOk(
                bound = true,
                accountMask = "p***@example.com",
                serverTimeMs = 1796700000000L,
            ),
            helloOk,
        )

        // hello-error.json
        val helloErr = RelayProtocol.decodeInbound(File(dir, "hello-error.json").readText())
        assertEquals(RelayInboundMessage.HelloError("invalid_credentials"), helloErr)

        // request.json
        val req = RelayProtocol.decodeInbound(File(dir, "request.json").readText())
        assertTrue(req is RelayInboundMessage.Request)
        val parsedReq = req as RelayInboundMessage.Request
        assertEquals("req-1", parsedReq.id)
        assertEquals("POST", parsedReq.method)
        assertEquals("/bonus", parsedReq.path)
        assertEquals(emptyMap<String, String>(), parsedReq.query)
        assertEquals(10, JsonParser.parseString(parsedReq.bodyJson!!).asJsonObject.get("minutes").asInt)

        // bind-code.json
        val bindCode = RelayProtocol.decodeInbound(File(dir, "bind-code.json").readText())
        assertEquals(
            RelayInboundMessage.BindCode(code = "482910", expiresAt = 1796700600000L),
            bindCode,
        )

        // bound.json
        val bound = RelayProtocol.decodeInbound(File(dir, "bound.json").readText())
        assertEquals(RelayInboundMessage.Bound("p***@example.com"), bound)

        // unbound.json
        val unbound = RelayProtocol.decodeInbound(File(dir, "unbound.json").readText())
        assertEquals(RelayInboundMessage.Unbound, unbound)

        // Unknown type ignored gracefully (forward compatibility 4.8)
        val unknown = RelayProtocol.decodeInbound("""{"type":"future_feature","extra":123}""")
        assertEquals(RelayInboundMessage.Unknown("future_feature"), unknown)
    }

    @Test
    fun webSocketUrlConversion() {
        assertEquals(
            "wss://tvremotelock.example.com/ws/device",
            RelayProtocol.toWebSocketUrl("https://tvremotelock.example.com/"),
        )
        assertEquals(
            "ws://192.168.1.10:3000/ws/device",
            RelayProtocol.toWebSocketUrl("http://192.168.1.10:3000"),
        )
    }
}
