package com.tvremotelock.tv.command

import com.google.gson.JsonParser
import com.tvremotelock.tv.engine.EngineSnapshot
import com.tvremotelock.tv.engine.FakeClock
import com.tvremotelock.tv.engine.HistoryEntry
import com.tvremotelock.tv.engine.LockEngine
import com.tvremotelock.tv.engine.ProtectionStatus
import com.tvremotelock.tv.engine.Rules
import com.tvremotelock.tv.lan.LanServer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.net.HttpURLConnection
import java.net.URL

class InMemoryAuthService(
    initialPin: String = "1234",
    var nowMs: Long = 1_000_000L,
) : AuthService {
    private var pinHash: String? = PinCrypto.hashPin(initialPin)
    private var failedAttempts: Int = 0
    private var lockedUntilMs: Long = 0L
    private val validTokenHashes = mutableMapOf<String, Long>()

    override fun hasPin(): Boolean = pinHash != null

    override fun getLockoutRemainingSeconds(): Int {
        if (lockedUntilMs <= nowMs) return 0
        return ((lockedUntilMs - nowMs + 999L) / 1000L).toInt().coerceAtLeast(1)
    }

    override fun verifyPin(pin: String): PinVerifyResult {
        val stored = pinHash ?: return PinVerifyResult.NotConfigured
        if (lockedUntilMs > nowMs) {
            return PinVerifyResult.LockedOut(getLockoutRemainingSeconds())
        }
        if (lockedUntilMs > 0L) {
            failedAttempts = 0
            lockedUntilMs = 0L
        }
        if (PinCrypto.verifyPinHash(pin, stored)) {
            failedAttempts = 0
            return PinVerifyResult.Success
        }
        failedAttempts += 1
        return if (failedAttempts >= 5) {
            lockedUntilMs = nowMs + 5 * 60 * 1000L
            PinVerifyResult.LockedOut(300)
        } else {
            PinVerifyResult.InvalidPin(5 - failedAttempts)
        }
    }

    override fun verifyPinAndIssueToken(pin: String): Pair<PinVerifyResult, String?> {
        val res = verifyPin(pin)
        if (res !is PinVerifyResult.Success) return res to null
        val token = PinCrypto.generateRandomHex(32)
        validTokenHashes[PinCrypto.sha256Hex(token)] = nowMs + 90L * 24 * 3600 * 1000
        return PinVerifyResult.Success to token
    }

    override fun changePin(oldPin: String, newPin: String): PinVerifyResult {
        val res = verifyPin(oldPin)
        if (res !is PinVerifyResult.Success) return res
        pinHash = PinCrypto.hashPin(newPin)
        validTokenHashes.clear()
        return PinVerifyResult.Success
    }

    override fun verifyToken(token: String): Boolean {
        val exp = validTokenHashes[PinCrypto.sha256Hex(token)] ?: return false
        return exp > nowMs
    }
}

class CommandHandlerTest {

    private fun protocolExamplesDir(): File {
        val candidates = listOf(
            File("../protocol/examples/tv"),
            File("../../protocol/examples/tv"),
            File("protocol/examples/tv"),
        )
        return candidates.firstOrNull { it.isDirectory }
            ?: error("Could not locate protocol/examples/tv from ${File(".").absolutePath}")
    }

    private fun buildFixture(): Triple<CommandHandler, InMemoryAuthService, FakeClock> {
        val clock = FakeClock(date = "2026-12-08", timeMs = 1796700000000L) // Tuesday (index 1)
        val snapshot = EngineSnapshot(
            rules = Rules(enabled = true, dailyLimitMinutes = listOf(60, 120, 60, 60, 60, 120, null)),
            manualLocked = false,
            date = "2026-12-08",
            usedSeconds = 3600,
            bonusSeconds = 0,
            history = listOf(
                HistoryEntry("2026-12-07", 5400, 60, 1800),
                HistoryEntry("2026-12-06", 7200, 120, 0),
            ),
        )
        val engine = LockEngine(clock = clock, initialSnapshot = snapshot)
        val auth = InMemoryAuthService(initialPin = "1234")
        val info = object : DeviceInfoProvider {
            override fun deviceId(): String = "3f2c9a1e-0000-4000-8000-000000000001"
            override fun deviceName(): String = "Living Room TV"
            override fun appVersion(): String = "0.1.0"
            override fun protectionStatus(): ProtectionStatus =
                ProtectionStatus(accessibility = true, selfHeal = false)
        }
        return Triple(CommandHandler(engine, auth, info), auth, clock)
    }

