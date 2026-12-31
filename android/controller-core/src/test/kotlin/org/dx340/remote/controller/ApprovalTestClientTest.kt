package org.dx340.remote.controller

import org.dx340.remote.protocol.AppAuthentication
import org.dx340.remote.protocol.ApprovalTestProtocol
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import java.util.UUID

class ApprovalTestClientTest {
    private val phone = ApprovalTestClient("player")
    private val key = phone.begin().getString("key")
    private val player = AppAuthentication.Player(key)
    private val ticket = UUID.randomUUID().toString()
    private fun reply(status: String, nonce: String? = null) = JSONObject()
        .put("approvalTest", ApprovalTestProtocol.VERSION).put("status", status)
        .put("ticket", ticket).put("challenge", nonce)
    private fun prepare() {
        val request = phone.received(reply("challenge", player.challenge)) as ApprovalTestClient.Generate
        assertArrayEquals(player.testBinding(), request.binding)
        val proof = phone.prove(JSONObject().put("directChain", JSONArray()).put("directProof", "example"))
        val inner = JSONObject(String(player.verify(ApprovalTestProtocol.decode(proof.getString("packet")))))
        assertEquals("AUTHORIZE", inner.getString("type"))
        assertEquals(ticket, inner.getString("hostEpoch"))
        assertNull(phone.code)
        assertSame(ApprovalTestClient.Display, phone.received(reply("code")))
        assertTrue(player.matchesCode(checkNotNull(phone.code)))
    }

    @Test fun independentIdentitiesNeverShowUnverifiedCodes() {
        assertNotEquals(key, ApprovalTestClient("player").begin().getString("key"))
        assertNull(phone.code)
        assertThrows(Exception::class.java) { phone.received(reply("code")) }
        assertThrows(Exception::class.java) { phone.received(reply("passed")) }
        assertThrows(Exception::class.java) { phone.received(reply("challenge", "bad")) }
        assertNull(phone.code)
    }

    @Test fun reconnectRequiresSamePlayerFreshChallengeAndMatchingTicket() {
        prepare()
        assertThrows(Exception::class.java) { phone.resume("player") }
        assertThrows(Exception::class.java) { phone.received(reply("reconnect").put("ticket", "other")) }
        assertThrows(Exception::class.java) { phone.received(reply("passed")) }
        assertSame(ApprovalTestClient.Reconnect, phone.received(reply("reconnect")))
        assertNull(phone.code)
        assertThrows(Exception::class.java) { phone.resume("other") }
        assertEquals(key, phone.resume("player").getString("key"))
        assertThrows(Exception::class.java) { phone.received(reply("sign", player.challenge)) }
        assertThrows(Exception::class.java) { phone.received(reply("passed")) }
        val fresh = AppAuthentication.Player(key)
        val last = phone.received(reply("sign", fresh.challenge)) as ApprovalTestClient.Send
        val packet = ApprovalTestProtocol.decode(last.args.getString("packet"))
        assertThrows(Exception::class.java) { player.verify(packet) }
        assertEquals("AUTHORIZE", JSONObject(String(fresh.verify(packet))).getString("type"))
        assertTrue(phone.received(reply("passed")) is ApprovalTestClient.Passed)
        assertNull(phone.step)
        assertThrows(Exception::class.java) { phone.received(reply("passed")) }
    }

    @Test fun cancellationNeverIncludesCodeAndIgnoresLateSuccess() {
        prepare()
        val cancel = checkNotNull(phone.cancel())
        assertEquals(setOf("approvalTest", "step", "ticket"), cancel.keys().asSequence().toSet())
        assertNull(phone.code)
        assertThrows(Exception::class.java) { phone.poll() }
        assertThrows(Exception::class.java) { phone.received(reply("passed")) }
    }

    @Test fun boundedCanonicalPacketsOnly() {
        val bytes = ByteArray(47_000) { it.toByte() }
        assertArrayEquals(bytes, ApprovalTestProtocol.decode(ApprovalTestProtocol.encode(bytes)))
        assertThrows(Exception::class.java) { ApprovalTestProtocol.encode(bytes + 1.toByte()) }
        for (input in listOf("", "a", "AA==", "AA/", "AB", "A".repeat(62_668)))
            assertThrows(Exception::class.java) { ApprovalTestProtocol.decode(input) }
    }
}