    @Test
    fun allResponsesMatchProtocolExampleSchemas() {
        val dir = protocolExamplesDir()
        val (handler, _, _) = buildFixture()

        // 1. GET /info vs info.response.json
        val infoResp = handler.handle(CommandRequest("GET", "/info"))
        assertEquals(200, infoResp.status)
        val infoExpected = JsonParser.parseString(File(dir, "info.response.json").readText()).asJsonObject
        val infoActual = JsonParser.parseString(infoResp.bodyJson).asJsonObject
        assertEquals(infoExpected, infoActual)

        // 2. POST /auth/login using auth-login.request.json vs auth-login.response.json
        val loginReqBody = File(dir, "auth-login.request.json").readText()
        val loginResp = handler.handle(CommandRequest("POST", "/auth/login", body = loginReqBody, fromRelay = false))
        assertEquals(200, loginResp.status)
        val loginExpectedKeys = JsonParser.parseString(File(dir, "auth-login.response.json").readText()).asJsonObject.keySet()
        val loginActual = JsonParser.parseString(loginResp.bodyJson).asJsonObject
        assertEquals(loginExpectedKeys, loginActual.keySet())
        assertTrue(loginActual.get("token").asString.length == 64)

        // 3. GET /status vs status.response.json
        val statusResp = handler.handle(CommandRequest("GET", "/status"))
        assertEquals(200, statusResp.status)
        val statusExpected = JsonParser.parseString(File(dir, "status.response.json").readText()).asJsonObject
        val statusActual = JsonParser.parseString(statusResp.bodyJson).asJsonObject
        assertEquals(statusExpected, statusActual)

        // 4. PUT /rules & GET /rules vs rules.json
        val rulesJsonText = File(dir, "rules.json").readText()
        val putRulesResp = handler.handle(CommandRequest("PUT", "/rules", body = rulesJsonText))
        assertEquals(200, putRulesResp.status)
        assertEquals(statusExpected.keySet(), JsonParser.parseString(putRulesResp.bodyJson).asJsonObject.keySet())

        val getRulesResp = handler.handle(CommandRequest("GET", "/rules"))
        assertEquals(200, getRulesResp.status)
        assertEquals(JsonParser.parseString(rulesJsonText).asJsonObject, JsonParser.parseString(getRulesResp.bodyJson).asJsonObject)

        // 5. POST /bonus using bonus.request.json
        val bonusReqBody = File(dir, "bonus.request.json").readText()
        val bonusResp = handler.handle(CommandRequest("POST", "/bonus", body = bonusReqBody))
        assertEquals(200, bonusResp.status)
        val bonusStatus = JsonParser.parseString(bonusResp.bodyJson).asJsonObject
        assertEquals(statusExpected.keySet(), bonusStatus.keySet())
        assertEquals(600, bonusStatus.get("bonusSeconds").asInt)

        // 6. POST /lock & POST /unlock
        val lockResp = handler.handle(CommandRequest("POST", "/lock"))
        assertEquals(200, lockResp.status)
        val lockStatus = JsonParser.parseString(lockResp.bodyJson).asJsonObject
        assertEquals("locked", lockStatus.get("state").asString)
        assertEquals("manual", lockStatus.get("lockReason").asString)

        val unlockResp = handler.handle(CommandRequest("POST", "/unlock"))
        assertEquals(200, unlockResp.status)
        val unlockStatus = JsonParser.parseString(unlockResp.bodyJson).asJsonObject
        assertEquals("unlocked", unlockStatus.get("state").asString)
        assertTrue(unlockStatus.get("lockReason").isJsonNull)

        // 7. GET /history vs history.response.json
        val historyResp = handler.handle(CommandRequest("GET", "/history", query = mapOf("days" to "30")))
        assertEquals(200, historyResp.status)
        val historyExpected = JsonParser.parseString(File(dir, "history.response.json").readText()).asJsonArray
        val historyActual = JsonParser.parseString(historyResp.bodyJson).asJsonArray
        assertEquals(historyExpected, historyActual)

        // 8. POST /auth/pin using auth-pin.request.json vs auth-pin.response.json
        val pinReqBody = File(dir, "auth-pin.request.json").readText()
        val pinResp = handler.handle(CommandRequest("POST", "/auth/pin", body = pinReqBody))
        assertEquals(200, pinResp.status)
        val pinExpected = JsonParser.parseString(File(dir, "auth-pin.response.json").readText()).asJsonObject
        assertEquals(pinExpected, JsonParser.parseString(pinResp.bodyJson).asJsonObject)
    }

    @Test
    fun authLoginRejectsRelayAndEnforcesLockoutAndTokenInvalidation() {
        val (handler, auth, _) = buildFixture()

        // Relay channel cannot call /auth/login
        val relayLogin = handler.handle(
            CommandRequest("POST", "/auth/login", body = """{"pin":"1234"}""", fromRelay = true),
        )
        assertEquals(400, relayLogin.status)
        assertEquals("invalid_argument", JsonParser.parseString(relayLogin.bodyJson).asJsonObject.get("error").asString)

        // Valid login issues a working LAN token
        val okLogin = handler.handle(
            CommandRequest("POST", "/auth/login", body = """{"pin":"1234"}""", fromRelay = false),
        )
        assertEquals(200, okLogin.status)
        val token = JsonParser.parseString(okLogin.bodyJson).asJsonObject.get("token").asString
        assertTrue(auth.verifyToken(token))

        // 4 failed attempts return 401 unauthorized, 5th returns 429 pin_locked
        repeat(4) {
            val bad = handler.handle(CommandRequest("POST", "/auth/login", body = """{"pin":"0000"}"""))
            assertEquals(401, bad.status)
            assertEquals("unauthorized", JsonParser.parseString(bad.bodyJson).asJsonObject.get("error").asString)
        }
        val locked = handler.handle(CommandRequest("POST", "/auth/login", body = """{"pin":"0000"}"""))
        assertEquals(429, locked.status)
        val lockedObj = JsonParser.parseString(locked.bodyJson).asJsonObject
        assertEquals("pin_locked", lockedObj.get("error").asString)
        assertEquals(300, lockedObj.get("retryAfterSeconds").asInt)

        // Even right PIN rejected during lockout
        val blocked = handler.handle(CommandRequest("POST", "/auth/login", body = """{"pin":"1234"}"""))
        assertEquals(429, blocked.status)

        // Advance time 5 minutes -> lockout clears
        auth.nowMs += 5 * 60 * 1000L + 1
        val changePin = handler.handle(
            CommandRequest("POST", "/auth/pin", body = """{"oldPin":"1234","newPin":"567890"}"""),
        )
        assertEquals(200, changePin.status)
        // Old LAN token must be revoked!
        assertFalse(auth.verifyToken(token))
    }

    @Test
    fun strictParameterValidation() {
        val (handler, _, _) = buildFixture()

        // Invalid rules
        val badRulesBodies = listOf(
            """{"enabled":true,"dailyLimitMinutes":[60,60]}""", // length != 7
            """{"enabled":"yes","dailyLimitMinutes":[60,60,60,60,60,60,60]}""", // enabled not boolean
            """{"enabled":true,"dailyLimitMinutes":[-1,60,60,60,60,60,60]}""", // negative
            """{"enabled":true,"dailyLimitMinutes":[1441,60,60,60,60,60,60]}""", // > 1440
            """{"enabled":true,"dailyLimitMinutes":[10.5,60,60,60,60,60,60]}""", // float
            """{"enabled":true,"dailyLimitMinutes":["60",60,60,60,60,60,60]}""", // string
            """not-json""",
        )
        for (body in badRulesBodies) {
            val resp = handler.handle(CommandRequest("PUT", "/rules", body = body))
            assertEquals("Expected 400 for body: $body", 400, resp.status)
            assertEquals("invalid_argument", JsonParser.parseString(resp.bodyJson).asJsonObject.get("error").asString)
        }

        // Invalid bonus
        for (body in listOf("""{"minutes":0}""", """{"minutes":-5}""", """{"minutes":181}""", """{"minutes":5.5}""", """{}""")) {
            val resp = handler.handle(CommandRequest("POST", "/bonus", body = body))
            assertEquals("Expected 400 for bonus: $body", 400, resp.status)
        }

        // Invalid history days
        for (days in listOf("0", "-1", "91", "abc")) {
            val resp = handler.handle(CommandRequest("GET", "/history", query = mapOf("days" to days)))
            assertEquals("Expected 400 for days=$days", 400, resp.status)
        }

        // Invalid PIN formats
        for (pin in listOf("123", "1234567", "abcd", "12 34")) {
            val resp = handler.handle(CommandRequest("POST", "/auth/login", body = """{"pin":"$pin"}"""))
            assertEquals("Expected 400 for pin=$pin", 400, resp.status)
        }

        // Unknown path -> 404
        val unknown = handler.handle(CommandRequest("GET", "/unknown"))
        assertEquals(404, unknown.status)
        assertEquals("not_found", JsonParser.parseString(unknown.bodyJson).asJsonObject.get("error").asString)
    }

    @Test
    fun lanServerEndToEndHttpAndBearerAuth() {
        val (handler, auth, _) = buildFixture()
        val server = LanServer.startWithFallback(
            commandHandler = handler,
            tokenValidator = { auth.verifyToken(it) },
            startPort = 18765,
            hostname = "127.0.0.1",
        )
        try {
            val base = "http://127.0.0.1:${server.listeningPort}/api/tv"

            // Public GET /info
            val (infoCode, infoBody) = httpRequest("GET", "$base/info")
            assertEquals(200, infoCode)
            assertEquals("Living Room TV", JsonParser.parseString(infoBody).asJsonObject.get("deviceName").asString)

            // Protected GET /status without token -> 401
            val (unauthCode, unauthBody) = httpRequest("GET", "$base/status")
            assertEquals(401, unauthCode)
            assertEquals("unauthorized", JsonParser.parseString(unauthBody).asJsonObject.get("error").asString)

            // POST /auth/login -> token
            val (loginCode, loginBody) = httpRequest("POST", "$base/auth/login", body = """{"pin":"1234"}""")
            assertEquals(200, loginCode)
            val token = JsonParser.parseString(loginBody).asJsonObject.get("token").asString
            assertNotNull(token)

            // PUT /rules with Bearer token
            val (putCode, putBody) = httpRequest(
                method = "PUT",
                url = "$base/rules",
                body = """{"enabled":true,"dailyLimitMinutes":[30,90,30,30,30,120,null]}""",
                token = token,
            )
            assertEquals(200, putCode)
            assertEquals(90, JsonParser.parseString(putBody).asJsonObject.get("limitMinutes").asInt)

            // GET /history?days=1
            val (histCode, histBody) = httpRequest("GET", "$base/history?days=1", token = token)
            assertEquals(200, histCode)
            assertEquals(1, JsonParser.parseString(histBody).asJsonArray.size())

            // Non /api/tv path -> 404
            val (nfCode, _) = httpRequest("GET", "http://127.0.0.1:${server.listeningPort}/")
            assertEquals(404, nfCode)
        } finally {
            server.stop()
        }
    }

    private fun httpRequest(
        method: String,
        url: String,
        body: String? = null,
        token: String? = null,
    ): Pair<Int, String> {
        val conn = (URL(url).openConnection() as HttpURLConnection).apply {
            requestMethod = method
            connectTimeout = 5000
            readTimeout = 5000
            if (token != null) {
                setRequestProperty("Authorization", "Bearer $token")
            }
            if (body != null) {
                doOutput = true
                setRequestProperty("Content-Type", "application/json; charset=utf-8")
                outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }
            }
        }
        val code = conn.responseCode
        val stream = if (code in 200..299) conn.inputStream else conn.errorStream
        val responseBody = stream?.bufferedReader(Charsets.UTF_8)?.use { it.readText() } ?: ""
        conn.disconnect()
        return code to responseBody
    }
}
